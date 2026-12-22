//! 应用内通话本地录音与音视频录制器（纯 Rust 内置实现，不依赖任何外部命令行工具，全平台通用）：
//! - 纯音频模式：48kHz 双声道 16 位 PCM WAV；
//! - 音视频模式：内置 Motion-JPEG（`jpeg`）+ 48kHz 双声道 16 位小端 PCM（`sowt`）标准 QuickTime/MP4 封装格式。
use base64::Engine as _;
use jpeg_encoder::{ColorType, Encoder as JpegEncoder};
use serde_json::{Value, json};
use std::{
    fs::File,
    io::{BufWriter, Seek, SeekFrom, Write},
    path::PathBuf,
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
    h[20..22].copy_from_slice(&1u16.to_le_bytes());
    h[22..24].copy_from_slice(&AUDIO_CHANNELS.to_le_bytes());
    h[24..28].copy_from_slice(&AUDIO_SAMPLE_RATE.to_le_bytes());
    h[28..32].copy_from_slice(&byte_rate.to_le_bytes());
    h[32..34].copy_from_slice(&block_align.to_le_bytes());
    h[34..36].copy_from_slice(&16u16.to_le_bytes());
    h[36..40].copy_from_slice(b"data");
    h[40..44].copy_from_slice(&data_bytes.to_le_bytes());
    h
}

/// 纯 Rust ISO-BMFF/QuickTime 音视频录制器（Motion-JPEG 视频 + 48kHz 16-bit PCM 音频）。
struct NativeMp4Writer {
    writer: BufWriter<File>,
    width: u32,
    height: u32,
    fps: u32,
    mdat_start: u64,
    cursor: u64,
    video_offsets: Vec<u64>,
    video_sizes: Vec<u32>,
    audio_chunks: Vec<(u64, u32)>,
    audio_samples: u64,
}

impl NativeMp4Writer {
    fn create(path: &PathBuf, width: u32, height: u32, fps: u32) -> Result<Self, String> {
        let f = File::create(path).map_err(|e| format!("无法创建视频文件：{e}"))?;
        let mut writer = BufWriter::new(f);
        // ftyp box: qt / isom 兼容头
        let mut ftyp = Vec::with_capacity(28);
        ftyp.extend_from_slice(&28u32.to_be_bytes());
        ftyp.extend_from_slice(b"ftyp");
        ftyp.extend_from_slice(b"qt  ");
        ftyp.extend_from_slice(&0x0000_0200u32.to_be_bytes());
        ftyp.extend_from_slice(b"qt  isommp42");
        writer
            .write_all(&ftyp)
            .map_err(|e| format!("写入文件头失败：{e}"))?;
        let mdat_start = ftyp.len() as u64;
        // 64 位扩展 mdat 头（16 字节占位，收尾时回填真实长度）
        let mut mdat_hdr = [0u8; 16];
        mdat_hdr[0..4].copy_from_slice(&1u32.to_be_bytes());
        mdat_hdr[4..8].copy_from_slice(b"mdat");
        writer
            .write_all(&mdat_hdr)
            .map_err(|e| format!("写入媒体数据头失败：{e}"))?;
        Ok(Self {
            writer,
            width,
            height,
            fps,
            mdat_start,
            cursor: mdat_start + 16,
            video_offsets: Vec::new(),
            video_sizes: Vec::new(),
            audio_chunks: Vec::new(),
            audio_samples: 0,
        })
    }

    fn push_rgba(&mut self, rgba: &[u8], w: u32, h: u32) -> Result<(), String> {
        let scaled = if w == self.width && h == self.height && rgba.len() == (w * h * 4) as usize {
            rgba.to_vec()
        } else {
            letterbox_scale_rgba(
                rgba,
                w as usize,
                h as usize,
                self.width as usize,
                self.height as usize,
            )
        };
        let mut jpeg = Vec::with_capacity((self.width * self.height / 6) as usize);
        let encoder = JpegEncoder::new(&mut jpeg, 82);
        encoder
            .encode(
                &scaled,
                self.width as u16,
                self.height as u16,
                ColorType::Rgba,
            )
            .map_err(|e| format!("编码视频帧失败：{e}"))?;
        let offset = self.cursor;
        let size = jpeg.len() as u32;
        self.writer
            .write_all(&jpeg)
            .map_err(|e| format!("写入视频帧失败：{e}"))?;
        self.cursor += size as u64;
        self.video_offsets.push(offset);
        self.video_sizes.push(size);
        Ok(())
    }

