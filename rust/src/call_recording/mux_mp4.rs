//! 多轨标准 MP4 / QuickTime 容器封装器（支持任意数量 MJPEG 视频轨 + 16 位 PCM 音轨，统一毫秒时间码零错位）。
use std::{
    fs::File,
    io::{BufWriter, Seek, SeekFrom, Write},
    path::Path,
};

pub struct Mp4VideoTrackSpec {
    pub name: String,
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub offsets: Vec<u64>,
    pub sizes: Vec<u32>,
}

pub struct Mp4AudioTrackSpec {
    pub name: String,
    pub sample_rate: u32,
    pub channels: u16,
    pub chunks: Vec<(u64, u32)>,
    pub total_samples: u64,
}

pub struct MultiTrackMp4Writer {
    writer: BufWriter<File>,
    mdat_start: u64,
    cursor: u64,
    video_tracks: Vec<Mp4VideoTrackSpec>,
    audio_tracks: Vec<Mp4AudioTrackSpec>,
}

impl MultiTrackMp4Writer {
    pub fn create(path: &Path) -> Result<Self, String> {
        let f = File::create(path).map_err(|e| format!("无法创建 MP4 文件：{e}"))?;
        let mut writer = BufWriter::new(f);
        let mut ftyp = Vec::with_capacity(28);
        ftyp.extend_from_slice(&28u32.to_be_bytes());
        ftyp.extend_from_slice(b"ftyp");
        ftyp.extend_from_slice(b"qt  ");
        ftyp.extend_from_slice(&0x0000_0200u32.to_be_bytes());
        ftyp.extend_from_slice(b"qt  isommp42");
        writer
            .write_all(&ftyp)
            .map_err(|e| format!("写入 MP4 文件头失败：{e}"))?;
        let mdat_start = ftyp.len() as u64;
        let mut mdat_hdr = [0u8; 16];
        mdat_hdr[0..4].copy_from_slice(&1u32.to_be_bytes());
        mdat_hdr[4..8].copy_from_slice(b"mdat");
        writer
            .write_all(&mdat_hdr)
            .map_err(|e| format!("写入 MP4 媒体头失败：{e}"))?;
        Ok(Self {
            writer,
            mdat_start,
            cursor: mdat_start + 16,
            video_tracks: Vec::new(),
            audio_tracks: Vec::new(),
        })
    }

    pub fn add_video_track(&mut self, name: String, width: u32, height: u32, fps: u32) -> usize {
        let idx = self.video_tracks.len();
        self.video_tracks.push(Mp4VideoTrackSpec {
            name,
            width: width.max(16),
            height: height.max(16),
            fps: fps.clamp(1, 60),
            offsets: Vec::new(),
            sizes: Vec::new(),
        });
        idx
    }

    pub fn add_audio_track(&mut self, name: String, sample_rate: u32, channels: u16) -> usize {
        let idx = self.audio_tracks.len();
        self.audio_tracks.push(Mp4AudioTrackSpec {
            name,
            sample_rate: sample_rate.max(8000),
            channels: channels.clamp(1, 2),
            chunks: Vec::new(),
            total_samples: 0,
        });
        idx
    }

    pub fn push_video_jpeg(&mut self, track_idx: usize, jpeg: &[u8]) -> Result<(), String> {
        let Some(track) = self.video_tracks.get_mut(track_idx) else {
            return Err("视频轨道索引越界".to_owned());
        };
        let offset = self.cursor;
        let size = jpeg.len() as u32;
        self.writer
            .write_all(jpeg)
            .map_err(|e| format!("写入视频帧失败：{e}"))?;
        self.cursor += size as u64;
        track.offsets.push(offset);
        track.sizes.push(size);
        Ok(())
    }

