//! 根据 `session.yhrec.json` 的统一时间码操作记录、成员头像与各原始视频轨，
//! 离线重新渲染 Telegram 风格的视频通话窗口画面（动态宫格、说话发光描边、头像卡片与占位画面）。
use crate::call_recording::manifest::{RecordingManifest, TimelineEvent};
use jpeg_encoder::{ColorType, Encoder as JpegEncoder};
use std::{collections::HashMap, fs, path::Path};

#[derive(Clone, Debug)]
pub struct DecodedImage {
    pub width: usize,
    pub height: usize,
    pub rgba: Vec<u8>,
}

/// 极简解码本地 JPEG / PNG 像素图（零额外重依赖：对本程序生成的 JPEG 及头像做纯 Rust 轻量解析，
/// 若遇不支持格式则返回 None 自动回退为 Telegram 风格首字母彩色头像圆盘）。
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
    fill_gradient_bg(&mut canvas, w, h, [16, 23, 33], [11, 16, 24]);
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

/// 重新渲染完整视频通话舞台帧（支持焦点主画面 + 底部缩略栏，或自适应 Telegram 宫格 + 说话发光边框）。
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
    fill_gradient_bg(&mut canvas, w, h, [15, 22, 32], [10, 15, 22]);

    let pad = (w.min(h) / 48).max(12);
    let gap = (w.min(h) / 64).max(10);
    let top_bar = (h / 18).clamp(32, 56);
    let stage_x = pad;
    let stage_y = top_bar;
    let stage_w = w.saturating_sub(pad * 2).max(16);
    let stage_h = h.saturating_sub(top_bar + pad).max(16);

    // 顶栏状态条背景
    fill_rect(
        &mut canvas,
        w,
        h,
        0,
        0,
        w,
        top_bar.saturating_sub(4),
        [20, 29, 41, 255],
    );
    // 顶栏录制指示红点
    draw_filled_circle(
        &mut canvas,
        w,
        h,
        pad + 10,
        top_bar / 2,
        5,
        [224, 90, 90, 255],
    );

    // 查找焦点用户（若用户点击放大，或当前唯一开启视频者优先）
    let focused_idx = state
        .focused_user_id
        .as_ref()
        .and_then(|fid| state.participants.iter().position(|p| &p.user_id == fid))
        .or_else(|| {
            let video_indices: Vec<usize> = state
                .participants
                .iter()
                .enumerate()
                .filter_map(|(i, p)| {
                    p.active_video_track_id
                        .as_ref()
                        .filter(|tid| video_frames.contains_key(*tid))
                        .map(|_| i)
                })
                .collect();
            if video_indices.len() == 1 && state.participants.len() > 1 {
                Some(video_indices[0])
            } else {
                None
            }
        });

    if let Some(fi) = focused_idx
        && state.participants.len() > 1
    {
        let strip_h = (stage_h / 5).clamp(84, 180);
        let main_h = stage_h.saturating_sub(strip_h + gap).max(64);
        draw_tile(
            &mut canvas,
            w,
            h,
            stage_x,
            stage_y,
            stage_w,
            main_h,
            &state.participants[fi],
            video_frames,
            avatars,
        );
        let others: Vec<&ParticipantState> = state
            .participants
            .iter()
            .enumerate()
            .filter_map(|(i, p)| (i != fi).then_some(p))
            .collect();
        let count = others.len().min(6);
        let tile_w = (stage_w.saturating_sub(gap * count.saturating_sub(1))) / count.max(1);
        for (idx, p) in others.into_iter().take(count).enumerate() {
            let tx = stage_x + idx * (tile_w + gap);
            let ty = stage_y + main_h + gap;
            draw_tile(
                &mut canvas,
                w,
                h,
                tx,
                ty,
                tile_w,
                strip_h,
                p,
                video_frames,
                avatars,
            );
        }
        return canvas;
    }

    let n = state.participants.len().min(12);
    let cols = match n {
        0 | 1 => 1,
        2 => {
            if w >= h {
                2
            } else {
                1
            }
        }
        3..=4 => 2,
        5..=6 => {
            if w >= h {
                3
            } else {
                2
            }
        }
        7..=9 => 3,
        _ => 4,
    };
    let rows = n.div_ceil(cols).max(1);
    let cell_w = (stage_w.saturating_sub(gap * cols.saturating_sub(1))) / cols;
    let cell_h = (stage_h.saturating_sub(gap * rows.saturating_sub(1))) / rows;

    for (idx, p) in state.participants.iter().take(n).enumerate() {
        let r = idx / cols;
        let c = idx % cols;
        let tx = stage_x + c * (cell_w + gap);
        let ty = stage_y + r * (cell_h + gap);
        draw_tile(
            &mut canvas,
            w,
            h,
            tx,
            ty,
            cell_w,
            cell_h,
            p,
            video_frames,
            avatars,
        );
    }

    canvas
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
) {
    let card_bg = if p.speaking {
        [27, 45, 62, 255]
    } else {
        [24, 34, 46, 255]
    };
    fill_rect(canvas, cw, ch, x, y, tw, th, card_bg);

    let active_img = p
        .active_video_track_id
        .as_ref()
        .and_then(|tid| video_frames.get(tid));
    if let Some(img) = active_img {
        blit_letterbox(canvas, cw, ch, x, y, tw, th, img);
    } else {
        let radius = (tw.min(th) / 4).clamp(20, 96);
        let avatar = avatars.get(&p.user_id);
        draw_avatar_circle(
            canvas,
            cw,
            ch,
            x + tw / 2,
            y + th / 2,
            radius,
            &p.user_id,
            avatar,
            p.speaking,
        );
    }

    // 底部发言状态角标指示条
    let badge_h = (th / 14).clamp(16, 26);
    let badge_w = (tw / 3).clamp(48, 160).min(tw.saturating_sub(16));
    let bx = x + 10;
    let by = y + th.saturating_sub(badge_h + 10);
    fill_rect(canvas, cw, ch, bx, by, badge_w, badge_h, [10, 14, 20, 190]);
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
        bx + badge_h / 2,
        by + badge_h / 2,
        (badge_h / 4).max(3),
        dot_color,
    );

    // 发言中绘制 Telegram 绿色高亮描边
    if p.speaking {
        draw_rect_border(canvas, cw, ch, x, y, tw, th, 3, [72, 209, 122, 255]);
    } else {
        draw_rect_border(canvas, cw, ch, x, y, tw, th, 1, [42, 58, 76, 255]);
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

#[allow(clippy::too_many_arguments)]
fn draw_rect_border(
    buf: &mut [u8],
    cw: usize,
    ch: usize,
    x: usize,
    y: usize,
    rw: usize,
    rh: usize,
    thick: usize,
    rgba: [u8; 4],
) {
    fill_rect(buf, cw, ch, x, y, rw, thick, rgba);
    fill_rect(
        buf,
        cw,
        ch,
        x,
        y + rh.saturating_sub(thick),
        rw,
        thick,
        rgba,
    );
    fill_rect(buf, cw, ch, x, y, thick, rh, rgba);
    fill_rect(
        buf,
        cw,
        ch,
        x + rw.saturating_sub(thick),
        y,
        thick,
        rh,
        rgba,
    );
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
        draw_filled_circle(buf, cw, ch, cx, cy, r + 6, [72, 209, 122, 255]);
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
