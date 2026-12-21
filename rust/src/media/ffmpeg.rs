//! FFmpeg 引擎发现、硬件加速能力探测以及通用音视频编码支持。
use crate::media::mpv_ffi::probe_mpv_runtime;
use serde_json::{Value, json};
use std::{
    path::{Path, PathBuf},
    process::{Command, Stdio},
    sync::OnceLock,
};

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

#[cfg(target_os = "windows")]
pub const CREATE_NO_WINDOW: u32 = 0x0800_0000;

/// 为子进程隐藏控制台窗口（Windows 桌面端不闪烁黑框）。
pub fn configure_background_command(cmd: &mut Command) -> &mut Command {
    #[cfg(target_os = "windows")]
    {
        cmd.creation_flags(CREATE_NO_WINDOW);
    }
    cmd
}

/// 查找可用的 FFmpeg 可执行路径：优先用户指定路径，其次应用同目录，再次系统常见安装位置与 PATH。
pub fn resolve_ffmpeg_path(custom_path: Option<&str>) -> Option<PathBuf> {
    if let Some(raw) = custom_path.map(str::trim).filter(|s| !s.is_empty()) {
        let p = PathBuf::from(raw);
        if p.is_file() {
            return Some(p);
        }
    }
    if let Ok(exe) = std::env::current_exe()
        && let Some(dir) = exe.parent()
    {
        #[cfg(target_os = "windows")]
        let names = ["ffmpeg.exe", r"bin\ffmpeg.exe"];
        #[cfg(not(target_os = "windows"))]
        let names = ["ffmpeg", "bin/ffmpeg"];
        for rel in names {
            let p = dir.join(rel);
            if p.is_file() {
                return Some(p);
            }
        }
    }

    #[cfg(target_os = "windows")]
    for known in [
        r"C:\ffmpeg\bin\ffmpeg.exe",
        r"C:\Program Files\ffmpeg\bin\ffmpeg.exe",
        r"D:\ffmpeg\bin\ffmpeg.exe",
    ] {
        let p = Path::new(known);
        if p.is_file() {
            return Some(p.to_path_buf());
        }
    }

    #[cfg(target_os = "macos")]
    for known in ["/opt/homebrew/bin/ffmpeg", "/usr/local/bin/ffmpeg"] {
        let p = Path::new(known);
        if p.is_file() {
            return Some(p.to_path_buf());
        }
    }

    #[cfg(target_os = "windows")]
    let bin = "ffmpeg.exe";
    #[cfg(not(target_os = "windows"))]
    let bin = "ffmpeg";

    let mut probe = Command::new(bin);
    configure_background_command(&mut probe);
    if probe
        .arg("-version")
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .is_ok_and(|s| s.success())
    {
        return Some(PathBuf::from(bin));
    }
    None
}

#[derive(Clone, Debug, Default)]
pub struct FfmpegCapabilities {
    pub available: bool,
    pub path: String,
    pub version: String,
    pub hwaccels: Vec<String>,
    pub h264_encoders: Vec<String>,
}

static CACHED_FFMPEG: OnceLock<FfmpegCapabilities> = OnceLock::new();

fn probe_ffmpeg_uncached(custom_path: Option<&str>) -> FfmpegCapabilities {
    let Some(path) = resolve_ffmpeg_path(custom_path) else {
        return FfmpegCapabilities::default();
    };
    let mut caps = FfmpegCapabilities {
        available: true,
        path: path.to_string_lossy().into_owned(),
        version: String::new(),
        hwaccels: Vec::new(),
        h264_encoders: Vec::new(),
    };

    if let Ok(out) = configure_background_command(&mut Command::new(&path))
        .arg("-version")
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        && out.status.success()
    {
        let text = String::from_utf8_lossy(&out.stdout);
        if let Some(first) = text.lines().next() {
            caps.version = first.trim().to_owned();
        }
    }

    if let Ok(out) = configure_background_command(&mut Command::new(&path))
        .args(["-hide_banner", "-hwaccels"])
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        && out.status.success()
    {
        let text = String::from_utf8_lossy(&out.stdout);
        for line in text.lines().skip(1) {
            let trimmed = line.trim();
            if !trimmed.is_empty() && !trimmed.contains(':') {
                caps.hwaccels.push(trimmed.to_owned());
            }
        }
    }

    if let Ok(out) = configure_background_command(&mut Command::new(&path))
        .args(["-hide_banner", "-encoders"])
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output()
        && out.status.success()
    {
        let text = String::from_utf8_lossy(&out.stdout);
        for wanted in [
            "h264_nvenc",
            "h264_qsv",
            "h264_amf",
            "h264_mf",
            "h264_videotoolbox",
            "h264_vaapi",
            "libx264",
            "libopenh264",
        ] {
            if text.contains(wanted) {
                caps.h264_encoders.push(wanted.to_owned());
            }
        }
    }

    caps
}

