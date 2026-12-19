//! 标准 ISO MP4 容器封装模块（avc1 H.264 视频 + mp4a/esds MPEG-1 Layer III 伴音）。
use std::fs::File;
use std::io::{BufWriter, Seek, SeekFrom, Write};

pub const AUDIO_SAMPLE_RATE: u32 = 48_000;
pub const AUDIO_CHANNELS: u16 = 2;
pub const AUDIO_BITRATE_KBPS: u32 = 128;
pub const MP3_SAMPLES_PER_FRAME: u32 = 1152;
pub const VIDEO_TIMESCALE: u32 = 90_000;

pub struct Mp4TrackTables<'a> {
    pub width: u32,
    pub height: u32,
    pub fps: u32,
    pub elapsed_ms: u64,
    pub sps: &'a [u8],
    pub pps: &'a [u8],
    pub video_offsets: &'a [u32],
    pub video_sizes: &'a [u32],
    pub video_timestamps_ms: &'a [u64],
    pub video_keyframes: &'a [u32],
    pub audio_offsets: &'a [u32],
    pub audio_sizes: &'a [u32],
    pub audio_total_samples: u64,
}

/// 写入 ISO MP4 的 ftyp 与 mdat 占位头，返回 mdat 长度字段偏移量。
pub fn write_mp4_header(bw: &mut BufWriter<File>) -> Result<u64, String> {
    let ftyp = make_box(b"ftyp", |buf| {
        buf.extend_from_slice(b"isom");
        buf.extend_from_slice(&0x0000_0200u32.to_be_bytes());
        buf.extend_from_slice(b"isomiso2avc1mp41");
    });
    bw.write_all(&ftyp)
        .map_err(|e| format!("写入文件头失败：{e}"))?;
    let mdat_size_pos = ftyp.len() as u64;
    bw.write_all(&0u32.to_be_bytes())
        .and_then(|_| bw.write_all(b"mdat"))
        .map_err(|e| format!("写入数据段头失败：{e}"))?;
    Ok(mdat_size_pos)
}

/// 回写 mdat 长度并追加完整的 moov 索引头。
pub fn write_mp4_moov(
    bw: &mut BufWriter<File>,
    mdat_size_pos: u64,
    t: &Mp4TrackTables<'_>,
) -> Result<(), String> {
    bw.flush().map_err(|e| format!("刷新视频数据失败：{e}"))?;
    let mdat_end = bw
        .stream_position()
        .map_err(|e| format!("读取文件尾位置失败：{e}"))?;
    let mdat_total = (mdat_end - mdat_size_pos).min(u32::MAX as u64) as u32;
    bw.seek(SeekFrom::Start(mdat_size_pos))
        .and_then(|_| bw.write_all(&mdat_total.to_be_bytes()))
        .and_then(|_| bw.seek(SeekFrom::Start(mdat_end)))
        .map_err(|e| format!("回写数据段长度失败：{e}"))?;

    let video_deltas = compute_video_deltas(t);
    let video_media_dur: u64 = video_deltas.iter().map(|&d| d as u64).sum();
    let video_dur_ms = video_media_dur * 1000 / (VIDEO_TIMESCALE as u64);
    let audio_dur_ms = t.audio_total_samples * 1000 / (AUDIO_SAMPLE_RATE as u64);
    let movie_dur_ms = video_dur_ms.max(audio_dur_ms).max(100) as u32;

    let moov = make_box(b"moov", |buf| {
        buf.extend_from_slice(&make_full_box(b"mvhd", 0, 0, |b| {
            b.extend_from_slice(&0u32.to_be_bytes());
            b.extend_from_slice(&0u32.to_be_bytes());
            b.extend_from_slice(&1000u32.to_be_bytes());
            b.extend_from_slice(&movie_dur_ms.to_be_bytes());
            b.extend_from_slice(&0x0001_0000u32.to_be_bytes());
            b.extend_from_slice(&0x0100u16.to_be_bytes());
            b.extend_from_slice(&[0u8; 10]);
            for &m in &[0x0001_0000u32, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000] {
                b.extend_from_slice(&m.to_be_bytes());
            }
            b.extend_from_slice(&[0u8; 24]);
            b.extend_from_slice(&3u32.to_be_bytes());
        }));
        if !t.video_offsets.is_empty() && !t.sps.is_empty() && !t.pps.is_empty() {
            buf.extend_from_slice(&build_video_trak(
                t,
                &video_deltas,
                video_media_dur.min(u32::MAX as u64) as u32,
                movie_dur_ms,
            ));
        }
        if !t.audio_offsets.is_empty() {
            buf.extend_from_slice(&build_audio_trak(t, movie_dur_ms));
        }
    });

    bw.write_all(&moov)
        .and_then(|_| bw.flush())
        .map_err(|e| format!("写入视频索引头失败：{e}"))
}

