//! 根据 `session.yhrec.json` 的统一时间码操作记录、成员头像与各原始视频轨，
//! 离线重新渲染 Telegram 风格的视频通话窗口画面：
//! - 横屏模式（Desktop 样式）：顶部深色栏 + 左侧圆角视频主舞台 + 右侧圆角成员列表侧边栏；
//! - 竖屏模式（Mobile 样式）：顶部深色栏 + 上方大圆角视频主舞台 + 下方横向圆角成员卡片条。
use crate::call_recording::manifest::{RecordingManifest, TimelineEvent};
use jpeg_encoder::{ColorType, Encoder as JpegEncoder};
use std::{collections::HashMap, fs, path::Path};

#[derive(Clone, Debug)]
pub struct DecodedImage {
    pub width: usize,
    pub height: usize,
    pub rgba: Vec<u8>,
}

/// 极简解码本地 JPEG 像素图（零额外重依赖：对本程序生成的 JPEG 及头像做纯 Rust 轻量解析，
/// 若遇不支持格式则返回 None 自动回退为 Telegram 风格彩色头像圆盘）。
pub fn decode_jpeg_to_rgba(data: &[u8]) -> Option<DecodedImage> {
    if data.len() < 4 || data[0] != 0xff || data[1] != 0xd8 {
        return None;
    }
    let mut decoder = jpeg_decoder::Decoder::new(data);
    let pixels = decoder.decode().ok()?;
    let info = decoder.info()?;
    let w = info.width as usize;
    let h = info.height as usize;
    let rgba = match info.pixel_format {
        jpeg_decoder::PixelFormat::RGB24 => {
            let mut out = Vec::with_capacity(w * h * 4);
            for chunk in pixels.as_chunks::<3>().0 {
                out.extend_from_slice(&[chunk[0], chunk[1], chunk[2], 255]);
            }
            out
        }
        jpeg_decoder::PixelFormat::L8 => {
            let mut out = Vec::with_capacity(w * h * 4);
            for &g in &pixels {
                out.extend_from_slice(&[g, g, g, 255]);
            }
            out
        }
        jpeg_decoder::PixelFormat::CMYK32 => {
            let mut out = Vec::with_capacity(w * h * 4);
            for c in pixels.as_chunks::<4>().0 {
                let k = c[3] as u32;
                let r = (255 - ((c[0] as u32 * k) / 255)) as u8;
                let g = (255 - ((c[1] as u32 * k) / 255)) as u8;
                let b = (255 - ((c[2] as u32 * k) / 255)) as u8;
                out.extend_from_slice(&[r, g, b, 255]);
            }
            out
        }
        _ => return None,
    };
    Some(DecodedImage {
        width: w,
        height: h,
        rgba,
    })
}

pub fn encode_rgba_to_jpeg(rgba: &[u8], w: u32, h: u32, quality: u8) -> Result<Vec<u8>, String> {
    let mut jpeg = Vec::with_capacity((w as usize * h as usize) / 6);
    let encoder = JpegEncoder::new(&mut jpeg, quality);
    encoder
        .encode(rgba, w as u16, h as u16, ColorType::Rgba)
        .map_err(|e| format!("编码画面帧失败：{e}"))?;
    Ok(jpeg)
}

/// 某一毫秒时间码下的房间状态快照（由操作记录时间线回放得出）。
#[derive(Clone, Debug)]
pub struct ParticipantState {
    pub user_id: String,
    pub name: String,
    pub present: bool,
    pub speaking: bool,
    pub muted: bool,
    pub active_video_track_id: Option<String>,
}

pub struct RoomTimelineState {
    pub _title: String,
    pub focused_user_id: Option<String>,
    pub participants: Vec<ParticipantState>,
}