    fn push_pcm_48k_stereo(&mut self, samples: &[i16]) -> Result<(), String> {
        if samples.is_empty() {
            return Ok(());
        }
        let frames = (samples.len() / 2) as u32;
        if frames == 0 {
            return Ok(());
        }
        let mut bytes = Vec::with_capacity((frames as usize) * 4);
        for &s in &samples[..(frames as usize) * 2] {
            bytes.extend_from_slice(&s.to_le_bytes());
        }
        let offset = self.cursor;
        self.writer
            .write_all(&bytes)
            .map_err(|e| format!("写入伴音数据失败：{e}"))?;
        self.cursor += bytes.len() as u64;
        self.audio_chunks.push((offset, frames));
        self.audio_samples += frames as u64;
        Ok(())
    }

    fn finalize(mut self) -> Result<(u64, u64), String> {
        if self.video_offsets.is_empty() {
            let blank = make_blank_rgba(self.width as usize, self.height as usize);
            self.push_rgba(&blank, self.width, self.height)?;
        }
        let mdat_size = self.cursor - self.mdat_start;
        let moov = build_moov_box(
            self.width,
            self.height,
            self.fps,
            &self.video_offsets,
            &self.video_sizes,
            &self.audio_chunks,
            self.audio_samples,
        );
        self.writer
            .write_all(&moov)
            .map_err(|e| format!("写入索引头失败：{e}"))?;
        self.writer
            .flush()
            .map_err(|e| format!("刷新视频文件失败：{e}"))?;
        self.writer
            .seek(SeekFrom::Start(self.mdat_start + 8))
            .map_err(|e| format!("回填媒体长度失败：{e}"))?;
        self.writer
            .write_all(&mdat_size.to_be_bytes())
            .map_err(|e| format!("更新媒体长度失败：{e}"))?;
        self.writer
            .flush()
            .map_err(|e| format!("完成视频文件写入失败：{e}"))?;
        Ok((self.video_offsets.len() as u64, self.audio_samples))
    }
}

fn mp4_box(tag: &[u8; 4], payload: &[u8]) -> Vec<u8> {
    let total = (8 + payload.len()) as u32;
    let mut out = Vec::with_capacity(total as usize);
    out.extend_from_slice(&total.to_be_bytes());
    out.extend_from_slice(tag);
    out.extend_from_slice(payload);
    out
}

fn mp4_full_box(tag: &[u8; 4], version: u8, flags: u32, payload: &[u8]) -> Vec<u8> {
    let mut body = Vec::with_capacity(4 + payload.len());
    body.push(version);
    body.extend_from_slice(&flags.to_be_bytes()[1..4]);
    body.extend_from_slice(payload);
    mp4_box(tag, &body)
}

fn build_moov_box(
    width: u32,
    height: u32,
    fps: u32,
    video_offsets: &[u64],
    video_sizes: &[u32],
    audio_chunks: &[(u64, u32)],
    audio_samples: u64,
) -> Vec<u8> {
    let movie_timescale = 1000u32;
    let v_frames = video_offsets.len() as u64;
    let v_dur_ms = (v_frames * 1000) / (fps.max(1) as u64);
    let a_dur_ms = (audio_samples * 1000) / (AUDIO_SAMPLE_RATE as u64);
    let total_dur_ms = v_dur_ms.max(a_dur_ms).max(100) as u32;

    // mvhd
    let mut mvhd = Vec::with_capacity(96);
    mvhd.extend_from_slice(&0u32.to_be_bytes()); // creation
    mvhd.extend_from_slice(&0u32.to_be_bytes()); // modification
    mvhd.extend_from_slice(&movie_timescale.to_be_bytes());
    mvhd.extend_from_slice(&total_dur_ms.to_be_bytes());
    mvhd.extend_from_slice(&0x0001_0000u32.to_be_bytes()); // rate 1.0
    mvhd.extend_from_slice(&0x0100u16.to_be_bytes()); // volume 1.0
    mvhd.extend_from_slice(&[0u8; 10]);
    for &m in &[0x0001_0000u32, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000] {
        mvhd.extend_from_slice(&m.to_be_bytes());
    }
    mvhd.extend_from_slice(&[0u8; 24]);
    let next_track_id: u32 = if audio_chunks.is_empty() { 2 } else { 3 };
    mvhd.extend_from_slice(&next_track_id.to_be_bytes());

    let mut moov_body = mp4_full_box(b"mvhd", 0, 0, &mvhd);
    moov_body.extend_from_slice(&build_video_trak(
        1,
        width,
        height,
        fps.max(1),
        v_dur_ms.max(100) as u32,
        video_offsets,
        video_sizes,
    ));
    if !audio_chunks.is_empty() && audio_samples > 0 {
        moov_body.extend_from_slice(&build_audio_trak(
            2,
            a_dur_ms.max(100) as u32,
            audio_chunks,
            audio_samples,
        ));
    }
    mp4_box(b"moov", &moov_body)
}

