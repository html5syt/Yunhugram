//! 应用内通话本地录音与音视频录制器：
//! - 音频模式：内置零依赖 48kHz 双声道 16 位 PCM WAV 写入器，全平台（含移动端）原生可用；
//! - 音视频模式：通过 FFmpeg（优先显卡硬件 H.264 编码器，自动回退 libx264）与 AAC 伴音
//!   合成标准 MP4 文件（含 faststart 索引头），彻底替代老旧的自绘封装实现。
use crate::media::ffmpeg::{
    configure_background_command, pick_working_h264_encoder, probe_ffmpeg_capabilities,
    resolve_ffmpeg_path,
};
use base64::Engine as _;
use serde_json::{Value, json};
use std::{
    fs::File,
    io::{BufWriter, Seek, SeekFrom, Write},
    path::PathBuf,
    process::{Child, ChildStdin, Command, Stdio},
    sync::{Arc, Mutex},
    time::Instant,
};

const AUDIO_SAMPLE_RATE: u32 = 48_000;
const AUDIO_CHANNELS: u16 = 2;

/// 轻量级标准 RIFF/WAVE（48kHz 双声道 16 位小端 PCM）写入器。
struct SimpleWavWriter {
    writer: BufWriter<File>,
    data_bytes: u32,
    samples_written: u64,
}

impl SimpleWavWriter {
    fn create(path: &PathBuf) -> Result<Self, String> {
        let f = File::create(path).map_err(|e| format!("无法创建音频文件：{e}"))?;
        let mut writer = BufWriter::new(f);
        writer
            .write_all(&build_wav_header(0))
            .map_err(|e| format!("写入音频文件头失败：{e}"))?;
        Ok(Self {
            writer,
            data_bytes: 0,
            samples_written: 0,
        })
    }

    fn write_stereo_pcm(&mut self, samples: &[i16]) -> Result<(), String> {
        let mut bytes = Vec::with_capacity(samples.len() * 2);
        for &s in samples {
            bytes.extend_from_slice(&s.to_le_bytes());
        }
        self.writer
            .write_all(&bytes)
            .map_err(|e| format!("写入音频数据失败：{e}"))?;
        self.data_bytes = self.data_bytes.saturating_add(bytes.len() as u32);
        self.samples_written += (samples.len() / 2) as u64;
        Ok(())
    }

    fn finalize(mut self) -> Result<u64, String> {
        self.writer
            .flush()
            .map_err(|e| format!("刷新音频数据失败：{e}"))?;
        self.writer
            .seek(SeekFrom::Start(0))
            .map_err(|e| format!("定位音频文件头失败：{e}"))?;
        self.writer
            .write_all(&build_wav_header(self.data_bytes))
            .map_err(|e| format!("更新音频文件头失败：{e}"))?;
        self.writer
            .flush()
            .map_err(|e| format!("完成音频文件写入失败：{e}"))?;
        Ok(self.samples_written)
    }
}

fn build_wav_header(data_bytes: u32) -> [u8; 44] {
    let byte_rate = AUDIO_SAMPLE_RATE * (AUDIO_CHANNELS as u32) * 2;
    let block_align = AUDIO_CHANNELS * 2;
    let riff_size = 36u32.saturating_add(data_bytes);
    let mut h = [0u8; 44];
    h[0..4].copy_from_slice(b"RIFF");
    h[4..8].copy_from_slice(&riff_size.to_le_bytes());
    h[8..12].copy_from_slice(b"WAVE");
    h[12..16].copy_from_slice(b"fmt ");
    h[16..20].copy_from_slice(&16u32.to_le_bytes());
    h[20..22].copy_from_slice(&1u16.to_le_bytes()); // PCM
    h[22..24].copy_from_slice(&AUDIO_CHANNELS.to_le_bytes());
    h[24..28].copy_from_slice(&AUDIO_SAMPLE_RATE.to_le_bytes());
    h[28..32].copy_from_slice(&byte_rate.to_le_bytes());
    h[32..34].copy_from_slice(&block_align.to_le_bytes());
    h[34..36].copy_from_slice(&16u16.to_le_bytes());
    h[36..40].copy_from_slice(b"data");
    h[40..44].copy_from_slice(&data_bytes.to_le_bytes());
    h
}

