//! 原始分轨读写模块：
//! - 音频轨：标准 48kHz 双声道 16 位 PCM WAV 文件（零有损二次编码，附带精确起始时间码）；
//! - 视频轨：轻量带单调时间戳帧文件（`.yhvid`），每帧记录 `[pts_ms:u64][width:u32][height:u32][codec:u8][len:u32][payload]`，
//!   其中 `codec=1` 为免二次压缩的 JPEG 原画帧，`codec=2` 为原始 H.264 Annex-B 帧，支持按毫秒时间码随机定位检索。
use jpeg_encoder::{ColorType, Encoder as JpegEncoder};
use std::{
    fs::File,
    io::{BufReader, BufWriter, Read, Seek, SeekFrom, Write},
    path::Path,
};

const YHVID_MAGIC: &[u8; 8] = b"YHVID001";
pub const CODEC_JPEG: u8 = 1;
pub const CODEC_H264: u8 = 2;

/// 写入单个原始音频轨 WAV 文件（48kHz 16 位双声道 PCM）。
pub struct RawWavTrackWriter {
    writer: BufWriter<File>,
    data_bytes: u64,
    pub sample_rate: u32,
    pub channels: u16,
    pub start_ms: u64,
    pub last_ms: u64,
}

impl RawWavTrackWriter {
    pub fn create(
        path: &Path,
        start_ms: u64,
        sample_rate: u32,
        channels: u16,
    ) -> Result<Self, String> {
        let f = File::create(path).map_err(|e| format!("无法创建音轨文件：{e}"))?;
        let mut writer = BufWriter::new(f);
        let hdr = build_wav_header(0, sample_rate, channels);
        writer
            .write_all(&hdr)
            .map_err(|e| format!("写入音轨文件头失败：{e}"))?;
        Ok(Self {
            writer,
            data_bytes: 0,
            sample_rate,
            channels,
            start_ms,
            last_ms: start_ms,
        })
    }

    pub fn push_pcm(&mut self, samples: &[i16], pts_ms: u64) -> Result<(), String> {
        if samples.is_empty() {
            return Ok(());
        }
        let ch = self.channels.max(1) as u64;
        let sr = self.sample_rate.max(8000) as u64;
        let written_frames = self.data_bytes / (2 * ch);
        let expected_ms = self
            .start_ms
            .saturating_add(written_frames.saturating_mul(1000) / sr);
        if pts_ms > expected_ms.saturating_add(120) {
            let gap_ms = (pts_ms - expected_ms).min(10_000);
            let pad_frames = (gap_ms.saturating_mul(sr) / 1000) as usize;
            if pad_frames > 0 {
                let pad_bytes = vec![0u8; pad_frames * (ch as usize) * 2];
                self.writer
                    .write_all(&pad_bytes)
                    .map_err(|e| format!("写入音轨静音对齐数据失败：{e}"))?;
                self.data_bytes += pad_bytes.len() as u64;
            }
        }
        let mut bytes = Vec::with_capacity(samples.len() * 2);
        for &s in samples {
            bytes.extend_from_slice(&s.to_le_bytes());
        }
        self.writer
            .write_all(&bytes)
            .map_err(|e| format!("写入音轨数据失败：{e}"))?;
        self.data_bytes += bytes.len() as u64;
        let ch = self.channels.max(1) as u64;
        let sr = self.sample_rate.max(8000) as u64;
        let dur_ms = (samples.len() as u64 / ch) * 1000 / sr;
        self.last_ms = self.last_ms.max(pts_ms.saturating_add(dur_ms));
        Ok(())
    }