fn compute_video_deltas(t: &Mp4TrackTables<'_>) -> Vec<u32> {
    let n = t.video_offsets.len();
    if n == 0 {
        return Vec::new();
    }
    let default_delta = (VIDEO_TIMESCALE / t.fps.max(1)).max(900);
    if n == 1 {
        let single_ms = t.elapsed_ms.max(100);
        return vec![
            ((single_ms * (VIDEO_TIMESCALE as u64)) / 1000).clamp(900, u32::MAX as u64) as u32,
        ];
    }
    let mut deltas = Vec::with_capacity(n);
    for i in 0..n - 1 {
        let dt_ms = t.video_timestamps_ms[i + 1]
            .saturating_sub(t.video_timestamps_ms[i])
            .clamp(16, 5000);
        deltas.push(((dt_ms * (VIDEO_TIMESCALE as u64)) / 1000) as u32);
    }
    let tail_ms = t
        .elapsed_ms
        .saturating_sub(*t.video_timestamps_ms.last().unwrap_or(&0))
        .clamp(16, 1000);
    let last_delta = if tail_ms > 20 {
        ((tail_ms * (VIDEO_TIMESCALE as u64)) / 1000) as u32
    } else {
        deltas.last().copied().unwrap_or(default_delta)
    };
    deltas.push(last_delta.max(900));
    deltas
}