impl RoomTimelineState {
    /// 从操作记录回放到 `time_ms` 时刻的精确房间状态。
    pub fn at(manifest: &RecordingManifest, time_ms: u64) -> Self {
        let mut title = manifest.title.clone();
        let mut focused: Option<String> = None;
        let mut order: Vec<String> = Vec::new();
        let mut map: HashMap<String, ParticipantState> = HashMap::new();

        for p in &manifest.participants {
            order.push(p.user_id.clone());
            map.insert(
                p.user_id.clone(),
                ParticipantState {
                    user_id: p.user_id.clone(),
                    name: p.name.clone(),
                    present: true,
                    speaking: false,
                    muted: true,
                    active_video_track_id: None,
                },
            );
        }

        let mut sorted_events: Vec<&TimelineEvent> = manifest
            .events
            .iter()
            .filter(|e| e.time_ms <= time_ms)
            .collect();
        sorted_events.sort_by_key(|e| e.time_ms);

        for ev in sorted_events {
            if !ev.user_id.is_empty() && !map.contains_key(&ev.user_id) {
                order.push(ev.user_id.clone());
                map.insert(
                    ev.user_id.clone(),
                    ParticipantState {
                        user_id: ev.user_id.clone(),
                        name: if ev.user_name.is_empty() {
                            ev.user_id.clone()
                        } else {
                            ev.user_name.clone()
                        },
                        present: true,
                        speaking: false,
                        muted: true,
                        active_video_track_id: None,
                    },
                );
            }
            match ev.kind.as_str() {
                "title_change" if !ev.value_text.is_empty() => {
                    title = ev.value_text.clone();
                }
                "focus_change" => {
                    focused = if ev.user_id.is_empty() {
                        None
                    } else {
                        Some(ev.user_id.clone())
                    };
                }
                "member_join" => {
                    if let Some(p) = map.get_mut(&ev.user_id) {
                        p.present = true;
                        if !ev.user_name.is_empty() {
                            p.name = ev.user_name.clone();
                        }
                    }
                }
                "member_leave" => {
                    if let Some(p) = map.get_mut(&ev.user_id) {
                        p.present = false;
                        p.speaking = false;
                        p.active_video_track_id = None;
                    }
                }
                "speaking" => {
                    if let Some(p) = map.get_mut(&ev.user_id) {
                        p.speaking = ev.value_bool.unwrap_or(false);
                    }
                }
                "mute" => {
                    if let Some(p) = map.get_mut(&ev.user_id) {
                        p.muted = ev.value_bool.unwrap_or(true);
                    }
                }
                "video_start" | "track_open" => {
                    if let Some(p) = map.get_mut(&ev.user_id)
                        && !ev.track_id.is_empty()
                    {
                        p.active_video_track_id = Some(ev.track_id.clone());
                    }
                }
                "video_stop" | "track_close" => {
                    if let Some(p) = map.get_mut(&ev.user_id)
                        && (ev.track_id.is_empty()
                            || p.active_video_track_id.as_deref() == Some(ev.track_id.as_str()))
                    {
                        p.active_video_track_id = None;
                    }
                }
                _ => {}
            }
        }

        // 结合 tracks 元数据的起止时间码兜底激活对应时刻正在进行的视频轨。
        for t in &manifest.tracks {
            if t.kind == "video"
                && time_ms >= t.start_ms
                && time_ms <= t.end_ms.max(t.start_ms)
                && let Some(p) = map.get_mut(&t.user_id)
            {
                p.present = true;
                p.active_video_track_id = Some(t.track_id.clone());
            }
        }

        let mut participants: Vec<ParticipantState> = order
            .into_iter()
            .filter_map(|id| map.remove(&id))
            .filter(|p| p.present)
            .collect();
        if participants.is_empty() {
            participants.push(ParticipantState {
                user_id: "room".to_owned(),
                name: title.clone(),
                present: true,
                speaking: false,
                muted: false,
                active_video_track_id: None,
            });
        }

        Self {
            _title: title,
            focused_user_id: focused,
            participants,
        }
    }
}

/// 生成单轨无画面时段的深色占位帧（供 MKV / MP4 多轨模式在空窗期填充以严格对齐时间码）。
pub fn render_placeholder_frame(
    width: u32,
    height: u32,
    user_id: &str,
    avatar: Option<&DecodedImage>,
) -> Vec<u8> {
    let w = width as usize;
    let h = height as usize;
    let mut canvas = vec![0u8; w * h * 4];
    fill_gradient_bg(&mut canvas, w, h, [18, 25, 34], [11, 17, 24]);
    let radius = (w.min(h) / 6).clamp(24, 140);
    draw_avatar_circle(
        &mut canvas,
        w,
        h,
        w / 2,
        h / 2,
        radius,
        user_id,
        avatar,
        false,
    );
    canvas
}

/// 重新渲染完整视频通话窗口帧：
/// - 横屏 (`width >= height`)：仿照 Yunhugram 桌面端视频通话窗口（顶部栏 + 左侧圆角视频主舞台 + 右侧圆角成员侧边栏）；
/// - 竖屏 (`height > width`)：仿照 Yunhugram 移动端视频通话窗口（顶部栏 + 上方大圆角视频主舞台 + 下方横向圆角成员卡片条）。
pub fn render_stage_frame(
    width: u32,
    height: u32,
    state: &RoomTimelineState,
    video_frames: &HashMap<String, DecodedImage>,
    avatars: &HashMap<String, DecodedImage>,
) -> Vec<u8> {
    let w = width as usize;
    let h = height as usize;
    let mut canvas = vec![0u8; w * h * 4];

    if w >= h {
        render_landscape_desktop_call(&mut canvas, w, h, state, video_frames, avatars);
    } else {
        render_portrait_mobile_call(&mut canvas, w, h, state, video_frames, avatars);
    }
    canvas
}