    pub fn finalize(mut self) -> Result<(u64, u64), String> {
        self.writer
            .flush()
            .map_err(|e| format!("刷新音轨文件失败：{e}"))?;
        let capped = self.data_bytes.min(u32::MAX as u64 - 44) as u32;
        let hdr = build_wav_header(capped, self.sample_rate, self.channels);
        self.writer
            .seek(SeekFrom::Start(0))
            .map_err(|e| format!("回填音轨头失败：{e}"))?;
        self.writer
            .write_all(&hdr)
            .map_err(|e| format!("更新音轨头失败：{e}"))?;
        self.writer
            .flush()
            .map_err(|e| format!("保存音轨文件失败：{e}"))?;
        let samples_per_ch = self.data_bytes / (2 * self.channels.max(1) as u64);
        let computed_end =
            self.start_ms + samples_per_ch * 1000 / self.sample_rate.max(8000) as u64;
        Ok((samples_per_ch, self.last_ms.max(computed_end)))
    }
}

pub fn build_wav_header(data_bytes: u32, sample_rate: u32, channels: u16) -> [u8; 44] {
    let ch = channels.max(1);
    let sr = sample_rate.max(8000);
    let byte_rate = sr * (ch as u32) * 2;
    let block_align = ch * 2;
    let mut h = [0u8; 44];
    h[0..4].copy_from_slice(b"RIFF");
    h[4..8].copy_from_slice(&(36u32.saturating_add(data_bytes)).to_le_bytes());
    h[8..12].copy_from_slice(b"WAVE");
    h[12..16].copy_from_slice(b"fmt ");
    h[16..20].copy_from_slice(&16u32.to_le_bytes());
    h[20..22].copy_from_slice(&1u16.to_le_bytes());
    h[22..24].copy_from_slice(&ch.to_le_bytes());
    h[24..28].copy_from_slice(&sr.to_le_bytes());
    h[28..32].copy_from_slice(&byte_rate.to_le_bytes());
    h[32..34].copy_from_slice(&block_align.to_le_bytes());
    h[34..36].copy_from_slice(&16u16.to_le_bytes());
    h[36..40].copy_from_slice(b"data");
    h[40..44].copy_from_slice(&data_bytes.to_le_bytes());
    h
}

/// 读取 WAV 文件并统一归一化到 48kHz 双声道 PCM。
pub fn read_wav_as_48k_stereo(path: &Path) -> Result<Vec<i16>, String> {
    let mut f = File::open(path).map_err(|e| format!("无法打开音轨文件：{e}"))?;
    let mut hdr = [0u8; 44];
    if f.read_exact(&mut hdr).is_err() || &hdr[0..4] != b"RIFF" || &hdr[8..12] != b"WAVE" {
        return Ok(Vec::new());
    }
    let ch = u16::from_le_bytes([hdr[22], hdr[23]]).max(1);
    let sr = u32::from_le_bytes([hdr[24], hdr[25], hdr[26], hdr[27]]).max(8000);
    let mut raw = Vec::new();
    f.read_to_end(&mut raw)
        .map_err(|e| format!("读取音轨数据失败：{e}"))?;
    let samples: Vec<i16> = raw
        .as_chunks::<2>()
        .0
        .iter()
        .map(|&c| i16::from_le_bytes(c))
        .collect();
    Ok(normalize_to_48k_stereo(&samples, sr, ch))
}

/// 写入单个原始视频轨（带统一毫秒时间码）。
pub struct RawVideoTrackWriter {
    writer: BufWriter<File>,
    pub last_ms: u64,
    pub width: u32,
    pub height: u32,
    pub frame_count: u64,
}

impl RawVideoTrackWriter {
    pub fn create(path: &Path, start_ms: u64) -> Result<Self, String> {
        let f = File::create(path).map_err(|e| format!("无法创建视频轨文件：{e}"))?;
        let mut writer = BufWriter::new(f);
        writer
            .write_all(YHVID_MAGIC)
            .map_err(|e| format!("写入视频轨头失败：{e}"))?;
        Ok(Self {
            writer,
            last_ms: start_ms,
            width: 0,
            height: 0,
            frame_count: 0,
        })
    }