fn build_tkhd(track_id: u32, duration_ms: u32, width: u32, height: u32, is_audio: bool) -> Vec<u8> {
    let mut b = Vec::with_capacity(80);
    b.extend_from_slice(&0u32.to_be_bytes());
    b.extend_from_slice(&0u32.to_be_bytes());
    b.extend_from_slice(&track_id.to_be_bytes());
    b.extend_from_slice(&0u32.to_be_bytes());
    b.extend_from_slice(&duration_ms.to_be_bytes());
    b.extend_from_slice(&[0u8; 8]);
    b.extend_from_slice(&0u16.to_be_bytes()); // layer
    b.extend_from_slice(&0u16.to_be_bytes()); // alt group
    b.extend_from_slice(&(if is_audio { 0x0100u16 } else { 0u16 }).to_be_bytes());
    b.extend_from_slice(&0u16.to_be_bytes());
    for &m in &[0x0001_0000u32, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000] {
        b.extend_from_slice(&m.to_be_bytes());
    }
    b.extend_from_slice(&(width << 16).to_be_bytes());
    b.extend_from_slice(&(height << 16).to_be_bytes());
    mp4_full_box(b"tkhd", 0, 3, &b)
}

fn build_mdhd(timescale: u32, duration: u32) -> Vec<u8> {
    let mut b = Vec::with_capacity(20);
    b.extend_from_slice(&0u32.to_be_bytes());
    b.extend_from_slice(&0u32.to_be_bytes());
    b.extend_from_slice(&timescale.to_be_bytes());
    b.extend_from_slice(&duration.to_be_bytes());
    b.extend_from_slice(&0x55c4u16.to_be_bytes()); // und
    b.extend_from_slice(&0u16.to_be_bytes());
    mp4_full_box(b"mdhd", 0, 0, &b)
}

fn build_hdlr(handler: &[u8; 4], name: &[u8]) -> Vec<u8> {
    let mut b = Vec::with_capacity(24 + name.len());
    b.extend_from_slice(&0u32.to_be_bytes());
    b.extend_from_slice(handler);
    b.extend_from_slice(&[0u8; 12]);
    b.extend_from_slice(name);
    b.push(0);
    mp4_full_box(b"hdlr", 0, 0, &b)
}

fn build_dinf() -> Vec<u8> {
    let url = mp4_full_box(b"url ", 0, 1, &[]);
    let mut dref = Vec::with_capacity(4 + url.len());
    dref.extend_from_slice(&1u32.to_be_bytes());
    dref.extend_from_slice(&url);
    mp4_box(b"dinf", &mp4_full_box(b"dref", 0, 0, &dref))
}

