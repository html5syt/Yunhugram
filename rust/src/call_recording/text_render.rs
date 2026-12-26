//! 纯 Rust 跨平台文字光栅化器（基于 ab_glyph + 系统 CJK 无衬线字体，零 C 依赖）：
//! 用于通话录制离线重渲染阶段在画面顶栏、成员列表与画面角标中绘制真实中英文标题、昵称、人数、时长与状态文字。
use ab_glyph::{Font, FontArc, FontVec, PxScale, ScaleFont, point};
use std::{fs, sync::OnceLock};

static SYSTEM_FONT: OnceLock<Option<FontArc>> = OnceLock::new();

fn system_font() -> Option<&'static FontArc> {
    SYSTEM_FONT
        .get_or_init(|| {
            let candidates: &[&str] = &[
                // Windows (Microsoft YaHei / SimHei / Segoe UI)
                r"C:\Windows\Fonts\msyh.ttc",
                r"C:\Windows\Fonts\msyhbd.ttc",
                r"C:\Windows\Fonts\msyh.ttf",
                r"C:\Windows\Fonts\simhei.ttf",
                r"C:\Windows\Fonts\simsun.ttc",
                r"C:\Windows\Fonts\segoeui.ttf",
                r"C:\Windows\Fonts\arial.ttf",
                // macOS
                "/System/Library/Fonts/PingFang.ttc",
                "/System/Library/Fonts/STHeiti Medium.ttc",
                "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
                "/System/Library/Fonts/Helvetica.ttc",
                // Linux
                "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
                "/usr/share/fonts/noto-cjk/NotoSansCJK-Regular.ttc",
                "/usr/share/fonts/truetype/noto/NotoSansCJK-Regular.ttc",
                "/usr/share/fonts/truetype/wqy/wqy-zenhei.ttc",
                "/usr/share/fonts/truetype/wqy/wqy-microhei.ttc",
                "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
                // Android
                "/system/fonts/NotoSansCJK-Regular.ttc",
                "/system/fonts/DroidSansFallback.ttf",
                "/system/fonts/Roboto-Regular.ttf",
            ];
            for path in candidates {
                if let Ok(bytes) = fs::read(path) {
                    if let Ok(fv) = FontVec::try_from_vec_and_index(bytes.clone(), 0) {
                        return Some(FontArc::new(fv));
                    }
                    if let Ok(font) = FontArc::try_from_vec(bytes) {
                        return Some(font);
                    }
                }
            }
            None
        })
        .as_ref()
}

/// 测量单行文字渲染宽度（像素）。
pub fn measure_text_width(text: &str, px: f32) -> f32 {
    if text.is_empty() {
        return 0.0;
    }
    if let Some(font) = system_font() {
        let scaled = font.as_scaled(PxScale::from(px));
        let mut width = 0.0f32;
        let mut prev = None;
        for ch in text.chars() {
            let gid = scaled.glyph_id(ch);
            if let Some(p) = prev {
                width += scaled.kern(p, gid);
            }
            width += scaled.h_advance(gid);
            prev = Some(gid);
        }
        width
    } else {
        text.chars().count() as f32 * (px * 0.55)
    }
}

/// 将文字按最大像素宽度截断并在末尾添加省略号 `…`。
pub fn truncate_to_width(text: &str, px: f32, max_w: f32) -> String {
    if max_w <= 4.0 || text.is_empty() {
        return String::new();
    }
    if measure_text_width(text, px) <= max_w {
        return text.to_owned();
    }
    let ell_w = measure_text_width("…", px);
    let budget = (max_w - ell_w).max(0.0);
    let mut out = String::new();
    for ch in text.chars() {
        out.push(ch);
        if measure_text_width(&out, px) > budget {
            out.pop();
            break;
        }
    }
    if !out.is_empty() {
        out.push('…');
    }
    out
}

/// 在 RGBA 画布 `(x, y)`（左上角）绘制抗锯齿单行文字。
#[allow(clippy::too_many_arguments)]
pub fn draw_text(
    canvas: &mut [u8],
    cw: usize,
    ch: usize,
    x: f32,
    y: f32,
    text: &str,
    px: f32,
    rgba: [u8; 4],
) {
    if text.is_empty() || px <= 1.0 || rgba[3] == 0 {
        return;
    }
    let Some(font) = system_font() else {
        return;
    };
    let scaled = font.as_scaled(PxScale::from(px));
    let baseline = y + scaled.ascent();
    let mut cursor_x = x;
    let mut prev = None;
    let base_a = rgba[3] as f32 / 255.0;

    for ch_val in text.chars() {
        let gid = scaled.glyph_id(ch_val);
        if let Some(p) = prev {
            cursor_x += scaled.kern(p, gid);
        }
        let glyph = gid.with_scale_and_position(PxScale::from(px), point(cursor_x, baseline));
        if let Some(outlined) = font.outline_glyph(glyph) {
            let bounds = outlined.px_bounds();
            let ox = bounds.min.x.floor() as isize;
            let oy = bounds.min.y.floor() as isize;
            outlined.draw(|gx, gy, cov| {
                let cov = (cov * base_a).clamp(0.0, 1.0);
                if cov <= 0.004 {
                    return;
                }
                let px_x = ox + gx as isize;
                let px_y = oy + gy as isize;
                if px_x < 0 || px_y < 0 {
                    return;
                }
                let ux = px_x as usize;
                let uy = px_y as usize;
                if ux >= cw || uy >= ch {
                    return;
                }
                let a = (cov * 255.0).round() as u32;
                let inv = 255 - a;
                let idx = (uy * cw + ux) * 4;
                canvas[idx] = ((canvas[idx] as u32 * inv + rgba[0] as u32 * a) / 255) as u8;
                canvas[idx + 1] = ((canvas[idx + 1] as u32 * inv + rgba[1] as u32 * a) / 255) as u8;
                canvas[idx + 2] = ((canvas[idx + 2] as u32 * inv + rgba[2] as u32 * a) / 255) as u8;
                canvas[idx + 3] = 255;
            });
        }
        cursor_x += scaled.h_advance(gid);
        prev = Some(gid);
    }
}

/// 在 `(x, y)` 左对齐绘制并按 `max_w` 自动省略号截断。
#[allow(clippy::too_many_arguments)]
pub fn draw_text_ellipsis(
    canvas: &mut [u8],
    cw: usize,
    ch: usize,
    x: f32,
    y: f32,
    max_w: f32,
    text: &str,
    px: f32,
    rgba: [u8; 4],
) -> f32 {
    let clipped = truncate_to_width(text, px, max_w);
    let w = measure_text_width(&clipped, px);
    draw_text(canvas, cw, ch, x, y, &clipped, px, rgba);
    w
}

/// 以 `cx` 为水平中心绘制单行文字（超出 `max_w` 自动省略号截断），返回实际绘制宽度。
#[allow(clippy::too_many_arguments)]
pub fn draw_text_centered(
    canvas: &mut [u8],
    cw: usize,
    ch: usize,
    cx: f32,
    y: f32,
    max_w: f32,
    text: &str,
    px: f32,
    rgba: [u8; 4],
) -> f32 {
    let clipped = truncate_to_width(text, px, max_w);
    let w = measure_text_width(&clipped, px);
    draw_text(canvas, cw, ch, cx - w * 0.5, y, &clipped, px, rgba);
    w
}