fn build_video_trak(
    t: &Mp4TrackTables<'_>,
    deltas: &[u32],
    media_dur: u32,
    movie_dur_ms: u32,
) -> Vec<u8> {
    let mut stts_runs: Vec<(u32, u32)> = Vec::new();
    for &d in deltas {
        if let Some(last) = stts_runs.last_mut()
            && last.1 == d
        {
            last.0 += 1;
            continue;
        }
        stts_runs.push((1, d));
    }
    make_box(b"trak", |buf| {
        buf.extend_from_slice(&make_tkhd(1, movie_dur_ms, 0, t.width, t.height));
        buf.extend_from_slice(&make_box(b"mdia", |b| {
            b.extend_from_slice(&make_mdhd(VIDEO_TIMESCALE, media_dur));
            b.extend_from_slice(&make_hdlr(b"vide", b"VideoHandler\0"));
            b.extend_from_slice(&make_box(b"minf", |minf| {
                minf.extend_from_slice(&make_full_box(b"vmhd", 0, 1, |v| {
                    v.extend_from_slice(&[0u8; 8]);
                }));
                minf.extend_from_slice(&make_dinf());
                minf.extend_from_slice(&make_box(b"stbl", |stbl| {
                    let profile = *t.sps.get(1).unwrap_or(&0x42);
                    let avcc = make_box(b"avcC", |c| {
                        c.push(1);
                        c.push(profile);
                        c.push(*t.sps.get(2).unwrap_or(&0x00));
                        c.push(*t.sps.get(3).unwrap_or(&0x1F));
                        c.push(0xFF);
                        c.push(0xE1);
                        c.extend_from_slice(&(t.sps.len() as u16).to_be_bytes());
                        c.extend_from_slice(t.sps);
                        c.push(1);
                        c.extend_from_slice(&(t.pps.len() as u16).to_be_bytes());
                        c.extend_from_slice(t.pps);
                        if !matches!(profile, 66 | 77 | 88) {
                            c.extend_from_slice(&[0xFD, 0xF8, 0xF8, 0x00]);
                        }
                    });
                    let avc1 = make_box(b"avc1", |a| {
                        a.extend_from_slice(&[0u8; 6]);
                        a.extend_from_slice(&1u16.to_be_bytes());
                        a.extend_from_slice(&[0u8; 16]);
                        a.extend_from_slice(&(t.width as u16).to_be_bytes());
                        a.extend_from_slice(&(t.height as u16).to_be_bytes());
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
                        s.extend_from_slice(&(stts_runs.len() as u32).to_be_bytes());
                        for &(count, delta) in &stts_runs {
                            s.extend_from_slice(&count.to_be_bytes());
                            s.extend_from_slice(&delta.to_be_bytes());
                        }
                    }));
                    if !t.video_keyframes.is_empty() {
                        stbl.extend_from_slice(&make_full_box(b"stss", 0, 0, |s| {
                            s.extend_from_slice(&(t.video_keyframes.len() as u32).to_be_bytes());
                            for &k in t.video_keyframes {
                                s.extend_from_slice(&k.to_be_bytes());
                            }
                        }));
                    }
                    append_sample_tables(stbl, t.video_sizes, t.video_offsets);
                }));
            }));
        }));
    })
}

fn build_audio_trak(t: &Mp4TrackTables<'_>, movie_dur_ms: u32) -> Vec<u8> {
    let frame_count = t.audio_offsets.len() as u32;
    let media_dur = frame_count.saturating_mul(MP3_SAMPLES_PER_FRAME);
    let bitrate_bps = AUDIO_BITRATE_KBPS * 1000;
    make_box(b"trak", |buf| {
        buf.extend_from_slice(&make_tkhd(2, movie_dur_ms, 0x0100, 0, 0));
        buf.extend_from_slice(&make_box(b"mdia", |b| {
            b.extend_from_slice(&make_mdhd(AUDIO_SAMPLE_RATE, media_dur));
            b.extend_from_slice(&make_hdlr(b"soun", b"SoundHandler\0"));
            b.extend_from_slice(&make_box(b"minf", |minf| {
                minf.extend_from_slice(&make_full_box(b"smhd", 0, 0, |v| {
                    v.extend_from_slice(&[0u8; 4]);
                }));
                minf.extend_from_slice(&make_dinf());
                minf.extend_from_slice(&make_box(b"stbl", |stbl| {
                    let esds = make_full_box(b"esds", 0, 0, |e| {
                        e.extend_from_slice(&[0x03, 21, 0x00, 0x02, 0x00]);
                        e.extend_from_slice(&[0x04, 13, 0x6B, 0x15, 0x00, 0x06, 0x00]);
                        e.extend_from_slice(&bitrate_bps.to_be_bytes());
                        e.extend_from_slice(&bitrate_bps.to_be_bytes());
                        e.extend_from_slice(&[0x06, 0x01, 0x02]);
                    });
                    let mp4a = make_box(b"mp4a", |a| {
                        a.extend_from_slice(&[0u8; 6]);
                        a.extend_from_slice(&1u16.to_be_bytes());
                        a.extend_from_slice(&[0u8; 8]);
                        a.extend_from_slice(&AUDIO_CHANNELS.to_be_bytes());
                        a.extend_from_slice(&16u16.to_be_bytes());
                        a.extend_from_slice(&0u32.to_be_bytes());
                        a.extend_from_slice(&(AUDIO_SAMPLE_RATE << 16).to_be_bytes());
                        a.extend_from_slice(&esds);
                    });
                    stbl.extend_from_slice(&make_full_box(b"stsd", 0, 0, |s| {
                        s.extend_from_slice(&1u32.to_be_bytes());
                        s.extend_from_slice(&mp4a);
                    }));
                    stbl.extend_from_slice(&make_full_box(b"stts", 0, 0, |s| {
                        s.extend_from_slice(&1u32.to_be_bytes());
                        s.extend_from_slice(&frame_count.to_be_bytes());
                        s.extend_from_slice(&MP3_SAMPLES_PER_FRAME.to_be_bytes());
                    }));
                    append_sample_tables(stbl, t.audio_sizes, t.audio_offsets);
                }));
            }));
        }));
    })
}