    pub fn push_audio_pcm(&mut self, track_idx: usize, pcm: &[i16]) -> Result<(), String> {
        if pcm.is_empty() {
            return Ok(());
        }
        let Some(track) = self.audio_tracks.get_mut(track_idx) else {
            return Err("音频轨道索引越界".to_owned());
        };
        let ch = track.channels as usize;
        let frames = (pcm.len() / ch) as u32;
        if frames == 0 {
            return Ok(());
        }
        let mut bytes = Vec::with_capacity((frames as usize) * ch * 2);
        for &s in &pcm[..(frames as usize) * ch] {
            bytes.extend_from_slice(&s.to_le_bytes());
        }
        let offset = self.cursor;
        self.writer
            .write_all(&bytes)
            .map_err(|e| format!("写入音频块失败：{e}"))?;
        self.cursor += bytes.len() as u64;
        track.chunks.push((offset, frames));
        track.total_samples += frames as u64;
        Ok(())
    }

    pub fn finalize(mut self) -> Result<(), String> {
        let mdat_size = self.cursor - self.mdat_start;
        let moov = build_multi_moov(&self.video_tracks, &self.audio_tracks);
        self.writer
            .write_all(&moov)
            .map_err(|e| format!("写入 MP4 索引失败：{e}"))?;
        self.writer
            .flush()
            .map_err(|e| format!("刷新 MP4 文件失败：{e}"))?;
        self.writer
            .seek(SeekFrom::Start(self.mdat_start + 8))
            .map_err(|e| format!("回填 MP4 长度失败：{e}"))?;
        self.writer
            .write_all(&mdat_size.to_be_bytes())
            .map_err(|e| format!("更新 MP4 长度失败：{e}"))?;
        self.writer
            .flush()
            .map_err(|e| format!("保存 MP4 文件失败：{e}"))
    }
}

fn mp4_box(tag: &[u8; 4], payload: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(8 + payload.len());
    out.extend_from_slice(&((8 + payload.len()) as u32).to_be_bytes());
    out.extend_from_slice(tag);
    out.extend_from_slice(payload);
    out
}

fn mp4_full_box(tag: &[u8; 4], version: u8, flags: u32, payload: &[u8]) -> Vec<u8> {
    let mut body = Vec::with_capacity(4 + payload.len());
    body.push(version);
    body.push(((flags >> 16) & 0xff) as u8);
    body.push(((flags >> 8) & 0xff) as u8);
    body.push((flags & 0xff) as u8);
    body.extend_from_slice(payload);
    mp4_box(tag, &body)
}

fn build_multi_moov(
    video_tracks: &[Mp4VideoTrackSpec],
    audio_tracks: &[Mp4AudioTrackSpec],
) -> Vec<u8> {
    let mut max_dur_ms = 100u64;
    for v in video_tracks {
        let ms = (v.offsets.len() as u64).saturating_mul(1000) / (v.fps.max(1) as u64);
        max_dur_ms = max_dur_ms.max(ms);
    }
    for a in audio_tracks {
        let ms = a.total_samples.saturating_mul(1000) / (a.sample_rate.max(8000) as u64);
        max_dur_ms = max_dur_ms.max(ms);
    }
    let next_track_id = (video_tracks.len() + audio_tracks.len() + 1) as u32;
    let use_v1 = max_dur_ms > u32::MAX as u64;

    let mut mvhd = Vec::with_capacity(108);
    if use_v1 {
        mvhd.extend_from_slice(&0u64.to_be_bytes());
        mvhd.extend_from_slice(&0u64.to_be_bytes());
        mvhd.extend_from_slice(&1000u32.to_be_bytes());
        mvhd.extend_from_slice(&max_dur_ms.to_be_bytes());
    } else {
        mvhd.extend_from_slice(&0u32.to_be_bytes());
        mvhd.extend_from_slice(&0u32.to_be_bytes());
        mvhd.extend_from_slice(&1000u32.to_be_bytes());
        mvhd.extend_from_slice(&(max_dur_ms as u32).to_be_bytes());
    }
    mvhd.extend_from_slice(&0x0001_0000u32.to_be_bytes());
    mvhd.extend_from_slice(&0x0100u16.to_be_bytes());
    mvhd.extend_from_slice(&[0u8; 10]);
    for &val in &[0x0001_0000u32, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000] {
        mvhd.extend_from_slice(&val.to_be_bytes());
    }
    mvhd.extend_from_slice(&[0u8; 24]);
    mvhd.extend_from_slice(&next_track_id.to_be_bytes());

    let mut body = mp4_full_box(b"mvhd", if use_v1 { 1 } else { 0 }, 0, &mvhd);
    let mut track_id = 1u32;
    for v in video_tracks {
        if !v.offsets.is_empty() {
            body.extend_from_slice(&build_video_trak(track_id, v));
            track_id += 1;
        }
    }
    for a in audio_tracks {
        if !a.chunks.is_empty() {
            body.extend_from_slice(&build_audio_trak(track_id, a));
            track_id += 1;
        }
    }
    mp4_box(b"moov", &body)
}

