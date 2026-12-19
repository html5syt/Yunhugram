//! 应用内通话本地录音与音视频录制器（纯 Rust WAV + OpenH264 H.264 + MP3 标准 MP4）：
//! - 音频模式：直接输出 48kHz 双声道 16 位 PCM WAV 文件；
//! - 音视频模式：使用内置 OpenH264 编码横屏／竖屏 H.264 画面，使用内置 MP3 编码伴音，
//!   按标准 ISO MP4 格式（avc1 + mp4a/esds）写入文件，兼容各平台原生播放器。
use crate::call_recorder_mp4::{
    AUDIO_BITRATE_KBPS, AUDIO_CHANNELS, AUDIO_SAMPLE_RATE, MP3_SAMPLES_PER_FRAME, Mp4TrackTables,
    write_mp4_header, write_mp4_moov,
};
use base64::Engine as _;
use hound::{SampleFormat, WavSpec, WavWriter};
use openh264::{
    encoder::{Encoder as H264Encoder, EncoderConfig},
    formats::{RgbaSliceU8, YUVBuffer},
};
use serde_json::{Value, json};
use shine_rs::{Mp3Encoder, Mp3EncoderConfig, StereoMode};
use std::{
    fs::File,
    io::{BufWriter, Seek, Write},
    path::PathBuf,
    sync::{Arc, Mutex},
    time::Instant,
};

struct ActiveWav {
    writer: WavWriter<BufWriter<File>>,
    samples_written: u64,
}

/// `Mp3Encoder` 内部仅持有自有堆缓冲区指针，且始终受会话互斥锁独占保护，可安全跨线程移交所有权。
struct SendMp3Encoder(Mp3Encoder);

// SAFETY: `SendMp3Encoder` 仅在 `Mutex<Option<RecorderSession>>` 独占锁定下访问，不存在跨线程共享引用。
unsafe impl Send for SendMp3Encoder {}

struct ActiveMp4 {
    file: BufWriter<File>,
    encoder: H264Encoder,
    mp3_encoder: SendMp3Encoder,
    mp3_pending: Vec<u8>,
    width: u32,
    height: u32,
    fps: u32,
    started_at: Instant,
    mdat_size_pos: u64,
    sps: Vec<u8>,
    pps: Vec<u8>,
    video_offsets: Vec<u32>,
    video_sizes: Vec<u32>,
    video_timestamps_ms: Vec<u64>,
    video_keyframes: Vec<u32>,
    audio_offsets: Vec<u32>,
    audio_sizes: Vec<u32>,
    audio_total_samples: u64,
}

enum RecorderKind {
    Wav(ActiveWav),
    Mp4(Box<ActiveMp4>),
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