struct ActiveFfmpegMp4 {
    ffmpeg_path: PathBuf,
    video_tmp: PathBuf,
    audio_tmp: PathBuf,
    video_child: Child,
    video_stdin: Option<ChildStdin>,
    audio_wav: SimpleWavWriter,
    width: u32,
    height: u32,
    video_frames: u64,
}

enum RecorderKind {
    Wav(SimpleWavWriter),
    Mp4(Box<ActiveFfmpegMp4>),
}

struct RecorderSession {
    path: PathBuf,
    title: String,
    started_at: Instant,
    kind: RecorderKind,
}

/// 线程安全的通话本地录制管理器，由核心引擎持有并响应界面录制控制命令。
#[derive(Clone, Default)]
pub struct CallRecorderManager {
    session: Arc<Mutex<Option<RecorderSession>>>,
}

impl CallRecorderManager {
    pub fn new() -> Self {
        Self::default()
    }

    /// 开始录制：根据 `record_video` 创建 WAV 音频文件或 FFmpeg H.264 + AAC 标准 MP4 视频文件。
    pub fn start(
        &self,
        path: &str,
        title: &str,
        record_video: bool,
        landscape: bool,
        fps: u32,
    ) -> Result<Value, String> {
        let mut guard = self
            .session
            .lock()
            .map_err(|_| "录制状态锁异常".to_owned())?;
        if guard.is_some() {
            return Err("当前已有正在进行的录音任务".to_owned());
        }
        let target = PathBuf::from(path);
        if let Some(parent) = target.parent()
            && !parent.as_os_str().is_empty()
        {
            std::fs::create_dir_all(parent).map_err(|e| format!("无法创建保存目录：{e}"))?;
        }
        let safe_fps = fps.clamp(5, 60);
        let started_at = Instant::now();
        let kind = if record_video {
            let ffmpeg_path = resolve_ffmpeg_path(None).ok_or_else(|| {
                "当前环境未找到 FFmpeg 引擎，无法录制视频，请改用纯音频录制或安装 FFmpeg".to_owned()
            })?;
            let caps = probe_ffmpeg_capabilities(None);
            let encoder = pick_working_h264_encoder(&ffmpeg_path, &caps.h264_encoders);
            let (w, h) = if landscape {
                (1280u32, 720u32)
            } else {
                (720u32, 1280u32)
            };
            let stamp = std::process::id();
            let video_tmp = target.with_extension(format!("v{stamp}.tmp.mp4"));
            let audio_tmp = target.with_extension(format!("a{stamp}.tmp.wav"));

            let mut cmd = Command::new(&ffmpeg_path);
            configure_background_command(&mut cmd);
            cmd.args([
                "-y",
                "-hide_banner",
                "-loglevel",
                "error",
                "-f",
                "rawvideo",
                "-pix_fmt",
                "rgba",
                "-s",
                &format!("{w}x{h}"),
                "-r",
                &safe_fps.to_string(),
                "-i",
                "pipe:0",
                "-c:v",
                &encoder,
                "-pix_fmt",
                "yuv420p",
            ]);
            if encoder == "libx264" {
                cmd.args(["-preset", "veryfast", "-crf", "23"]);
            } else {
                cmd.args(["-b:v", "2500k"]);
            }
            cmd.args(["-movflags", "+faststart"]);
            cmd.arg(&video_tmp);
            cmd.stdin(Stdio::piped())
                .stdout(Stdio::null())
                .stderr(Stdio::null());

            let mut video_child = cmd
                .spawn()
                .map_err(|e| format!("启动 FFmpeg 视频录制进程失败：{e}"))?;
            let video_stdin = video_child.stdin.take();
            let audio_wav = SimpleWavWriter::create(&audio_tmp)?;

            RecorderKind::Mp4(Box::new(ActiveFfmpegMp4 {
                ffmpeg_path,
                video_tmp,
                audio_tmp,
                video_child,
                video_stdin,
                audio_wav,
                width: w,
                height: h,
                video_frames: 0,
            }))
        } else {
            RecorderKind::Wav(SimpleWavWriter::create(&target)?)
        };

        *guard = Some(RecorderSession {
            path: target.clone(),
            title: title.to_owned(),
            started_at,
            kind,
        });

        Ok(json!({
            "active": true,
            "path": target.to_string_lossy(),
            "title": title,
            "recordVideo": record_video,
            "landscape": landscape,
        }))
    }