fn append_sample_tables(stbl: &mut Vec<u8>, sizes: &[u32], offsets: &[u32]) {
    stbl.extend_from_slice(&make_full_box(b"stsc", 0, 0, |s| {
        s.extend_from_slice(&1u32.to_be_bytes());
        s.extend_from_slice(&1u32.to_be_bytes());
        s.extend_from_slice(&1u32.to_be_bytes());
        s.extend_from_slice(&1u32.to_be_bytes());
    }));
    stbl.extend_from_slice(&make_full_box(b"stsz", 0, 0, |s| {
        s.extend_from_slice(&0u32.to_be_bytes());
        s.extend_from_slice(&(sizes.len() as u32).to_be_bytes());
        for &sz in sizes {
            s.extend_from_slice(&sz.to_be_bytes());
        }
    }));
    stbl.extend_from_slice(&make_full_box(b"stco", 0, 0, |s| {
        s.extend_from_slice(&(offsets.len() as u32).to_be_bytes());
        for &off in offsets {
            s.extend_from_slice(&off.to_be_bytes());
        }
    }));
}

fn make_tkhd(track_id: u32, movie_dur_ms: u32, volume: u16, width: u32, height: u32) -> Vec<u8> {
    make_full_box(b"tkhd", 0, 3, |b| {
        b.extend_from_slice(&0u32.to_be_bytes());
        b.extend_from_slice(&0u32.to_be_bytes());
        b.extend_from_slice(&track_id.to_be_bytes());
        b.extend_from_slice(&0u32.to_be_bytes());
        b.extend_from_slice(&movie_dur_ms.to_be_bytes());
        b.extend_from_slice(&[0u8; 8]);
        b.extend_from_slice(&0u16.to_be_bytes());
        b.extend_from_slice(&0u16.to_be_bytes());
        b.extend_from_slice(&volume.to_be_bytes());
        b.extend_from_slice(&0u16.to_be_bytes());
        for &m in &[0x0001_0000u32, 0, 0, 0, 0x0001_0000, 0, 0, 0, 0x4000_0000] {
            b.extend_from_slice(&m.to_be_bytes());
        }
        b.extend_from_slice(&(width << 16).to_be_bytes());
        b.extend_from_slice(&(height << 16).to_be_bytes());
    })
}

fn make_mdhd(timescale: u32, media_dur: u32) -> Vec<u8> {
    make_full_box(b"mdhd", 0, 0, |m| {
        m.extend_from_slice(&0u32.to_be_bytes());
        m.extend_from_slice(&0u32.to_be_bytes());
        m.extend_from_slice(&timescale.to_be_bytes());
        m.extend_from_slice(&media_dur.to_be_bytes());
        m.extend_from_slice(&0x55C4u16.to_be_bytes());
        m.extend_from_slice(&0u16.to_be_bytes());
    })
}

fn make_hdlr(handler: &[u8; 4], name: &[u8]) -> Vec<u8> {
    make_full_box(b"hdlr", 0, 0, |h| {
        h.extend_from_slice(&0u32.to_be_bytes());
        h.extend_from_slice(handler);
        h.extend_from_slice(&[0u8; 12]);
        h.extend_from_slice(name);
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