pub fn probe_ffmpeg_capabilities(custom_path: Option<&str>) -> FfmpegCapabilities {
    if custom_path.is_some_and(|s| !s.trim().is_empty()) {
        return probe_ffmpeg_uncached(custom_path);
    }
    CACHED_FFMPEG
        .get_or_init(|| probe_ffmpeg_uncached(None))
        .clone()
}

/// 选择当前平台优先使用的 FFmpeg 硬件解码器。
pub fn pick_best_hwaccel(requested: &str, available: &[String]) -> Option<String> {
    let req = requested.trim().to_ascii_lowercase();
    if req == "none" || req == "off" || req == "software" {
        return None;
    }
    if req != "auto" && !req.is_empty() {
        if available.iter().any(|h| h.eq_ignore_ascii_case(&req)) {
            return Some(req);
        }
        return None;
    }
    #[cfg(target_os = "windows")]
    let order = ["d3d11va", "cuda", "qsv", "dxva2"];
    #[cfg(target_os = "macos")]
    let order = ["videotoolbox"];
    #[cfg(target_os = "linux")]
    let order = ["vaapi", "cuda", "qsv", "vdpau"];
    #[cfg(not(any(target_os = "windows", target_os = "macos", target_os = "linux")))]
    let order: [&str; 0] = [];

    for cand in order {
        if available.iter().any(|h| h.eq_ignore_ascii_case(cand)) {
            return Some(cand.to_owned());
        }
    }
    None
}

/// 选择当前平台最优 H.264 视频编码器（硬件优先，自动回退至 libx264）。
pub fn pick_best_h264_encoder(available: &[String]) -> &'static str {
    let order = [
        "h264_nvenc",
        "h264_qsv",
        "h264_amf",
        "h264_videotoolbox",
        "h264_vaapi",
        "h264_mf",
        "libx264",
        "libopenh264",
    ];
    for cand in order {
        if available.iter().any(|e| e == cand) {
            return cand;
        }
    }
    "libx264"
}

/// 汇总当前运行环境下的 libmpv 与 FFmpeg 能力，供界面展示与配置参考。
pub fn media_capabilities_json(custom_ffmpeg: Option<&str>) -> Value {
    let mpv = probe_mpv_runtime();
    let ff = probe_ffmpeg_capabilities(custom_ffmpeg);
    json!({
        "mpv": mpv.to_json(),
        "ffmpeg": {
            "available": ff.available,
            "path": ff.path,
            "version": ff.version,
            "hwaccels": ff.hwaccels,
            "h264Encoders": ff.h264_encoders,
        }
    })
}

static WORKING_H264_ENCODER: OnceLock<String> = OnceLock::new();

/// 实测并缓存当前机器真正可用的最优 H.264 编码器（避免仅编译支持但缺少对应显卡驱动导致启动失败）。
pub fn pick_working_h264_encoder(ffmpeg_path: &Path, available: &[String]) -> String {
    WORKING_H264_ENCODER
        .get_or_init(|| {
            let order = [
                "h264_nvenc",
                "h264_qsv",
                "h264_amf",
                "h264_videotoolbox",
                "h264_vaapi",
                "h264_mf",
                "libx264",
                "libopenh264",
            ];
            for cand in order {
                if !available.iter().any(|e| e == cand) {
                    continue;
                }
                if cand == "libx264" || cand == "libopenh264" {
                    return cand.to_owned();
                }
                let ok = configure_background_command(&mut Command::new(ffmpeg_path))
                    .args([
                        "-hide_banner",
                        "-loglevel",
                        "error",
                        "-f",
                        "lavfi",
                        "-i",
                        "color=black:s=128x128:d=0.05",
                        "-frames:v",
                        "1",
                        "-pix_fmt",
                        "yuv420p",
                        "-c:v",
                        cand,
                        "-f",
                        "null",
                        "-",
                    ])
                    .stdin(Stdio::null())
                    .stdout(Stdio::null())
                    .stderr(Stdio::null())
                    .status()
                    .is_ok_and(|s| s.success());
                if ok {
                    return cand.to_owned();
                }
            }
            pick_best_h264_encoder(available).to_owned()
        })
        .clone()
}