    /// 写入 16 位交错 PCM 音频片段（自动重采样／扩声道至 48kHz 双声道）。
    pub fn push_audio_pcm_base64(
        &self,
        pcm_b64: &str,
        sample_rate: u32,
        channels: u16,
    ) -> Result<Value, String> {
        let raw = base64::engine::general_purpose::STANDARD
            .decode(pcm_b64)
            .map_err(|e| format!("音频数据解码失败：{e}"))?;
        let pcm: Vec<i16> = raw
            .as_chunks::<2>()
            .0
            .iter()
            .map(|&c| i16::from_le_bytes(c))
            .collect();
        self.push_audio_pcm(&pcm, sample_rate, channels)
    }

    pub fn push_audio_pcm(
        &self,
        pcm: &[i16],
        sample_rate: u32,
        channels: u16,
    ) -> Result<Value, String> {
        if pcm.is_empty() {
            return Ok(json!({"ok": true}));
        }
        let stereo_48k = normalize_to_48k_stereo(pcm, sample_rate.max(8000), channels.clamp(1, 2));
        if stereo_48k.is_empty() {
            return Ok(json!({"ok": true}));
        }
        let mut guard = self
            .session
            .lock()
            .map_err(|_| "录制状态锁异常".to_owned())?;
        let Some(sess) = guard.as_mut() else {
            return Ok(json!({"ok": false}));
        };
        match &mut sess.kind {
            RecorderKind::Wav(wav) => wav.write_stereo_pcm(&stereo_48k)?,
            RecorderKind::Mp4(mp4) => mp4.audio_wav.write_stereo_pcm(&stereo_48k)?,
        }
        Ok(json!({"ok": true}))
    }

    /// 写入一帧 RGBA 画面（按选定的横屏／竖屏尺寸居中缩放后交由 FFmpeg 编码）。
    pub fn push_video_rgba_base64(
        &self,
        rgba_b64: &str,
        src_w: u32,
        src_h: u32,
    ) -> Result<Value, String> {
        let rgba = base64::engine::general_purpose::STANDARD
            .decode(rgba_b64)
            .map_err(|e| format!("视频帧解码失败：{e}"))?;
        self.push_video_rgba(&rgba, src_w, src_h)
    }

    pub fn push_video_rgba(&self, rgba: &[u8], src_w: u32, src_h: u32) -> Result<Value, String> {
        if src_w == 0 || src_h == 0 || rgba.len() < (src_w as usize) * (src_h as usize) * 4 {
            return Ok(json!({"ok": false}));
        }
        let mut guard = self
            .session
            .lock()
            .map_err(|_| "录制状态锁异常".to_owned())?;
        let Some(sess) = guard.as_mut() else {
            return Ok(json!({"ok": false}));
        };
        let RecorderKind::Mp4(mp4) = &mut sess.kind else {
            return Ok(json!({"ok": false}));
        };
        let scaled = letterbox_scale_rgba(
            rgba,
            src_w as usize,
            src_h as usize,
            mp4.width as usize,
            mp4.height as usize,
        );
        if let Some(ref mut stdin) = mp4.video_stdin {
            stdin
                .write_all(&scaled)
                .map_err(|e| format!("写入视频帧至 FFmpeg 失败：{e}"))?;
            mp4.video_frames += 1;
        }
        Ok(json!({"ok": true, "videoFrames": mp4.video_frames}))
    }