    /// 直接写入已编码字节流（例如摄像头原图 JPEG 或 H.264 帧），避免录制阶段二次编码。
    pub fn push_encoded(
        &mut self,
        pts_ms: u64,
        width: u32,
        height: u32,
        codec: u8,
        payload: &[u8],
    ) -> Result<(), String> {
        if payload.is_empty() {
            return Ok(());
        }
        let mut hdr = [0u8; 21];
        hdr[0..8].copy_from_slice(&pts_ms.to_le_bytes());
        hdr[8..12].copy_from_slice(&width.to_le_bytes());
        hdr[12..16].copy_from_slice(&height.to_le_bytes());
        hdr[16] = codec;
        hdr[17..21].copy_from_slice(&(payload.len() as u32).to_le_bytes());
        self.writer
            .write_all(&hdr)
            .map_err(|e| format!("写入视频帧头失败：{e}"))?;
        self.writer
            .write_all(payload)
            .map_err(|e| format!("写入视频帧数据失败：{e}"))?;
        if width > 0 && height > 0 {
            self.width = width;
            self.height = height;
        }
        self.last_ms = self.last_ms.max(pts_ms);
        self.frame_count += 1;
        Ok(())
    }

    /// 当来源仅提供原始 RGBA 像素时，执行轻量单次 JPEG 保存。
    pub fn push_rgba(
        &mut self,
        pts_ms: u64,
        width: u32,
        height: u32,
        rgba: &[u8],
    ) -> Result<(), String> {
        if width == 0 || height == 0 || rgba.len() < (width * height * 4) as usize {
            return Ok(());
        }
        let mut jpeg = Vec::with_capacity((width * height / 6) as usize);
        let encoder = JpegEncoder::new(&mut jpeg, 86);
        encoder
            .encode(rgba, width as u16, height as u16, ColorType::Rgba)
            .map_err(|e| format!("保存视频帧失败：{e}"))?;
        self.push_encoded(pts_ms, width, height, CODEC_JPEG, &jpeg)
    }

    pub fn finalize(mut self) -> Result<(u64, u64, u32, u32), String> {
        self.writer
            .flush()
            .map_err(|e| format!("刷新视频轨文件失败：{e}"))?;
        Ok((self.frame_count, self.last_ms, self.width, self.height))
    }
}

/// 原始视频轨帧索引项，支持离线合并按统一时间码 O(log N) 取帧。
#[derive(Clone, Debug)]
pub struct IndexedVideoFrame {
    pub pts_ms: u64,
    pub width: u32,
    pub height: u32,
    pub codec: u8,
    pub file_offset: u64,
    pub byte_len: u32,
}

pub struct RawVideoTrackReader {
    file: File,
    pub frames: Vec<IndexedVideoFrame>,
}

impl RawVideoTrackReader {
    pub fn open(path: &Path) -> Result<Self, String> {
        let f = File::open(path).map_err(|e| format!("无法打开视频轨文件：{e}"))?;
        let mut reader = BufReader::new(f);
        let mut magic = [0u8; 8];
        if reader.read_exact(&mut magic).is_err() || &magic != YHVID_MAGIC {
            return Err("不支持的视频轨文件格式".to_owned());
        }
        let mut frames = Vec::new();
        let mut offset = 8u64;
        let mut hdr = [0u8; 21];
        while reader.read_exact(&mut hdr).is_ok() {
            let pts_ms = u64::from_le_bytes(hdr[0..8].try_into().unwrap());
            let width = u32::from_le_bytes(hdr[8..12].try_into().unwrap());
            let height = u32::from_le_bytes(hdr[12..16].try_into().unwrap());
            let codec = hdr[16];
            let byte_len = u32::from_le_bytes(hdr[17..21].try_into().unwrap());
            let data_offset = offset + 21;
            if reader.seek(SeekFrom::Current(byte_len as i64)).is_err() {
                break;
            }
            frames.push(IndexedVideoFrame {
                pts_ms,
                width,
                height,
                codec,
                file_offset: data_offset,
                byte_len,
            });
            offset = data_offset + byte_len as u64;
        }
        let file = reader.into_inner();
        Ok(Self { file, frames })
    }