/// 横屏（桌面端 Telegram 视频通话窗口样式）
fn render_landscape_desktop_call(
    canvas: &mut [u8],
    w: usize,
    h: usize,
    state: &RoomTimelineState,
    video_frames: &HashMap<String, DecodedImage>,
    avatars: &HashMap<String, DecodedImage>,
) {
    // 桌面端深蓝灰窗口底色 #121922
    fill_solid_bg(canvas, w, h, [18, 25, 34, 255]);

    let pad = (h / 48).clamp(10, 20);
    let gap = (h / 60).clamp(10, 16);
    let top_bar = (h / 15).clamp(36, 54);

    // 顶部标题栏 + 细分割线
    fill_rect(canvas, w, h, 0, 0, w, top_bar, [18, 25, 34, 255]);
    fill_rect(
        canvas,
        w,
        h,
        0,
        top_bar.saturating_sub(1),
        w,
        1,
        [29, 40, 54, 255],
    );
    // 顶部居中录制红点与柔和标题胶囊指示条
    let title_bar_w = (w / 7).clamp(90, 200);
    let title_bar_h = (top_bar / 5).clamp(6, 10);
    let title_x = (w.saturating_sub(title_bar_w)) / 2;
    let title_y = (top_bar.saturating_sub(title_bar_h)) / 2;
    fill_rounded_rect(
        canvas,
        w,
        h,
        title_x,
        title_y,
        title_bar_w,
        title_bar_h,
        title_bar_h / 2,
        [44, 58, 76, 255],
    );
    draw_filled_circle(
        canvas,
        w,
        h,
        title_x + title_bar_w + 14,
        top_bar / 2,
        (top_bar / 10).clamp(4, 6),
        [232, 82, 82, 255],
    );

    let body_y = top_bar + pad;
    let body_h = h.saturating_sub(body_y + pad).max(64);

    // 右侧成员侧边栏宽度（贴近桌面端 ~24% 占比，220..340px）
    let sidebar_w = (w * 24 / 100).clamp(180, 340).min(w / 3);
    let stage_x = pad;
    let stage_w = w.saturating_sub(pad * 2 + sidebar_w + gap).max(120);
    let sidebar_x = stage_x + stage_w + gap;

    // 左侧圆角视频主舞台容器 (#0B1118)
    let stage_radius = (h / 50).clamp(10, 18);
    fill_rounded_rect(
        canvas,
        w,
        h,
        stage_x,
        body_y,
        stage_w,
        body_h,
        stage_radius,
        [11, 17, 24, 255],
    );

    let inner_pad = (gap / 2).max(6);
    let ix = stage_x + inner_pad;
    let iy = body_y + inner_pad;
    let iw = stage_w.saturating_sub(inner_pad * 2).max(32);
    let ih = body_h.saturating_sub(inner_pad * 2).max(32);

    // 筛选有视频画面的参与者，决定主舞台显示内容
    let video_indices = collect_video_indices(state, video_frames);
    let focused_idx = resolve_focused_index(state, &video_indices);

    if let Some(fi) = focused_idx {
        // 焦点单人画面铺满左侧主舞台（与桌面端点击/单路视频一致）
        draw_tile(
            canvas,
            w,
            h,
            ix,
            iy,
            iw,
            ih,
            &state.participants[fi],
            video_frames,
            avatars,
            (stage_radius).saturating_sub(2),
            true,
        );
    } else if !video_indices.is_empty() {
        // 多路视频自适应宫格（仅在左侧舞台展示活跃视频）
        let list: Vec<&ParticipantState> = video_indices
            .iter()
            .map(|&i| &state.participants[i])
            .collect();
        draw_tile_grid(
            canvas,
            w,
            h,
            ix,
            iy,
            iw,
            ih,
            &list,
            video_frames,
            avatars,
            gap,
            12,
        );
    } else {
        // 纯语音通话：左侧舞台展示全部成员的大圆角宫格卡片
        let list: Vec<&ParticipantState> = state.participants.iter().collect();
        draw_tile_grid(
            canvas,
            w,
            h,
            ix,
            iy,
            iw,
            ih,
            &list,
            video_frames,
            avatars,
            gap,
            12,
        );
    }

    draw_rounded_rect_border(
        canvas,
        w,
        h,
        stage_x,
        body_y,
        stage_w,
        body_h,
        stage_radius,
        1,
        [28, 39, 52, 255],
    );

    // 右侧圆角成员列表卡片 (#1C2633)
    draw_desktop_sidebar(
        canvas,
        w,
        h,
        sidebar_x,
        body_y,
        sidebar_w,
        body_h,
        state,
        video_frames,
        avatars,
    );
}