    /// 结束当前录制并由 FFmpeg 完成 MP4 封装与音频合成。
    pub fn stop(&self) -> Result<Value, String> {
        let mut guard = self
            .session
            .lock()
            .map_err(|_| "录制状态锁异常".to_owned())?;
        let Some(sess) = guard.take() else {
            return Ok(json!({"active": false}));
        };
        let duration_ms = sess.started_at.elapsed().as_millis() as u64;
        let path = sess.path.clone();
        let title = sess.title.clone();
        let (video_frames, audio_samples) = match sess.kind {
            RecorderKind::Wav(wav) => (0u64, wav.finalize()?),
            RecorderKind::Mp4(mut mp4) => {
                if mp4.video_frames == 0
                    && let Some(ref mut stdin) = mp4.video_stdin
                {
                    let blank = make_blank_rgba(mp4.width as usize, mp4.height as usize);
                    let _ = stdin.write_all(&blank);
                    mp4.video_frames = 1;
                }
                drop(mp4.video_stdin.take());
                let v_status = mp4
                    .video_child
                    .wait()
                    .map_err(|e| format!("等待视频编码完成失败：{e}"))?;
                let audio_samples = mp4.audio_wav.finalize()?;
                if !v_status.success() {
                    let _ = std::fs::remove_file(&mp4.video_tmp);
                    let _ = std::fs::remove_file(&mp4.audio_tmp);
                    return Err("FFmpeg 视频编码异常结束".to_owned());
                }

                if audio_samples > 0 {
                    let mux_ok = configure_background_command(&mut Command::new(&mp4.ffmpeg_path))
                        .args(["-y", "-hide_banner", "-loglevel", "error", "-i"])
                        .arg(&mp4.video_tmp)
                        .arg("-i")
                        .arg(&mp4.audio_tmp)
                        .args([
                            "-c:v",
                            "copy",
                            "-c:a",
                            "aac",
                            "-b:a",
                            "128k",
                            "-movflags",
                            "+faststart",
                        ])
                        .arg(&path)
                        .stdin(Stdio::null())
                        .stdout(Stdio::null())
                        .stderr(Stdio::null())
                        .status()
                        .is_ok_and(|s| s.success());
                    let _ = std::fs::remove_file(&mp4.video_tmp);
                    let _ = std::fs::remove_file(&mp4.audio_tmp);
                    if !mux_ok {
                        return Err("FFmpeg 合成音视频 MP4 失败".to_owned());
                    }
                } else {
                    let _ = std::fs::remove_file(&mp4.audio_tmp);
                    let _ = std::fs::remove_file(&path);
                    std::fs::rename(&mp4.video_tmp, &path)
                        .map_err(|e| format!("保存录制视频文件失败：{e}"))?;
                }
                (mp4.video_frames, audio_samples)
            }
        };
        let bytes = std::fs::metadata(&path).map(|m| m.len()).unwrap_or(0);
        Ok(json!({
            "active": false,
            "path": path.to_string_lossy(),
            "title": title,
            "bytes": bytes,
            "durationMs": duration_ms,
            "videoFrames": video_frames,
            "audioSamples": audio_samples,
        }))
    }
}

fn normalize_to_48k_stereo(pcm: &[i16], src_rate: u32, src_channels: u16) -> Vec<i16> {
    let ch = src_channels as usize;
    let src_frames = pcm.len() / ch;
    if src_frames == 0 {
        return Vec::new();
    }
    if src_rate == AUDIO_SAMPLE_RATE && ch == 2 {
        return pcm[..src_frames * 2].to_vec();
    }
    let dst_frames =
        ((src_frames as u64) * (AUDIO_SAMPLE_RATE as u64) / (src_rate as u64)).max(1) as usize;
    let mut out = Vec::with_capacity(dst_frames * 2);
    for i in 0..dst_frames {
        let src_idx = ((i as u64) * (src_frames as u64) / (dst_frames as u64))
            .min((src_frames - 1) as u64) as usize;
        if ch == 1 {
            let s = pcm[src_idx];
            out.push(s);
            out.push(s);
        } else {
            out.push(pcm[src_idx * 2]);
            out.push(pcm[src_idx * 2 + 1]);
        }
    }
    out
}