fn build_tkhd(track_id: u32, duration_ms: u64, width: u32, height: u32, is_audio: bool) -> Vec<u8> {
    let use_v1 = duration_ms > u32::MAX as u64;
    let mut p = Vec::with_capacity(92);
    if use_v1 {
        p.extend_from_slice(&0u64.to_be_bytes());
        p.extend_from_slice(&0u64.to_be_bytes());
        p.extend_from_slice(&track_id.to_be_bytes());
        p.extend_from_slice(&0u32.to_be_bytes());
        p.extend_from_slice(&duration_ms.to_be_bytes());
    } else {
        p.extend_from_slice(&0u32.to_be_bytes());
        p.extend_from_slice(&0u32.to_be_bytes());
        p.extend_from_slice(&track_id.to_be_bytes());
        p.extend_from_slice(&0u32.to_be_bytes());
        p.extend_from_slice(&(duration_ms as u32).to_be_bytes());
    }
    p.extend_from_slice(&[0u8; 8]);
    p.extend_from_slice(&0u16.to_be_bytes());
    p.extend_from_slice(&0u16.to_be_bytes());
    p.extend_from_slice(&(if is_audio { 0x0100u16 } else { 0u16 }).to_be_bytes());
    p.extend_from_slice(&0u16.to_be_bytes());
    for &val in &[0x0001_0000u32, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000] {
        p.extend_from_slice(&val.to_be_bytes());
    }
    p.extend_from_slice(&(width << 16).to_be_bytes());
    p.extend_from_slice(&(height << 16).to_be_bytes());
    mp4_full_box(b"tkhd", if use_v1 { 1 } else { 0 }, 0x000003, &p)
}

fn build_mdhd(timescale: u32, duration: u64) -> Vec<u8> {
    let use_v1 = duration > u32::MAX as u64;
    let mut p = Vec::with_capacity(32);
    if use_v1 {
        p.extend_from_slice(&0u64.to_be_bytes());
        p.extend_from_slice(&0u64.to_be_bytes());
        p.extend_from_slice(&timescale.to_be_bytes());
        p.extend_from_slice(&duration.to_be_bytes());
    } else {
        p.extend_from_slice(&0u32.to_be_bytes());
        p.extend_from_slice(&0u32.to_be_bytes());
        p.extend_from_slice(&timescale.to_be_bytes());
        p.extend_from_slice(&(duration as u32).to_be_bytes());
    }
    p.extend_from_slice(&0x55c4u16.to_be_bytes());
    p.extend_from_slice(&0u16.to_be_bytes());
    mp4_full_box(b"mdhd", if use_v1 { 1 } else { 0 }, 0, &p)
}

fn build_hdlr(handler: &[u8; 4], name: &str) -> Vec<u8> {
    let mut p = Vec::with_capacity(24 + name.len());
    p.extend_from_slice(&0u32.to_be_bytes());
    p.extend_from_slice(handler);
    p.extend_from_slice(&[0u8; 12]);
    p.extend_from_slice(name.as_bytes());
    p.push(0);
    mp4_full_box(b"hdlr", 0, 0, &p)
}

fn build_dinf() -> Vec<u8> {
    let url = mp4_full_box(b"url ", 0, 1, &[]);
    let mut dref = Vec::with_capacity(4 + url.len());
    dref.extend_from_slice(&1u32.to_be_bytes());
    dref.extend_from_slice(&url);
    mp4_box(b"dinf", &mp4_full_box(b"dref", 0, 0, &dref))
}