/// 竖屏（移动端 Telegram 视频通话窗口样式）
fn render_portrait_mobile_call(
    canvas: &mut [u8],
    w: usize,
    h: usize,
    state: &RoomTimelineState,
    video_frames: &HashMap<String, DecodedImage>,
    avatars: &HashMap<String, DecodedImage>,
) {
    // 移动端深色背景渐变 #0B1016 -> #111822
    fill_gradient_bg(canvas, w, h, [11, 16, 22], [17, 24, 34]);

    let pad = (w / 32).clamp(10, 20);
    let gap = (w / 42).clamp(8, 14);
    let top_bar = (h / 18).clamp(40, 64);
    let bottom_safe = (h / 24).clamp(24, 48);

    // 顶部状态栏 + 居中录制指示点
    let bar_w = (w / 3).clamp(90, 180);
    let bar_h = (top_bar / 5).clamp(6, 10);
    let bx = (w.saturating_sub(bar_w)) / 2;
    let by = (top_bar.saturating_sub(bar_h)) / 2;
    fill_rounded_rect(
        canvas,
        w,
        h,
        bx,
        by,
        bar_w,
        bar_h,
        bar_h / 2,
        [38, 50, 66, 255],
    );
    draw_filled_circle(
        canvas,
        w,
        h,
        bx + bar_w + 12,
        top_bar / 2,
        (top_bar / 11).clamp(4, 6),
        [232, 82, 82, 255],
    );

    let usable_h = h.saturating_sub(top_bar + bottom_safe + pad).max(120);
    let stage_w = w.saturating_sub(pad * 2).max(64);
    let video_indices = collect_video_indices(state, video_frames);
    let focused_idx = resolve_focused_index(state, &video_indices);

    // 若有多名成员，下方留出移动端横向成员头像卡片条
    let show_strip = state.participants.len() > 1;
    let strip_h = if show_strip {
        (usable_h * 20 / 100).clamp(92, 190)
    } else {
        0
    };
    let main_h = if show_strip {
        usable_h.saturating_sub(strip_h + gap).max(120)
    } else {
        usable_h
    };
    let main_radius = (w / 30).clamp(12, 20);

    if let Some(fi) = focused_idx {
        draw_tile(
            canvas,
            w,
            h,
            pad,
            top_bar,
            stage_w,
            main_h,
            &state.participants[fi],
            video_frames,
            avatars,
            main_radius,
            true,
        );
    } else if !video_indices.is_empty() {
        let list: Vec<&ParticipantState> = video_indices
            .iter()
            .map(|&i| &state.participants[i])
            .collect();
        draw_tile_grid(
            canvas,
            w,
            h,
            pad,
            top_bar,
            stage_w,
            main_h,
            &list,
            video_frames,
            avatars,
            gap,
            main_radius,
        );
    } else {
        // 无视频时，上方显示焦点发言者或第一位成员大卡片
        let primary_idx = state
            .participants
            .iter()
            .position(|p| p.speaking)
            .unwrap_or(0);
        draw_tile(
            canvas,
            w,
            h,
            pad,
            top_bar,
            stage_w,
            main_h,
            &state.participants[primary_idx],
            video_frames,
            avatars,
            main_radius,
            true,
        );
    }

    if show_strip {
        let strip_y = top_bar + main_h + gap;
        // 横向成员卡片（最多展示 4 张，贴合移动端竖屏宽度）
        let max_cards = 4usize.min(state.participants.len());
        let card_w = (stage_w.saturating_sub(gap * (max_cards.saturating_sub(1)))) / max_cards;
        let card_radius = (w / 40).clamp(10, 16);
        for (idx, p) in state.participants.iter().take(max_cards).enumerate() {
            let cx = pad + idx * (card_w + gap);
            draw_tile(
                canvas,
                w,
                h,
                cx,
                strip_y,
                card_w,
                strip_h,
                p,
                video_frames,
                avatars,
                card_radius,
                false,
            );
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn draw_desktop_sidebar(
    canvas: &mut [u8],
    cw: usize,
    ch: usize,
    x: usize,
    y: usize,
    sw: usize,
    sh: usize,
    state: &RoomTimelineState,
    video_frames: &HashMap<String, DecodedImage>,
    avatars: &HashMap<String, DecodedImage>,
) {
    let radius = (ch / 56).clamp(10, 16);
    let row_h = (ch / 11).clamp(48, 68);
    let header_h = (row_h * 3 / 4).clamp(36, 48);
    let visible = ((sh.saturating_sub(header_h + 16)) / row_h)
        .max(1)
        .min(state.participants.len());
    let panel_h = (header_h + visible * row_h + 14).min(sh);

    // 侧边栏卡片底色 #1C2633
    fill_rounded_rect(canvas, cw, ch, x, y, sw, panel_h, radius, [28, 38, 51, 255]);
    draw_rounded_rect_border(
        canvas,
        cw,
        ch,
        x,
        y,
        sw,
        panel_h,
        radius,
        1,
        [38, 51, 68, 255],
    );

    // 侧边栏顶部分割条（对应“成员列表”标题区）
    let hdr_pill_w = (sw * 42 / 100).clamp(48, 120);
    fill_rounded_rect(
        canvas,
        cw,
        ch,
        x + 16,
        y + header_h / 2 - 4,
        hdr_pill_w,
        8,
        4,
        [60, 78, 98, 255],
    );
    fill_rect(
        canvas,
        cw,
        ch,
        x + 12,
        y + header_h,
        sw.saturating_sub(24),
        1,
        [38, 50, 66, 255],
    );

    for (idx, p) in state.participants.iter().take(visible).enumerate() {
        let ry = y + header_h + 6 + idx * row_h;
        let av_r = (row_h / 3).clamp(14, 22);
        let av_cx = x + 16 + av_r;
        let av_cy = ry + row_h / 2;

        if p.speaking {
            fill_rounded_rect(
                canvas,
                cw,
                ch,
                x + 6,
                ry + 2,
                sw.saturating_sub(12),
                row_h.saturating_sub(4),
                10,
                [35, 52, 68, 255],
            );
        }

        draw_avatar_circle(
            canvas,
            cw,
            ch,
            av_cx,
            av_cy,
            av_r,
            &p.user_id,
            avatars.get(&p.user_id),
            p.speaking,
        );

        // 昵称与状态占位胶囊条（按名字长度映射合理视觉宽度）
        let text_x = av_cx + av_r + 12;
        let max_text_w = sw.saturating_sub((text_x - x) + 34).max(20);
        let name_w = ((p.name.chars().count() * 9).clamp(32, 120)).min(max_text_w);
        fill_rounded_rect(
            canvas,
            cw,
            ch,
            text_x,
            av_cy.saturating_sub(9),
            name_w,
            7,
            3,
            [212, 222, 234, 255],
        );

        let has_video = p
            .active_video_track_id
            .as_ref()
            .is_some_and(|tid| video_frames.contains_key(tid));
        let sub_color = if p.speaking {
            [72, 209, 122, 255]
        } else if has_video {
            [77, 166, 255, 255]
        } else {
            [115, 134, 154, 255]
        };
        let sub_w = (max_text_w * 45 / 100).clamp(24, 68);
        fill_rounded_rect(
            canvas,
            cw,
            ch,
            text_x,
            av_cy + 3,
            sub_w,
            5,
            2,
            sub_color,
        );

        // 右侧状态圆点（发言绿 / 静音灰红 / 在线蓝）
        let status_color = if p.speaking {
            [72, 209, 122, 255]
        } else if p.muted {
            [132, 146, 162, 255]
        } else {
            [77, 166, 255, 255]
        };
        draw_filled_circle(
            canvas,
            cw,
            ch,
            x + sw.saturating_sub(18),
            av_cy,
            4,
            status_color,
        );
    }
}

fn collect_video_indices(
    state: &RoomTimelineState,
    video_frames: &HashMap<String, DecodedImage>,
) -> Vec<usize> {
    state
        .participants
        .iter()
        .enumerate()
        .filter_map(|(i, p)| {
            p.active_video_track_id
                .as_ref()
                .filter(|tid| video_frames.contains_key(*tid))
                .map(|_| i)
        })
        .collect()
}

fn resolve_focused_index(state: &RoomTimelineState, video_indices: &[usize]) -> Option<usize> {
    state
        .focused_user_id
        .as_ref()
        .and_then(|fid| state.participants.iter().position(|p| &p.user_id == fid))
        .or_else(|| {
            if video_indices.len() == 1 {
                Some(video_indices[0])
            } else {
                None
            }
        })
}

#[allow(clippy::too_many_arguments)]
fn draw_tile_grid(
    canvas: &mut [u8],
    cw: usize,
    ch: usize,
    x: usize,
    y: usize,
    gw: usize,
    gh: usize,
    list: &[&ParticipantState],
    video_frames: &HashMap<String, DecodedImage>,
    avatars: &HashMap<String, DecodedImage>,
    gap: usize,
    radius: usize,
) {
    let n = list.len().min(12);
    if n == 0 {
        return;
    }
    let cols = match n {
        1 => 1,
        2 => {
            if gw >= gh {
                2
            } else {
                1
            }
        }
        3..=4 => 2,
        5..=6 => {
            if gw >= gh {
                3
            } else {
                2
            }
        }
        7..=9 => 3,
        _ => 4,
    };
    let rows = n.div_ceil(cols).max(1);
    let cell_w = (gw.saturating_sub(gap * cols.saturating_sub(1))) / cols;
    let cell_h = (gh.saturating_sub(gap * rows.saturating_sub(1))) / rows;

    for (idx, p) in list.iter().take(n).enumerate() {
        let r = idx / cols;
        let c = idx % cols;
        let tx = x + c * (cell_w + gap);
        let ty = y + r * (cell_h + gap);
        draw_tile(
            canvas,
            cw,
            ch,
            tx,
            ty,
            cell_w,
            cell_h,
            p,
            video_frames,
            avatars,
            radius,
            n <= 2,
        );
    }
}

#[allow(clippy::too_many_arguments)]
fn draw_tile(
    canvas: &mut [u8],
    cw: usize,
    ch: usize,
    x: usize,
    y: usize,
    tw: usize,
    th: usize,
    p: &ParticipantState,
    video_frames: &HashMap<String, DecodedImage>,
    avatars: &HashMap<String, DecodedImage>,
    radius: usize,
    is_primary: bool,
) {
    let card_bg = if p.speaking {
        [24, 39, 54, 255]
    } else {
        [20, 29, 40, 255]
    };
    fill_rounded_rect(canvas, cw, ch, x, y, tw, th, radius, card_bg);

    let active_img = p
        .active_video_track_id
        .as_ref()
        .and_then(|tid| video_frames.get(tid));
    if let Some(img) = active_img {
        blit_letterbox(canvas, cw, ch, x, y, tw, th, img);
    } else {
        let av_r = if is_primary {
            (tw.min(th) / 5).clamp(26, 96)
        } else {
            (tw.min(th) / 4).clamp(18, 48)
        };
        let avatar = avatars.get(&p.user_id);
        draw_avatar_circle(
            canvas,
            cw,
            ch,
            x + tw / 2,
            y + th / 2,
            av_r,
            &p.user_id,
            avatar,
            p.speaking,
        );
    }

    // 左下角半透明成员状态胶囊（仿 Telegram 画面左下角头像+昵称+信号胶囊）
    let pill_h = (th / 14).clamp(18, 28);
    let pill_w = (tw / 3).clamp(58, 170).min(tw.saturating_sub(20));
    let px = x + 10;
    let py = y + th.saturating_sub(pill_h + 10);
    fill_rounded_rect(
        canvas,
        cw,
        ch,
        px,
        py,
        pill_w,
        pill_h,
        pill_h / 2,
        [10, 14, 20, 195],
    );
    let dot_color = if p.speaking {
        [72, 209, 122, 255]
    } else if p.muted {
        [224, 90, 90, 255]
    } else {
        [77, 166, 255, 255]
    };
    draw_filled_circle(
        canvas,
        cw,
        ch,
        px + pill_h / 2,
        py + pill_h / 2,
        (pill_h / 4).max(3),
        dot_color,
    );
    let bar_x = px + pill_h + 4;
    let bar_w = pill_w.saturating_sub(pill_h + 14);
    if bar_w >= 12 {
        fill_rounded_rect(
            canvas,
            cw,
            ch,
            bar_x,
            py + pill_h / 2 - 2,
            bar_w,
            4,
            2,
            [225, 233, 242, 220],
        );
    }

    // 发言中绘制 Telegram 绿色圆角高亮描边
    if p.speaking {
        draw_rounded_rect_border(
            canvas,
            cw,
            ch,
            x,
            y,
            tw,
            th,
            radius,
            3,
            [72, 209, 122, 255],
        );
    } else {
        draw_rounded_rect_border(
            canvas,
            cw,
            ch,
            x,
            y,
            tw,
            th,
            radius,
            1,
            [38, 52, 68, 255],
        );
    }
}

pub fn load_avatars_map(
    base_dir: &Path,
    manifest: &RecordingManifest,
) -> HashMap<String, DecodedImage> {
    let mut out = HashMap::new();
    for p in &manifest.participants {
        if p.avatar_file.is_empty() {
            continue;
        }
        let full = base_dir.join(&p.avatar_file);
        if let Ok(bytes) = fs::read(&full)
            && let Some(img) = decode_jpeg_to_rgba(&bytes)
        {
            out.insert(p.user_id.clone(), img);
        }
    }
    out
}

fn fill_solid_bg(buf: &mut [u8], w: usize, h: usize, rgba: [u8; 4]) {
    let total = w * h;
    for i in 0..total {
        let p = i * 4;
        buf[p..p + 4].copy_from_slice(&rgba);
    }
}

fn fill_gradient_bg(buf: &mut [u8], w: usize, h: usize, top: [u8; 3], bot: [u8; 3]) {
    for y in 0..h {
        let t = y as f32 / (h.max(1) as f32);
        let r = (top[0] as f32 + (bot[0] as f32 - top[0] as f32) * t) as u8;
        let g = (top[1] as f32 + (bot[1] as f32 - top[1] as f32) * t) as u8;
        let b = (top[2] as f32 + (bot[2] as f32 - top[2] as f32) * t) as u8;
        let row = y * w * 4;
        for x in 0..w {
            let p = row + x * 4;
            buf[p] = r;
            buf[p + 1] = g;
            buf[p + 2] = b;
            buf[p + 3] = 255;
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn fill_rect(
    buf: &mut [u8],
    cw: usize,
    ch: usize,
    x: usize,
    y: usize,
    rw: usize,
    rh: usize,
    rgba: [u8; 4],
) {
    let x2 = (x + rw).min(cw);
    let y2 = (y + rh).min(ch);
    let a = rgba[3] as u32;
    let inv = 255 - a;
    for py in y..y2 {
        let row = py * cw * 4;
        for px in x..x2 {
            let p = row + px * 4;
            if a == 255 {
                buf[p..p + 4].copy_from_slice(&rgba);
            } else {
                buf[p] = ((buf[p] as u32 * inv + rgba[0] as u32 * a) / 255) as u8;
                buf[p + 1] = ((buf[p + 1] as u32 * inv + rgba[1] as u32 * a) / 255) as u8;
                buf[p + 2] = ((buf[p + 2] as u32 * inv + rgba[2] as u32 * a) / 255) as u8;
                buf[p + 3] = 255;
            }
        }
    }
}

#[inline]
fn inside_rounded_rect(lx: usize, ly: usize, rw: usize, rh: usize, r: usize) -> bool {
    if r == 0 {
        return true;
    }
    let rx = if lx < r {
        r - lx
    } else if lx >= rw - r {
        lx - (rw - r - 1)
    } else {
        return true;
    };
    let ry = if ly < r {
        r - ly
    } else if ly >= rh - r {
        ly - (rh - r - 1)
    } else {
        return true;
    };
    rx * rx + ry * ry <= r * r
}

#[allow(clippy::too_many_arguments)]
fn fill_rounded_rect(
    buf: &mut [u8],
    cw: usize,
    ch: usize,
    x: usize,
    y: usize,
    rw: usize,
    rh: usize,
    radius: usize,
    rgba: [u8; 4],
) {
    if rw == 0 || rh == 0 {
        return;
    }
    let r = radius.min(rw / 2).min(rh / 2);
    let x2 = (x + rw).min(cw);
    let y2 = (y + rh).min(ch);
    let a = rgba[3] as u32;
    let inv = 255 - a;
    for py in y..y2 {
        let ly = py - y;
        let row = py * cw * 4;
        for px in x..x2 {
            let lx = px - x;
            if !inside_rounded_rect(lx, ly, rw, rh, r) {
                continue;
            }
            let p = row + px * 4;
            if a == 255 {
                buf[p..p + 4].copy_from_slice(&rgba);
            } else {
                buf[p] = ((buf[p] as u32 * inv + rgba[0] as u32 * a) / 255) as u8;
                buf[p + 1] = ((buf[p + 1] as u32 * inv + rgba[1] as u32 * a) / 255) as u8;
                buf[p + 2] = ((buf[p + 2] as u32 * inv + rgba[2] as u32 * a) / 255) as u8;
                buf[p + 3] = 255;
            }
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn draw_rounded_rect_border(
    buf: &mut [u8],
    cw: usize,
    ch: usize,
    x: usize,
    y: usize,
    rw: usize,
    rh: usize,
    radius: usize,
    thick: usize,
    rgba: [u8; 4],
) {
    if rw <= thick * 2 || rh <= thick * 2 || thick == 0 {
        return;
    }
    let r = radius.min(rw / 2).min(rh / 2);
    let ir = r.saturating_sub(thick);
    let iw = rw - thick * 2;
    let ih = rh - thick * 2;
    let x2 = (x + rw).min(cw);
    let y2 = (y + rh).min(ch);
    for py in y..y2 {
        let ly = py - y;
        let row = py * cw * 4;
        for px in x..x2 {
            let lx = px - x;
            if !inside_rounded_rect(lx, ly, rw, rh, r) {
                continue;
            }
            let in_inner = lx >= thick
                && lx < rw - thick
                && ly >= thick
                && ly < rh - thick
                && inside_rounded_rect(lx - thick, ly - thick, iw, ih, ir);
            if !in_inner {
                let p = row + px * 4;
                buf[p..p + 4].copy_from_slice(&rgba);
            }
        }
    }
}

fn draw_filled_circle(
    buf: &mut [u8],
    cw: usize,
    ch: usize,
    cx: usize,
    cy: usize,
    r: usize,
    rgba: [u8; 4],
) {
    let r2 = (r * r) as isize;
    let y0 = cy.saturating_sub(r);
    let y1 = (cy + r + 1).min(ch);
    let x0 = cx.saturating_sub(r);
    let x1 = (cx + r + 1).min(cw);
    for py in y0..y1 {
        let dy = py as isize - cy as isize;
        for px in x0..x1 {
            let dx = px as isize - cx as isize;
            if dx * dx + dy * dy <= r2 {
                let p = (py * cw + px) * 4;
                buf[p..p + 4].copy_from_slice(&rgba);
            }
        }
    }
}

#[allow(clippy::too_many_arguments)]
fn draw_avatar_circle(
    buf: &mut [u8],
    cw: usize,
    ch: usize,
    cx: usize,
    cy: usize,
    r: usize,
    user_id: &str,
    avatar: Option<&DecodedImage>,
    speaking: bool,
) {
    if speaking {
        draw_filled_circle(buf, cw, ch, cx, cy, r + 4, [72, 209, 122, 255]);
    }
    let palette = [
        [82, 136, 193, 255],
        [92, 168, 114, 255],
        [204, 126, 74, 255],
        [152, 108, 194, 255],
        [78, 164, 198, 255],
    ];
    let hash = user_id
        .bytes()
        .fold(0usize, |acc, b| acc.wrapping_add(b as usize));
    let color = palette[hash % palette.len()];

    let r2 = (r * r) as isize;
    let y0 = cy.saturating_sub(r);
    let y1 = (cy + r + 1).min(ch);
    let x0 = cx.saturating_sub(r);
    let x1 = (cx + r + 1).min(cw);
    let diam = (r * 2).max(1);
    for py in y0..y1 {
        let dy = py as isize - cy as isize;
        for px in x0..x1 {
            let dx = px as isize - cx as isize;
            if dx * dx + dy * dy <= r2 {
                let p = (py * cw + px) * 4;
                if let Some(img) = avatar
                    && img.width > 0
                    && img.height > 0
                {
                    let sx = ((px - x0) * img.width / diam).min(img.width - 1);
                    let sy = ((py - y0) * img.height / diam).min(img.height - 1);
                    let sp = (sy * img.width + sx) * 4;
                    buf[p..p + 4].copy_from_slice(&img.rgba[sp..sp + 4]);
                } else {
                    buf[p..p + 4].copy_from_slice(&color);
                }
            }
        }
    }
}

#[allow(clippy::too_many_arguments)]
pub fn blit_letterbox(
    dst: &mut [u8],
    cw: usize,
    ch: usize,
    dx: usize,
    dy: usize,
    dw: usize,
    dh: usize,
    src: &DecodedImage,
) {
    if src.width == 0 || src.height == 0 || dw == 0 || dh == 0 {
        return;
    }
    let scale = (dw as f64 / src.width as f64).min(dh as f64 / src.height as f64);
    let rw = ((src.width as f64 * scale).round() as usize).clamp(1, dw);
    let rh = ((src.height as f64 * scale).round() as usize).clamp(1, dh);
    let ox = dx + (dw - rw) / 2;
    let oy = dy + (dh - rh) / 2;
    for y in 0..rh {
        let ty = oy + y;
        if ty >= ch {
            break;
        }
        let sy = (y * src.height / rh).min(src.height - 1);
        for x in 0..rw {
            let tx = ox + x;
            if tx >= cw {
                break;
            }
            let sx = (x * src.width / rw).min(src.width - 1);
            let sp = (sy * src.width + sx) * 4;
            let dp = (ty * cw + tx) * 4;
            dst[dp..dp + 4].copy_from_slice(&src.rgba[sp..sp + 4]);
        }
    }
}