fn build_video_trak(
    track_id: u32,
    width: u32,
    height: u32,
    fps: u32,
    duration_ms: u32,
    offsets: &[u64],
    sizes: &[u32],
) -> Vec<u8> {
    let count = offsets.len() as u32;
    let tkhd = build_tkhd(track_id, duration_ms, width, height, false);
    let mdhd = build_mdhd(fps, count);
    let hdlr = build_hdlr(b"vide", b"VideoHandler");
    let vmhd = mp4_full_box(b"vmhd", 0, 1, &[0u8; 8]);
    let dinf = build_dinf();

    // stsd -> jpeg
    let mut jpeg_entry = Vec::with_capacity(78);
    jpeg_entry.extend_from_slice(&[0u8; 6]);
    jpeg_entry.extend_from_slice(&1u16.to_be_bytes()); // data ref index
    jpeg_entry.extend_from_slice(&[0u8; 16]);
    jpeg_entry.extend_from_slice(&(width as u16).to_be_bytes());
    jpeg_entry.extend_from_slice(&(height as u16).to_be_bytes());
    jpeg_entry.extend_from_slice(&0x0048_0000u32.to_be_bytes());
    jpeg_entry.extend_from_slice(&0x0048_0000u32.to_be_bytes());
    jpeg_entry.extend_from_slice(&0u32.to_be_bytes());
    jpeg_entry.extend_from_slice(&1u16.to_be_bytes());
    jpeg_entry.extend_from_slice(&[0u8; 32]);
    jpeg_entry.extend_from_slice(&0x0018u16.to_be_bytes());
    jpeg_entry.extend_from_slice(&0xffffu16.to_be_bytes());
    let jpeg_box = mp4_box(b"jpeg", &jpeg_entry);
    let mut stsd_body = Vec::with_capacity(4 + jpeg_box.len());
    stsd_body.extend_from_slice(&1u32.to_be_bytes());
    stsd_body.extend_from_slice(&jpeg_box);
    let stsd = mp4_full_box(b"stsd", 0, 0, &stsd_body);

    // stts
    let mut stts_body = Vec::with_capacity(12);
    stts_body.extend_from_slice(&1u32.to_be_bytes());
    stts_body.extend_from_slice(&count.to_be_bytes());
    stts_body.extend_from_slice(&1u32.to_be_bytes());
    let stts = mp4_full_box(b"stts", 0, 0, &stts_body);

    // stsc (1 sample per chunk)
    let mut stsc_body = Vec::with_capacity(16);
    stsc_body.extend_from_slice(&1u32.to_be_bytes());
    stsc_body.extend_from_slice(&1u32.to_be_bytes());
    stsc_body.extend_from_slice(&1u32.to_be_bytes());
    stsc_body.extend_from_slice(&1u32.to_be_bytes());
    let stsc = mp4_full_box(b"stsc", 0, 0, &stsc_body);

    // stsz
    let mut stsz_body = Vec::with_capacity(8 + sizes.len() * 4);
    stsz_body.extend_from_slice(&0u32.to_be_bytes());
    stsz_body.extend_from_slice(&count.to_be_bytes());
    for &sz in sizes {
        stsz_body.extend_from_slice(&sz.to_be_bytes());
    }
    let stsz = mp4_full_box(b"stsz", 0, 0, &stsz_body);

    // co64
    let mut co64_body = Vec::with_capacity(4 + offsets.len() * 8);
    co64_body.extend_from_slice(&count.to_be_bytes());
    for &off in offsets {
        co64_body.extend_from_slice(&off.to_be_bytes());
    }
    let co64 = mp4_full_box(b"co64", 0, 0, &co64_body);

    let mut stbl_body = Vec::new();
    stbl_body.extend_from_slice(&stsd);
    stbl_body.extend_from_slice(&stts);
    stbl_body.extend_from_slice(&stsc);
    stbl_body.extend_from_slice(&stsz);
    stbl_body.extend_from_slice(&co64);
    let stbl = mp4_box(b"stbl", &stbl_body);

    let mut minf_body = Vec::new();
    minf_body.extend_from_slice(&vmhd);
    minf_body.extend_from_slice(&dinf);
    minf_body.extend_from_slice(&stbl);
    let minf = mp4_box(b"minf", &minf_body);

    let mut mdia_body = Vec::new();
    mdia_body.extend_from_slice(&mdhd);
    mdia_body.extend_from_slice(&hdlr);
    mdia_body.extend_from_slice(&minf);
    let mdia = mp4_box(b"mdia", &mdia_body);

    let mut trak_body = Vec::new();
    trak_body.extend_from_slice(&tkhd);
    trak_body.extend_from_slice(&mdia);
    mp4_box(b"trak", &trak_body)
}