fn build_video_trak(track_id: u32, v: &Mp4VideoTrackSpec) -> Vec<u8> {
    let frame_count = v.offsets.len() as u32;
    let dur_ms = (frame_count as u64).saturating_mul(1000) / (v.fps.max(1) as u64);
    let mut jpeg_entry = Vec::with_capacity(78);
    jpeg_entry.extend_from_slice(&[0u8; 6]);
    jpeg_entry.extend_from_slice(&1u16.to_be_bytes());
    jpeg_entry.extend_from_slice(&[0u8; 16]);
    jpeg_entry.extend_from_slice(&(v.width as u16).to_be_bytes());
    jpeg_entry.extend_from_slice(&(v.height as u16).to_be_bytes());
    jpeg_entry.extend_from_slice(&0x0048_0000u32.to_be_bytes());
    jpeg_entry.extend_from_slice(&0x0048_0000u32.to_be_bytes());
    jpeg_entry.extend_from_slice(&0u32.to_be_bytes());
    jpeg_entry.extend_from_slice(&1u16.to_be_bytes());
    let mut cname = [0u8; 32];
    cname[0] = 4;
    cname[1..5].copy_from_slice(b"JPEG");
    jpeg_entry.extend_from_slice(&cname);
    jpeg_entry.extend_from_slice(&24u16.to_be_bytes());
    jpeg_entry.extend_from_slice(&0xffffu16.to_be_bytes());
    let stsd_entry = mp4_box(b"jpeg", &jpeg_entry);
    let mut stsd = Vec::with_capacity(4 + stsd_entry.len());
    stsd.extend_from_slice(&1u32.to_be_bytes());
    stsd.extend_from_slice(&stsd_entry);

    let mut stts = Vec::with_capacity(12);
    stts.extend_from_slice(&1u32.to_be_bytes());
    stts.extend_from_slice(&frame_count.to_be_bytes());
    stts.extend_from_slice(&1u32.to_be_bytes());

    let mut stsc = Vec::with_capacity(16);
    stsc.extend_from_slice(&1u32.to_be_bytes());
    stsc.extend_from_slice(&1u32.to_be_bytes());
    stsc.extend_from_slice(&1u32.to_be_bytes());
    stsc.extend_from_slice(&1u32.to_be_bytes());

    let mut stsz = Vec::with_capacity(8 + v.sizes.len() * 4);
    stsz.extend_from_slice(&0u32.to_be_bytes());
    stsz.extend_from_slice(&frame_count.to_be_bytes());
    for &sz in &v.sizes {
        stsz.extend_from_slice(&sz.to_be_bytes());
    }

    let mut co64 = Vec::with_capacity(4 + v.offsets.len() * 8);
    co64.extend_from_slice(&frame_count.to_be_bytes());
    for &off in &v.offsets {
        co64.extend_from_slice(&off.to_be_bytes());
    }

    let mut stbl = Vec::new();
    stbl.extend_from_slice(&mp4_full_box(b"stsd", 0, 0, &stsd));
    stbl.extend_from_slice(&mp4_full_box(b"stts", 0, 0, &stts));
    stbl.extend_from_slice(&mp4_full_box(b"stsc", 0, 0, &stsc));
    stbl.extend_from_slice(&mp4_full_box(b"stsz", 0, 0, &stsz));
    stbl.extend_from_slice(&mp4_full_box(b"co64", 0, 0, &co64));

    let mut minf = Vec::new();
    minf.extend_from_slice(&mp4_full_box(b"vmhd", 0, 1, &[0u8; 8]));
    minf.extend_from_slice(&build_dinf());
    minf.extend_from_slice(&mp4_box(b"stbl", &stbl));

    let mut mdia = Vec::new();
    mdia.extend_from_slice(&build_mdhd(v.fps.max(1), frame_count as u64));
    mdia.extend_from_slice(&build_hdlr(b"vide", &v.name));
    mdia.extend_from_slice(&mp4_box(b"minf", &minf));

    let mut trak = Vec::new();
    trak.extend_from_slice(&build_tkhd(track_id, dur_ms, v.width, v.height, false));
    trak.extend_from_slice(&mp4_box(b"mdia", &mdia));
    mp4_box(b"trak", &trak)
}

