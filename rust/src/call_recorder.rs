//! 应用内通话本地录音与音视频录制器（纯 Rust WAV + OpenH264 H.264/MP4，无外部 ffmpeg 依赖）：
//! - 音频模式：直接输出 48kHz 双声道 16-bit PCM WAV 文件；
//! - 视频+音频模式：使用内置 Cisco OpenH264 编码横屏/竖屏 H.264 视频帧，并与 16-bit PCM 音频封装为标准 MP4 文件。
use base64::Engine as _;
use hound::{SampleFormat, WavSpec, WavWriter};
use openh264::{
    encoder::{Encoder as H264Encoder, EncoderConfig},
    formats::{RgbaSliceU8, YUVBuffer},
};
use serde_json::{Value, json};
use std::{
    fs::File,
    io::{BufWriter, Seek, SeekFrom, Write},
    path::PathBuf,
    sync::{Arc, Mutex},
    time::Instant,
};

struct ActiveWav {
    writer: WavWriter<BufWriter<File>>,
    samples_written: u64,
}

struct ActiveMp4 {
    file: BufWriter<File>,
    encoder: H264Encoder,
    width: u32,
    height: u32,
    fps: u32,
    mdat_size_pos: u64,
    mdat_body_start: u64,
    sps: Vec<u8>,
    pps: Vec<u8>,
    video_offsets: Vec<u32>,
    video_sizes: Vec<u32>,
    video_keyframes: Vec<u32>,
    audio_offsets: Vec<u32>,
    audio_chunk_samples: Vec<u32>,
    audio_total_samples: u64,
    audio_sample_rate: u32,
    audio_channels: u16,
}

enum RecorderKind {
    Wav(ActiveWav),
    Mp4(ActiveMp4),
}

struct RecorderSession {
    path: PathBuf,
    title: String,
    started_at: Instant,
    kind: RecorderKind,
}

/// 线程安全的通话本地录制管理器，由 Engine 持有并响应 Dart 录制控制命令。
#[derive(Clone, Default)]
pub struct CallRecorderManager {
    session: Arc<Mutex<Option<RecorderSession>>>,
}

impl CallRecorderManager {
    pub fn new() -> Self {
        Self::default()
    }

    pub fn is_active(&self) -> bool {
        self.session.lock().map(|g| g.is_some()).unwrap_or(false)
    }