    /// 开始录制：根据 `record_video` 创建 WAV 音频文件或 H.264 + MP3 标准 MP4 视频文件。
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
        let safe_fps = fps.clamp(5, 30);
        let started_at = Instant::now();
        let kind = if record_video {
            let (w, h) = if landscape {
                (1280u32, 720u32)
            } else {
                (720u32, 1280u32)
            };
            let f = File::create(&target).map_err(|e| format!("无法创建视频文件：{e}"))?;
            let mut bw = BufWriter::new(f);
            let mdat_size_pos = write_mp4_header(&mut bw)?;

            let cfg = EncoderConfig::new()
                .max_frame_rate(openh264::encoder::FrameRate::from_hz(safe_fps as f32))
                .bitrate(openh264::encoder::BitRate::from_bps(1_800_000));
            let encoder = H264Encoder::with_api_config(openh264::OpenH264API::from_source(), cfg)
                .map_err(|e| format!("初始化内置视频编码器失败：{e:?}"))?;

            let mp3_cfg = Mp3EncoderConfig::new()
                .sample_rate(AUDIO_SAMPLE_RATE)
                .bitrate(AUDIO_BITRATE_KBPS)
                .channels(AUDIO_CHANNELS as u8)
                .stereo_mode(StereoMode::JointStereo);
            let mp3_encoder =
                Mp3Encoder::new(mp3_cfg).map_err(|e| format!("初始化内置音频编码器失败：{e:?}"))?;

            RecorderKind::Mp4(Box::new(ActiveMp4 {
                file: bw,
                encoder,
                mp3_encoder: SendMp3Encoder(mp3_encoder),
                mp3_pending: Vec::new(),
                width: w,
                height: h,
                fps: safe_fps,
                started_at,
                mdat_size_pos,
                sps: Vec::new(),
                pps: Vec::new(),
                video_offsets: Vec::new(),
                video_sizes: Vec::new(),
                video_timestamps_ms: Vec::new(),
                video_keyframes: Vec::new(),
                audio_offsets: Vec::new(),
                audio_sizes: Vec::new(),
                audio_total_samples: 0,
            }))
        } else {
            let spec = WavSpec {
                channels: AUDIO_CHANNELS,
                sample_rate: AUDIO_SAMPLE_RATE,
                bits_per_sample: 16,
                sample_format: SampleFormat::Int,
            };
            let writer =
                WavWriter::create(&target, spec).map_err(|e| format!("无法创建音频文件：{e}"))?;
            RecorderKind::Wav(ActiveWav {
                writer,
                samples_written: 0,
            })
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
            RecorderKind::Wav(wav) => {
                for &s in &stereo_48k {
                    wav.writer
                        .write_sample(s)
                        .map_err(|e| format!("写入音频失败：{e}"))?;
                }
                wav.samples_written += (stereo_48k.len() / 2) as u64;
            }
            RecorderKind::Mp4(mp4) => {
                let chunks = mp4
                    .mp3_encoder
                    .0
                    .encode_interleaved(&stereo_48k)
                    .map_err(|e| format!("编码伴音失败：{e:?}"))?;
                for chunk in chunks {
                    mp4.mp3_pending.extend_from_slice(&chunk);
                }
                drain_mp3_frames(mp4)?;
            }
        }
        Ok(json!({"ok": true}))
    }

    /// 写入一帧 RGBA 画面（按选定的横屏／竖屏尺寸居中缩放并用内置 H.264 编码进 MP4）。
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
        let ts_ms = mp4.started_at.elapsed().as_millis() as u64;
        encode_and_write_video_frame(mp4, &scaled, ts_ms)?;
        Ok(json!({"ok": true, "videoFrames": mp4.video_offsets.len()}))
    }

    /// 结束当前录制并补写完整 WAV / MP4 索引头。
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
            RecorderKind::Wav(wav) => {
                let samples = wav.samples_written;
                wav.writer
                    .finalize()
                    .map_err(|e| format!("完成音频文件写入失败：{e}"))?;
                (0u64, samples)
            }
            RecorderKind::Mp4(mut mp4) => {
                finalize_mp4(&mut mp4)?;
                let vf = mp4.video_offsets.len() as u64;
                let aus = mp4.audio_total_samples;
                (vf, aus)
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

fn finalize_mp4(mp4: &mut ActiveMp4) -> Result<(), String> {
    if mp4.video_offsets.is_empty() {
        let blank = make_blank_rgba(mp4.width as usize, mp4.height as usize);
        let ts_ms = mp4.started_at.elapsed().as_millis() as u64;
        encode_and_write_video_frame(mp4, &blank, ts_ms)?;
    }
    if let Ok(tail) = mp4.mp3_encoder.0.finish()
        && !tail.is_empty()
    {
        mp4.mp3_pending.extend_from_slice(&tail);
        let _ = drain_mp3_frames(mp4);
    }
    let elapsed_ms = mp4.started_at.elapsed().as_millis() as u64;
    let tables = Mp4TrackTables {
        width: mp4.width,
        height: mp4.height,
        fps: mp4.fps,
        elapsed_ms,
        sps: &mp4.sps,
        pps: &mp4.pps,
        video_offsets: &mp4.video_offsets,
        video_sizes: &mp4.video_sizes,
        video_timestamps_ms: &mp4.video_timestamps_ms,
        video_keyframes: &mp4.video_keyframes,
        audio_offsets: &mp4.audio_offsets,
        audio_sizes: &mp4.audio_sizes,
        audio_total_samples: mp4.audio_total_samples,
    };
    write_mp4_moov(&mut mp4.file, mp4.mdat_size_pos, &tables)
}

fn encode_and_write_video_frame(
    mp4: &mut ActiveMp4,
    scaled_rgba: &[u8],
    ts_ms: u64,
) -> Result<(), String> {
    let yuv = YUVBuffer::from_rgb_source(RgbaSliceU8::new(
        scaled_rgba,
        (mp4.width as usize, mp4.height as usize),
    ));
    let bs = mp4
        .encoder
        .encode(&yuv)
        .map_err(|e| format!("编码视频帧失败：{e:?}"))?;
    let annexb = bs.to_vec();
    let nalus = split_annexb(&annexb);
    let mut avcc_sample = Vec::with_capacity(annexb.len() + 16);
    let mut is_key = false;
    for nalu in nalus {
        if nalu.is_empty() {
            continue;
        }
        match nalu[0] & 0x1F {
            7 if mp4.sps.is_empty() => mp4.sps = nalu.to_vec(),
            8 if mp4.pps.is_empty() => mp4.pps = nalu.to_vec(),
            5 => {
                is_key = true;
                avcc_sample.extend_from_slice(&(nalu.len() as u32).to_be_bytes());
                avcc_sample.extend_from_slice(nalu);
            }
            1 => {
                avcc_sample.extend_from_slice(&(nalu.len() as u32).to_be_bytes());
                avcc_sample.extend_from_slice(nalu);
            }
            _ => {}
        }
    }
    if !avcc_sample.is_empty() {
        let offset = mp4
            .file
            .stream_position()
            .map_err(|e| format!("读取写入位置失败：{e}"))?;
        if offset <= u32::MAX as u64 {
            mp4.file
                .write_all(&avcc_sample)
                .map_err(|e| format!("写入视频帧失败：{e}"))?;
            mp4.video_offsets.push(offset as u32);
            mp4.video_sizes.push(avcc_sample.len() as u32);
            let monotonic_ts = mp4
                .video_timestamps_ms
                .last()
                .map_or(ts_ms, |&prev| ts_ms.max(prev + 1));
            mp4.video_timestamps_ms.push(monotonic_ts);
            if is_key {
                mp4.video_keyframes.push(mp4.video_offsets.len() as u32);
            }
        }
    }
    Ok(())
}

fn drain_mp3_frames(mp4: &mut ActiveMp4) -> Result<(), String> {
    let mut cursor = 0usize;
    while cursor + 4 <= mp4.mp3_pending.len() {
        if mp4.mp3_pending[cursor] != 0xFF || (mp4.mp3_pending[cursor + 1] & 0xFE) != 0xFA {
            cursor += 1;
            continue;
        }
        let Some(frame_len) = mp3_frame_length(&mp4.mp3_pending[cursor..cursor + 4]) else {
            cursor += 1;
            continue;
        };
        if cursor + frame_len > mp4.mp3_pending.len() {
            break;
        }
        let offset = mp4
            .file
            .stream_position()
            .map_err(|e| format!("读取伴音写入位置失败：{e}"))?;
        if offset <= u32::MAX as u64 {
            mp4.file
                .write_all(&mp4.mp3_pending[cursor..cursor + frame_len])
                .map_err(|e| format!("写入伴音帧失败：{e}"))?;
            mp4.audio_offsets.push(offset as u32);
            mp4.audio_sizes.push(frame_len as u32);
            mp4.audio_total_samples += MP3_SAMPLES_PER_FRAME as u64;
        }
        cursor += frame_len;
    }
    if cursor > 0 {
        mp4.mp3_pending.drain(..cursor);
    }
    Ok(())
}

fn mp3_frame_length(hdr: &[u8]) -> Option<usize> {
    const BITRATES: [u32; 16] = [
        0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0,
    ];
    const SAMPLE_RATES: [u32; 4] = [44_100, 48_000, 32_000, 0];
    let bitrate_kbps = BITRATES[((hdr[2] >> 4) & 0x0F) as usize];
    let sample_rate = SAMPLE_RATES[((hdr[2] >> 2) & 0x03) as usize];
    let padding = ((hdr[2] >> 1) & 0x01) as usize;
    if bitrate_kbps == 0 || sample_rate == 0 {
        return None;
    }
    Some((144 * (bitrate_kbps as usize) * 1000) / (sample_rate as usize) + padding)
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

fn split_annexb(data: &[u8]) -> Vec<&[u8]> {
    let mut starts = Vec::new();
    let mut i = 0;
    while i + 3 < data.len() {
        if i + 4 < data.len()
            && data[i] == 0
            && data[i + 1] == 0
            && data[i + 2] == 0
            && data[i + 3] == 1
        {
            starts.push((i, i + 4));
            i += 4;
        } else if data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 1 {
            starts.push((i, i + 3));
            i += 3;
        } else {
            i += 1;
        }
    }
    let mut out = Vec::new();
    for idx in 0..starts.len() {
        let body_start = starts[idx].1;
        let body_end = if idx + 1 < starts.len() {
            starts[idx + 1].0
        } else {
            data.len()
        };
        if body_end > body_start {
            out.push(&data[body_start..body_end]);
        }
    }
    out
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn records_valid_wav_and_mp4_in_app() {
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

        let mp4_path = dir.join("call.mp4");
        mgr.start(mp4_path.to_str().unwrap(), "视频会议", true, true, 10)
            .unwrap();
        let rgba = vec![80u8; 64 * 64 * 4];
        mgr.push_video_rgba(&rgba, 64, 64).unwrap();
        mgr.push_video_rgba(&rgba, 64, 64).unwrap();
        mgr.push_audio_pcm(&pcm, 48000, 2).unwrap();
        let mp4_res = mgr.stop().unwrap();
        assert_eq!(mp4_res["videoFrames"].as_u64().unwrap(), 2);
        assert!(mp4_res["audioSamples"].as_u64().unwrap() >= MP3_SAMPLES_PER_FRAME as u64);
        assert!(mp4_res["bytes"].as_u64().unwrap() > 500);
        let raw_mp4 = std::fs::read(&mp4_path).unwrap();
        assert_eq!(&raw_mp4[4..8], b"ftyp");
        assert!(raw_mp4.windows(4).any(|w| w == b"moov"));
        assert!(raw_mp4.windows(4).any(|w| w == b"avc1"));
        assert!(raw_mp4.windows(4).any(|w| w == b"mp4a"));
        assert!(raw_mp4.windows(4).any(|w| w == b"esds"));

        let short_mp4 = dir.join("short.mp4");
        mgr.start(short_mp4.to_str().unwrap(), "极短录制", true, false, 10)
            .unwrap();
        let short_res = mgr.stop().unwrap();
        assert_eq!(short_res["videoFrames"].as_u64().unwrap(), 1);
        let short_bytes = std::fs::read(&short_mp4).unwrap();
        assert!(short_bytes.windows(4).any(|w| w == b"avc1"));

        let _ = std::fs::remove_dir_all(&dir);
    }
}