fn build_audio_trak(track_id: u32, a: &Mp4AudioTrackSpec) -> Vec<u8> {
    let sr = a.sample_rate.max(8000);
    let ch = a.channels.clamp(1, 2);
    let dur_ms = a.total_samples.saturating_mul(1000) / sr as u64;
    let mut sowt = Vec::with_capacity(28);
    sowt.extend_from_slice(&[0u8; 6]);
    sowt.extend_from_slice(&1u16.to_be_bytes());
    sowt.extend_from_slice(&[0u8; 8]);
    sowt.extend_from_slice(&ch.to_be_bytes());
    sowt.extend_from_slice(&16u16.to_be_bytes());
    sowt.extend_from_slice(&0u16.to_be_bytes());
    sowt.extend_from_slice(&0u16.to_be_bytes());
    sowt.extend_from_slice(&(sr << 16).to_be_bytes());
    let entry = mp4_box(b"sowt", &sowt);
    let mut stsd = Vec::with_capacity(4 + entry.len());
    stsd.extend_from_slice(&1u32.to_be_bytes());
    stsd.extend_from_slice(&entry);

    let mut stts = Vec::with_capacity(12);
    stts.extend_from_slice(&1u32.to_be_bytes());
    stts.extend_from_slice(&(a.total_samples as u32).to_be_bytes());
    stts.extend_from_slice(&1u32.to_be_bytes());

    let mut stsc_entries: Vec<(u32, u32)> = Vec::new();
    for (idx, &(_, frames)) in a.chunks.iter().enumerate() {
        let chunk_num = (idx + 1) as u32;
        if stsc_entries.last().map(|&(_, prev)| prev) != Some(frames) {
            stsc_entries.push((chunk_num, frames));
        }
    }
    let mut stsc = Vec::with_capacity(4 + stsc_entries.len() * 12);
    stsc.extend_from_slice(&(stsc_entries.len() as u32).to_be_bytes());
    for (first_chunk, samples_per_chunk) in stsc_entries {
        stsc.extend_from_slice(&first_chunk.to_be_bytes());
        stsc.extend_from_slice(&samples_per_chunk.to_be_bytes());
        stsc.extend_from_slice(&1u32.to_be_bytes());
    }

    let mut stsz = Vec::with_capacity(8);
    stsz.extend_from_slice(&((ch as u32) * 2).to_be_bytes());
    stsz.extend_from_slice(&(a.total_samples as u32).to_be_bytes());

    let mut co64 = Vec::with_capacity(4 + a.chunks.len() * 8);
    co64.extend_from_slice(&(a.chunks.len() as u32).to_be_bytes());
    for &(off, _) in &a.chunks {
        co64.extend_from_slice(&off.to_be_bytes());
    }

    let mut stbl = Vec::new();
    stbl.extend_from_slice(&mp4_full_box(b"stsd", 0, 0, &stsd));
    stbl.extend_from_slice(&mp4_full_box(b"stts", 0, 0, &stts));
    stbl.extend_from_slice(&mp4_full_box(b"stsc", 0, 0, &stsc));
    stbl.extend_from_slice(&mp4_full_box(b"stsz", 0, 0, &stsz));
    stbl.extend_from_slice(&mp4_full_box(b"co64", 0, 0, &co64));

    let mut minf = Vec::new();
    minf.extend_from_slice(&mp4_full_box(b"smhd", 0, 0, &[0u8; 4]));
    minf.extend_from_slice(&build_dinf());
    minf.extend_from_slice(&mp4_box(b"stbl", &stbl));

    let mut mdia = Vec::new();
    mdia.extend_from_slice(&build_mdhd(sr, a.total_samples));
    mdia.extend_from_slice(&build_hdlr(b"soun", &a.name));
    mdia.extend_from_slice(&mp4_box(b"minf", &minf));

    let mut trak = Vec::new();
    trak.extend_from_slice(&build_tkhd(track_id, dur_ms, 0, 0, true));
    trak.extend_from_slice(&mp4_box(b"mdia", &mdia));
    mp4_box(b"trak", &trak)
}