    /// 开始录制：根据 `record_video` 决定创建 WAV 音频文件或 OpenH264 MP4 视频文件。
    pub fn start(
        &self,
        path: &str,
        title: &str,
        record_video: bool,
        landscape: bool,
        fps: u32,
    ) -> Result<Value, String> {
        let mut guard = self.session.lock().map_err(|_| "录制状态锁异常".to_owned())?;
        if guard.is_some() {
            return Err("当前已有正在进行的录音任务".to_owned());
        }
        let target = PathBuf::from(path);
        if let Some(parent) = target.parent() {
            if !parent.as_os_str().is_empty() {
                std::fs::create_dir_all(parent)
                    .map_err(|e| format!("无法创建保存目录：{e}"))?;
            }
        }
        let safe_fps = fps.clamp(5, 30);
        let kind = if record_video {
            let (w, h) = if landscape { (1280u32, 720u32) } else { (720u32, 1280u32) };
            let f = File::create(&target).map_err(|e| format!("无法创建视频文件：{e}"))?;
            let mut bw = BufWriter::new(f);
            // 写入标准 ISO-BMFF ftyp box + mdat 占位头
            let ftyp = make_box(b"ftyp", |buf| {
                buf.extend_from_slice(b"isom");
                buf.extend_from_slice(&0x0000_0200u32.to_be_bytes());
                buf.extend_from_slice(b"isomiso2avc1mp41");
            });
            bw.write_all(&ftyp).map_err(|e| format!("写入文件头失败：{e}"))?;
            let mdat_size_pos = ftyp.len() as u64;
            bw.write_all(&0u32.to_be_bytes())
                .and_then(|_| bw.write_all(b"mdat"))
                .map_err(|e| format!("写入数据段头失败：{e}"))?;
            let mdat_body_start = mdat_size_pos + 8;

            let cfg = EncoderConfig::new()
                .max_frame_rate(openh264::encoder::FrameRate::from_hz(safe_fps as f32))
                .bitrate(openh264::encoder::BitRate::from_bps(1_800_000));
            let encoder = H264Encoder::with_api_config(openh264::OpenH264API::from_source(), cfg)
                .map_err(|e| format!("初始化内置 H.264 编码器失败：{e:?}"))?;

            RecorderKind::Mp4(ActiveMp4 {
                file: bw,
                encoder,
                width: w,
                height: h,
                fps: safe_fps,
                mdat_size_pos,
                mdat_body_start,
                sps: Vec::new(),
                pps: Vec::new(),
                video_offsets: Vec::new(),
                video_sizes: Vec::new(),
                video_keyframes: Vec::new(),
                audio_offsets: Vec::new(),
                audio_chunk_samples: Vec::new(),
                audio_total_samples: 0,
                audio_sample_rate: 48_000,
                audio_channels: 2,
            })
        } else {
            let spec = WavSpec {
                channels: 2,
                sample_rate: 48_000,
                bits_per_sample: 16,
                sample_format: SampleFormat::Int,
            };
            let writer = WavWriter::create(&target, spec)
                .map_err(|e| format!("无法创建音频文件：{e}"))?;
            RecorderKind::Wav(ActiveWav {
                writer,
                samples_written: 0,
            })
        };

        *guard = Some(RecorderSession {
            path: target.clone(),
            title: title.to_owned(),
            started_at: Instant::now(),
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

    /// 写入 16-bit 交错 PCM 音频片段（自动重采样/扩声道至 48kHz 双声道）。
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
            .chunks_exact(2)
            .map(|c| i16::from_le_bytes([c[0], c[1]]))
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
        let mut guard = self.session.lock().map_err(|_| "录制状态锁异常".to_owned())?;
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
                let offset = mp4
                    .file
                    .stream_position()
                    .map_err(|e| format!("读取写入位置失败：{e}"))?;
                if offset <= u32::MAX as u64 {
                    let mut bytes = Vec::with_capacity(stereo_48k.len() * 2);
                    for &s in &stereo_48k {
                        bytes.extend_from_slice(&s.to_le_bytes());
                    }
                    mp4.file
                        .write_all(&bytes)
                        .map_err(|e| format!("写入视频音轨失败：{e}"))?;
                    let frames = (stereo_48k.len() / 2) as u32;
                    if frames > 0 {
                        mp4.audio_offsets.push(offset as u32);
                        mp4.audio_chunk_samples.push(frames);
                        mp4.audio_total_samples += frames as u64;
                    }
                }
            }
        }
        Ok(json!({"ok": true}))
    }

    /// 写入一帧 RGBA 画面（按选定的横屏/竖屏目标尺寸居中缩放并用内置 OpenH264 编码进 MP4）。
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
        let mut guard = self.session.lock().map_err(|_| "录制状态锁异常".to_owned())?;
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
        let yuv = YUVBuffer::from_rgb_source(RgbaSliceU8::new(
            &scaled,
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
            let ntype = nalu[0] & 0x1F;
            match ntype {
                7 => {
                    if mp4.sps.is_empty() {
                        mp4.sps = nalu.to_vec();
                    }
                }
                8 => {
                    if mp4.pps.is_empty() {
                        mp4.pps = nalu.to_vec();
                    }
                }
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
                if is_key {
                    mp4.video_keyframes.push(mp4.video_offsets.len() as u32);
                }
            }
        }
        Ok(json!({"ok": true, "videoFrames": mp4.video_offsets.len()}))
    }