fn build_audio_trak(
    track_id: u32,
    duration_ms: u32,
    chunks: &[(u64, u32)],
    total_samples: u64,
) -> Vec<u8> {
    let tkhd = build_tkhd(track_id, duration_ms, 0, 0, true);
    let mdhd = build_mdhd(AUDIO_SAMPLE_RATE, total_samples.min(u32::MAX as u64) as u32);
    let hdlr = build_hdlr(b"soun", b"SoundHandler");
    let smhd = mp4_full_box(b"smhd", 0, 0, &[0u8; 4]);
    let dinf = build_dinf();

    // stsd -> sowt (16-bit signed little-endian PCM, 48kHz stereo)
    let mut sowt_entry = Vec::with_capacity(28);
    sowt_entry.extend_from_slice(&[0u8; 6]);
    sowt_entry.extend_from_slice(&1u16.to_be_bytes());
    sowt_entry.extend_from_slice(&[0u8; 8]);
    sowt_entry.extend_from_slice(&AUDIO_CHANNELS.to_be_bytes());
    sowt_entry.extend_from_slice(&16u16.to_be_bytes());
    sowt_entry.extend_from_slice(&0u32.to_be_bytes());
    sowt_entry.extend_from_slice(&(AUDIO_SAMPLE_RATE << 16).to_be_bytes());
    let sowt_box = mp4_box(b"sowt", &sowt_entry);
    let mut stsd_body = Vec::with_capacity(4 + sowt_box.len());
    stsd_body.extend_from_slice(&1u32.to_be_bytes());
    stsd_body.extend_from_slice(&sowt_box);
    let stsd = mp4_full_box(b"stsd", 0, 0, &stsd_body);

    // stts
    let mut stts_body = Vec::with_capacity(12);
    stts_body.extend_from_slice(&1u32.to_be_bytes());
    stts_body.extend_from_slice(&(total_samples.min(u32::MAX as u64) as u32).to_be_bytes());
    stts_body.extend_from_slice(&1u32.to_be_bytes());
    let stts = mp4_full_box(b"stts", 0, 0, &stts_body);

    // stsc (one entry per chunk with its exact sample count)
    let mut stsc_body = Vec::with_capacity(4 + chunks.len() * 12);
    stsc_body.extend_from_slice(&(chunks.len() as u32).to_be_bytes());
    for (idx, &(_, frames)) in chunks.iter().enumerate() {
        stsc_body.extend_from_slice(&((idx + 1) as u32).to_be_bytes());
        stsc_body.extend_from_slice(&frames.to_be_bytes());
        stsc_body.extend_from_slice(&1u32.to_be_bytes());
    }
    let stsc = mp4_full_box(b"stsc", 0, 0, &stsc_body);

    // stsz (constant sample size = 4 bytes per stereo i16 frame)
    let mut stsz_body = Vec::with_capacity(8);
    stsz_body.extend_from_slice(&4u32.to_be_bytes());
    stsz_body.extend_from_slice(&(total_samples.min(u32::MAX as u64) as u32).to_be_bytes());
    let stsz = mp4_full_box(b"stsz", 0, 0, &stsz_body);

    // co64
    let mut co64_body = Vec::with_capacity(4 + chunks.len() * 8);
    co64_body.extend_from_slice(&(chunks.len() as u32).to_be_bytes());
    for &(off, _) in chunks {
        co64_body.extend_from_slice(&off.to_be_bytes());
    }
    let co64 = mp4_full_box(b"co64", 0, 0, &co64_body);

    let mut stbl_body = Vec::new();
    stbl_body.extend_from_slice(&stsd);
    stbl_body.extend_from_slice(&stts);
    stbl_body.extend_from_slice(&stsc);
    stbl_body.extend_from_slice(&stsz);
    stbl_body.extend_from_slice(&co64);
    let stbl = mp4_box(b"stbl", &stbl_body);

    let mut minf_body = Vec::new();
    minf_body.extend_from_slice(&smhd);
    minf_body.extend_from_slice(&dinf);
    minf_body.extend_from_slice(&stbl);
    let minf = mp4_box(b"minf", &minf_body);

    let mut mdia_body = Vec::new();
    mdia_body.extend_from_slice(&mdhd);
    mdia_body.extend_from_slice(&hdlr);
    mdia_body.extend_from_slice(&minf);
    let mdia = mp4_box(b"mdia", &mdia_body);

    let mut trak_body = Vec::new();
    trak_body.extend_from_slice(&tkhd);
    trak_body.extend_from_slice(&mdia);
    mp4_box(b"trak", &trak_body)
}