fn letterbox_scale_rgba(src: &[u8], sw: usize, sh: usize, dw: usize, dh: usize) -> Vec<u8> {
    let mut dst = make_blank_rgba(dw, dh);
    if sw == 0 || sh == 0 {
        return dst;
    }
    let scale = (dw as f64 / sw as f64).min(dh as f64 / sh as f64);
    let rw = ((sw as f64 * scale).round() as usize).clamp(1, dw);
    let rh = ((sh as f64 * scale).round() as usize).clamp(1, dh);
    let ox = (dw - rw) / 2;
    let oy = (dh - rh) / 2;
    for y in 0..rh {
        let sy = (y * sh) / rh;
        for x in 0..rw {
            let sx = (x * sw) / rw;
            let si = (sy * sw + sx) * 4;
            let di = ((oy + y) * dw + (ox + x)) * 4;
            dst[di..di + 4].copy_from_slice(&src[si..si + 4]);
        }
    }
    dst
}

fn make_blank_rgba(dw: usize, dh: usize) -> Vec<u8> {
    let mut dst = vec![0u8; dw * dh * 4];
    for px in dst.as_chunks_mut::<4>().0 {
        px[0] = 13;
        px[1] = 20;
        px[2] = 28;
        px[3] = 255;
    }
    dst
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn records_valid_wav_and_ffmpeg_mp4() {
        let dir = std::env::temp_dir().join(format!("yh_rec_test_{}", std::process::id()));
        let _ = std::fs::create_dir_all(&dir);

        let wav_path = dir.join("call.wav");
        let mgr = CallRecorderManager::new();
        mgr.start(wav_path.to_str().unwrap(), "会议录音", false, true, 15)
            .unwrap();
        let pcm = vec![1000i16; 9600];
        mgr.push_audio_pcm(&pcm, 48000, 2).unwrap();
        let res = mgr.stop().unwrap();
        assert!(res["bytes"].as_u64().unwrap() > 44);
        let raw_wav = std::fs::read(&wav_path).unwrap();
        assert_eq!(&raw_wav[0..4], b"RIFF");
        assert_eq!(&raw_wav[8..12], b"WAVE");

        if resolve_ffmpeg_path(None).is_some() {
            let mp4_path = dir.join("call.mp4");
            mgr.start(mp4_path.to_str().unwrap(), "视频会议", true, true, 10)
                .unwrap();
            let rgba = vec![80u8; 64 * 64 * 4];
            mgr.push_video_rgba(&rgba, 64, 64).unwrap();
            mgr.push_video_rgba(&rgba, 64, 64).unwrap();
            mgr.push_audio_pcm(&pcm, 48000, 2).unwrap();
            let mp4_res = mgr.stop().unwrap();
            assert_eq!(mp4_res["videoFrames"].as_u64().unwrap(), 2);
            assert!(mp4_res["audioSamples"].as_u64().unwrap() >= 4800);
            assert!(mp4_res["bytes"].as_u64().unwrap() > 500);
            let raw_mp4 = std::fs::read(&mp4_path).unwrap();
            assert_eq!(&raw_mp4[4..8], b"ftyp");
            assert!(raw_mp4.windows(4).any(|w| w == b"moov"));
            assert!(raw_mp4.windows(4).any(|w| w == b"avc1"));
            assert!(raw_mp4.windows(4).any(|w| w == b"mp4a"));

            let short_mp4 = dir.join("short.mp4");
            mgr.start(short_mp4.to_str().unwrap(), "极短录制", true, false, 10)
                .unwrap();
            let short_res = mgr.stop().unwrap();
            assert_eq!(short_res["videoFrames"].as_u64().unwrap(), 1);
            let short_bytes = std::fs::read(&short_mp4).unwrap();
            assert!(short_bytes.windows(4).any(|w| w == b"avc1"));
        }

        let _ = std::fs::remove_dir_all(&dir);
    }
}