    /// 结束当前录制并补写完整 WAV / MP4 索引头。
    pub fn stop(&self) -> Result<Value, String> {
        let mut guard = self.session.lock().map_err(|_| "录制状态锁异常".to_owned())?;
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
                let vf = mp4.video_offsets.len() as u64;
                let aus = mp4.audio_total_samples;
                finalize_mp4(&mut mp4, &title)?;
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

fn normalize_to_48k_stereo(pcm: &[i16], src_rate: u32, src_channels: u16) -> Vec<i16> {
    let ch = src_channels as usize;
    let src_frames = pcm.len() / ch;
    if src_frames == 0 {
        return Vec::new();
    }
    if src_rate == 48_000 && ch == 2 {
        return pcm[..src_frames * 2].to_vec();
    }
    let dst_frames = ((src_frames as u64) * 48_000 / (src_rate as u64)).max(1) as usize;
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

fn letterbox_scale_rgba(
    src: &[u8],
    sw: usize,
    sh: usize,
    dw: usize,
    dh: usize,
) -> Vec<u8> {
    let mut dst = vec![0u8; dw * dh * 4];
    for px in dst.chunks_exact_mut(4) {
        px[0] = 13;
        px[1] = 20;
        px[2] = 28;
        px[3] = 255;
    }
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

fn split_annexb(data: &[u8]) -> Vec<&[u8]> {
    let mut starts = Vec::new();
    let mut i = 0;
    while i + 3 < data.len() {
        if data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 1 {
            starts.push((i, i + 3));
            i += 3;
        } else if i + 4 < data.len()
            && data[i] == 0
            && data[i + 1] == 0
            && data[i + 2] == 0
            && data[i + 3] == 1
        {
            starts.push((i, i + 4));
            i += 4;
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

fn make_box<F: FnOnce(&mut Vec<u8>)>(kind: &[u8; 4], fill: F) -> Vec<u8> {
    let mut buf = Vec::with_capacity(64);
    buf.extend_from_slice(&0u32.to_be_bytes());
    buf.extend_from_slice(kind);
    fill(&mut buf);
    let len = buf.len() as u32;
    buf[0..4].copy_from_slice(&len.to_be_bytes());
    buf
}

fn make_full_box<F: FnOnce(&mut Vec<u8>)>(
    kind: &[u8; 4],
    version: u8,
    flags: u32,
    fill: F,
) -> Vec<u8> {
    make_box(kind, |buf| {
        buf.push(version);
        buf.push(((flags >> 16) & 0xFF) as u8);
        buf.push(((flags >> 8) & 0xFF) as u8);
        buf.push((flags & 0xFF) as u8);
        fill(buf);
    })
}

fn finalize_mp4(mp4: &mut ActiveMp4, _title: &str) -> Result<(), String> {
    mp4.file.flush().map_err(|e| format!("刷新视频数据失败：{e}"))?;
    let mdat_end = mp4
        .file
        .stream_position()
        .map_err(|e| format!("读取文件尾位置失败：{e}"))?;
    let mdat_total = (mdat_end - mp4.mdat_size_pos).min(u32::MAX as u64) as u32;
    mp4.file
        .seek(SeekFrom::Start(mp4.mdat_size_pos))
        .and_then(|_| mp4.file.write_all(&mdat_total.to_be_bytes()))
        .and_then(|_| mp4.file.seek(SeekFrom::Start(mdat_end)))
        .map_err(|e| format!("回写数据段长度失败：{e}"))?;

    let video_timescale = 90_000u32;
    let frame_delta = (video_timescale / mp4.fps.max(1)).max(1);
    let video_dur_ms = (mp4.video_offsets.len() as u64) * 1000 / (mp4.fps.max(1) as u64);
    let audio_dur_ms = mp4.audio_total_samples * 1000 / (mp4.audio_sample_rate.max(1) as u64);
    let movie_dur_ms = video_dur_ms.max(audio_dur_ms).max(1000) as u32;

    let moov = make_box(b"moov", |buf| {
        buf.extend_from_slice(&make_full_box(b"mvhd", 0, 0, |b| {
            b.extend_from_slice(&0u32.to_be_bytes()); // creation
            b.extend_from_slice(&0u32.to_be_bytes()); // modification
            b.extend_from_slice(&1000u32.to_be_bytes()); // timescale = 1000
            b.extend_from_slice(&movie_dur_ms.to_be_bytes());
            b.extend_from_slice(&0x0001_0000u32.to_be_bytes()); // rate 1.0
            b.extend_from_slice(&0x0100u16.to_be_bytes()); // volume 1.0
            b.extend_from_slice(&[0u8; 10]);
            for &m in &[0x0001_0000u32, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000] {
                b.extend_from_slice(&m.to_be_bytes());
            }
            b.extend_from_slice(&[0u8; 24]);
            b.extend_from_slice(&3u32.to_be_bytes()); // next track id
        }));
        if !mp4.video_offsets.is_empty() && !mp4.sps.is_empty() && !mp4.pps.is_empty() {
            buf.extend_from_slice(&build_video_trak(mp4, video_timescale, frame_delta, movie_dur_ms));
        }
        if !mp4.audio_offsets.is_empty() {
            buf.extend_from_slice(&build_audio_trak(mp4, movie_dur_ms));
        }
    });

    mp4.file
        .write_all(&moov)
        .and_then(|_| mp4.file.flush())
        .map_err(|e| format!("写入视频索引头失败：{e}"))?;
    Ok(())
}

fn build_video_trak(mp4: &ActiveMp4, timescale: u32, delta: u32, movie_dur_ms: u32) -> Vec<u8> {
    let media_dur = (mp4.video_offsets.len() as u32).saturating_mul(delta);
    make_box(b"trak", |buf| {
        buf.extend_from_slice(&make_full_box(b"tkhd", 0, 3, |b| {
            b.extend_from_slice(&0u32.to_be_bytes());
            b.extend_from_slice(&0u32.to_be_bytes());
            b.extend_from_slice(&1u32.to_be_bytes()); // track_id = 1
            b.extend_from_slice(&0u32.to_be_bytes());
            b.extend_from_slice(&movie_dur_ms.to_be_bytes());
            b.extend_from_slice(&[0u8; 8]);
            b.extend_from_slice(&0u16.to_be_bytes());
            b.extend_from_slice(&0u16.to_be_bytes());
            b.extend_from_slice(&0u16.to_be_bytes());
            b.extend_from_slice(&0u16.to_be_bytes());
            for &m in &[0x0001_0000u32, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000] {
                b.extend_from_slice(&m.to_be_bytes());
            }
            b.extend_from_slice(&(mp4.width << 16).to_be_bytes());
            b.extend_from_slice(&(mp4.height << 16).to_be_bytes());
        }));
        buf.extend_from_slice(&make_box(b"mdia", |b| {
            b.extend_from_slice(&make_full_box(b"mdhd", 0, 0, |m| {
                m.extend_from_slice(&0u32.to_be_bytes());
                m.extend_from_slice(&0u32.to_be_bytes());
                m.extend_from_slice(&timescale.to_be_bytes());
                m.extend_from_slice(&media_dur.to_be_bytes());
                m.extend_from_slice(&0x55C4u16.to_be_bytes());
                m.extend_from_slice(&0u16.to_be_bytes());
            }));
            b.extend_from_slice(&make_full_box(b"hdlr", 0, 0, |h| {
                h.extend_from_slice(&0u32.to_be_bytes());
                h.extend_from_slice(b"vide");
                h.extend_from_slice(&[0u8; 12]);
                h.extend_from_slice(b"VideoHandler\0");
            }));
            b.extend_from_slice(&make_box(b"minf", |minf| {
                minf.extend_from_slice(&make_full_box(b"vmhd", 0, 1, |v| {
                    v.extend_from_slice(&[0u8; 8]);
                }));
                minf.extend_from_slice(&make_dinf());
                minf.extend_from_slice(&make_box(b"stbl", |stbl| {
                    let avcc = make_box(b"avcC", |c| {
                        c.push(1);
                        c.push(*mp4.sps.get(1).unwrap_or(&0x42));
                        c.push(*mp4.sps.get(2).unwrap_or(&0x00));
                        c.push(*mp4.sps.get(3).unwrap_or(&0x1F));
                        c.push(0xFF);
                        c.push(0xE1);
                        c.extend_from_slice(&(mp4.sps.len() as u16).to_be_bytes());
                        c.extend_from_slice(&mp4.sps);
                        c.push(1);
                        c.extend_from_slice(&(mp4.pps.len() as u16).to_be_bytes());
                        c.extend_from_slice(&mp4.pps);
                    });
                    let avc1 = make_box(b"avc1", |a| {
                        a.extend_from_slice(&[0u8; 6]);
                        a.extend_from_slice(&1u16.to_be_bytes());
                        a.extend_from_slice(&[0u8; 16]);
                        a.extend_from_slice(&(mp4.width as u16).to_be_bytes());
                        a.extend_from_slice(&(mp4.height as u16).to_be_bytes());
                        a.extend_from_slice(&0x0048_0000u32.to_be_bytes());
                        a.extend_from_slice(&0x0048_0000u32.to_be_bytes());
                        a.extend_from_slice(&0u32.to_be_bytes());
                        a.extend_from_slice(&1u16.to_be_bytes());
                        a.extend_from_slice(&[0u8; 32]);
                        a.extend_from_slice(&0x0018u16.to_be_bytes());
                        a.extend_from_slice(&0xFFFFu16.to_be_bytes());
                        a.extend_from_slice(&avcc);
                    });
                    stbl.extend_from_slice(&make_full_box(b"stsd", 0, 0, |s| {
                        s.extend_from_slice(&1u32.to_be_bytes());
                        s.extend_from_slice(&avc1);
                    }));
                    stbl.extend_from_slice(&make_full_box(b"stts", 0, 0, |s| {
                        s.extend_from_slice(&1u32.to_be_bytes());
                        s.extend_from_slice(&(mp4.video_offsets.len() as u32).to_be_bytes());
                        s.extend_from_slice(&delta.to_be_bytes());
                    }));
                    if !mp4.video_keyframes.is_empty() {
                        stbl.extend_from_slice(&make_full_box(b"stss", 0, 0, |s| {
                            s.extend_from_slice(&(mp4.video_keyframes.len() as u32).to_be_bytes());
                            for &k in &mp4.video_keyframes {
                                s.extend_from_slice(&k.to_be_bytes());
                            }
                        }));
                    }
                    stbl.extend_from_slice(&make_full_box(b"stsc", 0, 0, |s| {
                        s.extend_from_slice(&1u32.to_be_bytes());
                        s.extend_from_slice(&1u32.to_be_bytes());
                        s.extend_from_slice(&1u32.to_be_bytes());
                        s.extend_from_slice(&1u32.to_be_bytes());
                    }));
                    stbl.extend_from_slice(&make_full_box(b"stsz", 0, 0, |s| {
                        s.extend_from_slice(&0u32.to_be_bytes());
                        s.extend_from_slice(&(mp4.video_sizes.len() as u32).to_be_bytes());
                        for &sz in &mp4.video_sizes {
                            s.extend_from_slice(&sz.to_be_bytes());
                        }
                    }));
                    stbl.extend_from_slice(&make_full_box(b"stco", 0, 0, |s| {
                        s.extend_from_slice(&(mp4.video_offsets.len() as u32).to_be_bytes());
                        for &off in &mp4.video_offsets {
                            s.extend_from_slice(&off.to_be_bytes());
                        }
                    }));
                }));
            }));
        }));
    })
}

fn build_audio_trak(mp4: &ActiveMp4, movie_dur_ms: u32) -> Vec<u8> {
    let media_dur = mp4.audio_total_samples.min(u32::MAX as u64) as u32;
    let frame_bytes = (mp4.audio_channels as u32) * 2;
    make_box(b"trak", |buf| {
        buf.extend_from_slice(&make_full_box(b"tkhd", 0, 3, |b| {
            b.extend_from_slice(&0u32.to_be_bytes());
            b.extend_from_slice(&0u32.to_be_bytes());
            b.extend_from_slice(&2u32.to_be_bytes()); // track_id = 2
            b.extend_from_slice(&0u32.to_be_bytes());
            b.extend_from_slice(&movie_dur_ms.to_be_bytes());
            b.extend_from_slice(&[0u8; 8]);
            b.extend_from_slice(&0u16.to_be_bytes());
            b.extend_from_slice(&0u16.to_be_bytes());
            b.extend_from_slice(&0x0100u16.to_be_bytes()); // volume 1.0
            b.extend_from_slice(&0u16.to_be_bytes());
            for &m in &[0x0001_0000u32, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000] {
                b.extend_from_slice(&m.to_be_bytes());
            }
            b.extend_from_slice(&0u32.to_be_bytes());
            b.extend_from_slice(&0u32.to_be_bytes());
        }));
        buf.extend_from_slice(&make_box(b"mdia", |b| {
            b.extend_from_slice(&make_full_box(b"mdhd", 0, 0, |m| {
                m.extend_from_slice(&0u32.to_be_bytes());
                m.extend_from_slice(&0u32.to_be_bytes());
                m.extend_from_slice(&mp4.audio_sample_rate.to_be_bytes());
                m.extend_from_slice(&media_dur.to_be_bytes());
                m.extend_from_slice(&0x55C4u16.to_be_bytes());
                m.extend_from_slice(&0u16.to_be_bytes());
            }));
            b.extend_from_slice(&make_full_box(b"hdlr", 0, 0, |h| {
                h.extend_from_slice(&0u32.to_be_bytes());
                h.extend_from_slice(b"soun");
                h.extend_from_slice(&[0u8; 12]);
                h.extend_from_slice(b"SoundHandler\0");
            }));
            b.extend_from_slice(&make_box(b"minf", |minf| {
                minf.extend_from_slice(&make_full_box(b"smhd", 0, 0, |v| {
                    v.extend_from_slice(&[0u8; 4]);
                }));
                minf.extend_from_slice(&make_dinf());
                minf.extend_from_slice(&make_box(b"stbl", |stbl| {
                    // sowt = 16-bit little-endian signed PCM
                    let sowt = make_box(b"sowt", |a| {
                        a.extend_from_slice(&[0u8; 6]);
                        a.extend_from_slice(&1u16.to_be_bytes());
                        a.extend_from_slice(&[0u8; 8]);
                        a.extend_from_slice(&mp4.audio_channels.to_be_bytes());
                        a.extend_from_slice(&16u16.to_be_bytes());
                        a.extend_from_slice(&0u16.to_be_bytes());
                        a.extend_from_slice(&0u16.to_be_bytes());
                        a.extend_from_slice(&(mp4.audio_sample_rate << 16).to_be_bytes());
                    });
                    stbl.extend_from_slice(&make_full_box(b"stsd", 0, 0, |s| {
                        s.extend_from_slice(&1u32.to_be_bytes());
                        s.extend_from_slice(&sowt);
                    }));
                    stbl.extend_from_slice(&make_full_box(b"stts", 0, 0, |s| {
                        s.extend_from_slice(&1u32.to_be_bytes());
                        s.extend_from_slice(&media_dur.to_be_bytes());
                        s.extend_from_slice(&1u32.to_be_bytes());
                    }));
                    stbl.extend_from_slice(&make_full_box(b"stsc", 0, 0, |s| {
                        s.extend_from_slice(&(mp4.audio_chunk_samples.len() as u32).to_be_bytes());
                        for (idx, &count) in mp4.audio_chunk_samples.iter().enumerate() {
                            s.extend_from_slice(&((idx + 1) as u32).to_be_bytes());
                            s.extend_from_slice(&count.to_be_bytes());
                            s.extend_from_slice(&1u32.to_be_bytes());
                        }
                    }));
                    stbl.extend_from_slice(&make_full_box(b"stsz", 0, 0, |s| {
                        s.extend_from_slice(&frame_bytes.to_be_bytes());
                        s.extend_from_slice(&media_dur.to_be_bytes());
                    }));
                    stbl.extend_from_slice(&make_full_box(b"stco", 0, 0, |s| {
                        s.extend_from_slice(&(mp4.audio_offsets.len() as u32).to_be_bytes());
                        for &off in &mp4.audio_offsets {
                            s.extend_from_slice(&off.to_be_bytes());
                        }
                    }));
                }));
            }));
        }));
    })
}

fn make_dinf() -> Vec<u8> {
    make_box(b"dinf", |d| {
        d.extend_from_slice(&make_full_box(b"dref", 0, 0, |r| {
            r.extend_from_slice(&1u32.to_be_bytes());
            r.extend_from_slice(&make_full_box(b"url ", 0, 1, |_| {}));
        }));
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn records_valid_wav_and_mp4_in_app() {
        let dir = std::env::temp_dir().join(format!("yh_rec_test_{}", std::process::id()));
        let _ = std::fs::create_dir_all(&dir);

        // 1. WAV audio recording
        let wav_path = dir.join("call.wav");
        let mgr = CallRecorderManager::new();
        mgr.start(wav_path.to_str().unwrap(), "会议录音", false, true, 15)
            .unwrap();
        let pcm = vec![1000i16; 4800];
        mgr.push_audio_pcm(&pcm, 48000, 2).unwrap();
        let res = mgr.stop().unwrap();
        assert!(res["bytes"].as_u64().unwrap() > 44);
        let raw_wav = std::fs::read(&wav_path).unwrap();
        assert_eq!(&raw_wav[0..4], b"RIFF");
        assert_eq!(&raw_wav[8..12], b"WAVE");

        // 2. MP4 video+audio recording
        let mp4_path = dir.join("call.mp4");
        mgr.start(mp4_path.to_str().unwrap(), "视频会议", true, true, 15)
            .unwrap();
        let rgba = vec![80u8; 64 * 64 * 4];
        mgr.push_video_rgba(&rgba, 64, 64).unwrap();
        mgr.push_video_rgba(&rgba, 64, 64).unwrap();
        mgr.push_audio_pcm(&pcm, 48000, 2).unwrap();
        let mp4_res = mgr.stop().unwrap();
        assert_eq!(mp4_res["videoFrames"].as_u64().unwrap(), 2);
        assert!(mp4_res["bytes"].as_u64().unwrap() > 500);
        let raw_mp4 = std::fs::read(&mp4_path).unwrap();
        assert_eq!(&raw_mp4[4..8], b"ftyp");
        assert!(raw_mp4.windows(4).any(|w| w == b"moov"));
        assert!(raw_mp4.windows(4).any(|w| w == b"avc1"));
        assert!(raw_mp4.windows(4).any(|w| w == b"sowt"));

        let _ = std::fs::remove_dir_all(&dir);
    }
}