enum RecorderKind {
    Wav(SimpleWavWriter),
    Mp4(Box<NativeMp4Writer>),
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

    /// 开始录制：根据 `record_video` 创建 WAV 音频文件或内置标准 MP4 音视频文件。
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
            return Err("当前已有正在进行的录制任务".to_owned());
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
            let (w, h) = if landscape {
                (1280u32, 720u32)
            } else {
                (720u32, 1280u32)
            };
            RecorderKind::Mp4(Box::new(NativeMp4Writer::create(&target, w, h, safe_fps)?))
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
        }))
    }

    pub fn push_video_rgba_base64(
        &self,
        rgba_b64: &str,
        width: u32,
        height: u32,
    ) -> Result<Value, String> {
        let rgba = base64::engine::general_purpose::STANDARD
            .decode(rgba_b64)
            .map_err(|e| format!("解码视频帧数据失败：{e}"))?;
        self.push_video_rgba(&rgba, width, height)
    }

    pub fn push_video_rgba(&self, rgba: &[u8], width: u32, height: u32) -> Result<Value, String> {
        let mut guard = self
            .session
            .lock()
            .map_err(|_| "录制状态锁异常".to_owned())?;
        let Some(sess) = guard.as_mut() else {
            return Ok(json!({ "ok": false }));
        };
        if let RecorderKind::Mp4(mp4) = &mut sess.kind {
            mp4.push_rgba(rgba, width, height)?;
            return Ok(json!({ "ok": true, "frames": mp4.video_offsets.len() }));
        }
        Ok(json!({ "ok": true }))
    }

    pub fn push_audio_pcm_base64(
        &self,
        pcm_b64: &str,
        sample_rate: u32,
        channels: u16,
    ) -> Result<Value, String> {
        let raw = base64::engine::general_purpose::STANDARD
            .decode(pcm_b64)
            .map_err(|e| format!("解码音频数据失败：{e}"))?;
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
        let mut guard = self
            .session
            .lock()
            .map_err(|_| "录制状态锁异常".to_owned())?;
        let Some(sess) = guard.as_mut() else {
            return Ok(json!({ "ok": false }));
        };
        let normalized = normalize_to_48k_stereo(pcm, sample_rate.max(8000), channels.clamp(1, 2));
        match &mut sess.kind {
            RecorderKind::Wav(wav) => wav.write_stereo_pcm(&normalized)?,
            RecorderKind::Mp4(mp4) => mp4.push_pcm_48k_stereo(&normalized)?,
        }
        Ok(json!({ "ok": true }))
    }

    pub fn stop(&self) -> Result<Value, String> {
        let sess = {
            let mut guard = self
                .session
                .lock()
                .map_err(|_| "录制状态锁异常".to_owned())?;
            guard.take()
        };
        let Some(sess) = sess else {
            return Ok(json!({ "active": false }));
        };
        let duration_ms = sess.started_at.elapsed().as_millis() as u64;
        let path = sess.path;
        let title = sess.title;
        let (video_frames, audio_samples) = match sess.kind {
            RecorderKind::Wav(wav) => (0u64, wav.finalize()?),
            RecorderKind::Mp4(mp4) => mp4.finalize()?,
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
    if sw == 0 || sh == 0 || src.len() < sw * sh * 4 {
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
    fn records_valid_wav_and_native_mp4_without_cli() {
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
        assert!(mp4_res["audioSamples"].as_u64().unwrap() >= 4800);
        assert!(mp4_res["bytes"].as_u64().unwrap() > 500);
        let raw_mp4 = std::fs::read(&mp4_path).unwrap();
        assert_eq!(&raw_mp4[4..8], b"ftyp");
        assert!(raw_mp4.windows(4).any(|w| w == b"moov"));
        assert!(raw_mp4.windows(4).any(|w| w == b"jpeg"));
        assert!(raw_mp4.windows(4).any(|w| w == b"sowt"));

        let _ = std::fs::remove_dir_all(&dir);
    }
}