    /// 按统一毫秒时间码查找不晚于 `target_ms` 的最近帧，避免时间漂移。
    pub fn read_frame_at(&mut self, target_ms: u64) -> Option<(IndexedVideoFrame, Vec<u8>)> {
        if self.frames.is_empty() {
            return None;
        }
        let idx = match self.frames.binary_search_by_key(&target_ms, |f| f.pts_ms) {
            Ok(i) => i,
            Err(0) => 0,
            Err(i) => i - 1,
        };
        let meta = self.frames[idx].clone();
        if self.file.seek(SeekFrom::Start(meta.file_offset)).is_err() {
            return None;
        }
        let mut buf = vec![0u8; meta.byte_len as usize];
        if self.file.read_exact(&mut buf).is_err() {
            return None;
        }
        Some((meta, buf))
    }
}

pub fn normalize_to_48k_stereo(pcm: &[i16], src_rate: u32, src_channels: u16) -> Vec<i16> {
    let ch = (src_channels as usize).max(1);
    let src_frames = pcm.len() / ch;
    if src_frames == 0 {
        return Vec::new();
    }
    if src_rate == 48_000 && ch == 2 {
        return pcm[..src_frames * 2].to_vec();
    }
    let dst_frames = ((src_frames as u64 * 48_000) / (src_rate.max(8000) as u64)).max(1) as usize;
    let mut out = Vec::with_capacity(dst_frames * 2);
    for i in 0..dst_frames {
        let pos = (i as f64) * (src_frames as f64) / (dst_frames as f64);
        let idx = (pos as usize).min(src_frames - 1);
        let next = (idx + 1).min(src_frames - 1);
        let frac = pos - (idx as f64);
        let l0 = pcm[idx * ch] as f64;
        let l1 = pcm[next * ch] as f64;
        let r0 = pcm[idx * ch + if ch > 1 { 1 } else { 0 }] as f64;
        let r1 = pcm[next * ch + if ch > 1 { 1 } else { 0 }] as f64;
        out.push((l0 + (l1 - l0) * frac).round().clamp(-32768.0, 32767.0) as i16);
        out.push((r0 + (r1 - r0) * frac).round().clamp(-32768.0, 32767.0) as i16);
    }
    out
}

/// 将若干条带 `start_ms` 偏移的 48kHz 双声道音轨按统一时间码混音到同一时间轴。
pub fn mix_audio_tracks_aligned(total_duration_ms: u64, segments: &[(u64, Vec<i16>)]) -> Vec<i16> {
    let total_frames = ((total_duration_ms.max(100) * 48_000) / 1000) as usize;
    let mut acc = vec![0i32; total_frames * 2];
    for (start_ms, pcm) in segments {
        let start_frame = ((*start_ms * 48_000) / 1000) as usize;
        let start_idx = start_frame * 2;
        if start_idx >= acc.len() {
            continue;
        }
        let max_len = (acc.len() - start_idx).min(pcm.len());
        for i in 0..max_len {
            acc[start_idx + i] = acc[start_idx + i].saturating_add(pcm[i] as i32);
        }
    }
    acc.into_iter()
        .map(|v| v.clamp(i16::MIN as i32, i16::MAX as i32) as i16)
        .collect()
}

/// 将单条带 `start_ms` 偏移的 48kHz 双声道音轨对齐填充为完整时长（无声段填 0），保证多轨时间码零错位。
pub fn align_single_audio_track(total_duration_ms: u64, start_ms: u64, pcm: &[i16]) -> Vec<i16> {
    let total_frames = ((total_duration_ms.max(100) * 48_000) / 1000) as usize;
    let mut out = vec![0i16; total_frames * 2];
    let start_idx = ((start_ms * 48_000) / 1000) as usize * 2;
    if start_idx < out.len() {
        let n = (out.len() - start_idx).min(pcm.len());
        out[start_idx..start_idx + n].copy_from_slice(&pcm[..n]);
    }
    out
}
