//! 标准 Matroska (MKV) 多轨容器封装器（EBML + Segment + Tracks + 按时间码交织的 SimpleBlock Cluster）。
//! 支持任意数量 MJPEG 视频轨（`V_MJPEG`）与 48kHz 16 位 PCM 音轨（`A_PCM/INT/LIT`），时间码精度 1ms。
use std::{
    fs::File,
    io::{BufWriter, Write},
    path::Path,
};

pub struct MkvTrackDef {
    pub number: u64,
    pub name: String,
    pub is_video: bool,
    pub width: u32,
    pub height: u32,
    pub sample_rate: u32,
    pub channels: u16,
}

pub struct MkvBlock {
    pub track_number: u64,
    pub pts_ms: u64,
    pub keyframe: bool,
    pub data: Vec<u8>,
}

pub struct MkvWriter {
    writer: BufWriter<File>,
    current_cluster_ts: Option<u64>,
    current_cluster_buf: Vec<u8>,
}

impl MkvWriter {
    pub fn create(path: &Path, duration_ms: u64, tracks: &[MkvTrackDef]) -> Result<Self, String> {
        let f = File::create(path).map_err(|e| format!("无法创建 MKV 文件：{e}"))?;
        let mut writer = BufWriter::new(f);

        // 1. EBML Header
        let mut ebml_body = Vec::new();
        write_uint_el(&mut ebml_body, &[0x42, 0x86], 1); // EBMLVersion
        write_uint_el(&mut ebml_body, &[0x42, 0xf7], 1); // EBMLReadVersion
        write_uint_el(&mut ebml_body, &[0x42, 0xf2], 4); // EBMLMaxIDLength
        write_uint_el(&mut ebml_body, &[0x42, 0xf3], 8); // EBMLMaxSizeLength
        write_str_el(&mut ebml_body, &[0x42, 0x82], "matroska");
        write_uint_el(&mut ebml_body, &[0x42, 0x87], 4); // DocTypeVersion
        write_uint_el(&mut ebml_body, &[0x42, 0x85], 2); // DocTypeReadVersion
        write_element(&mut writer, &[0x1a, 0x45, 0xdf, 0xa3], &ebml_body)?;

        // 2. Segment (streaming unknown size: 0x01ffffffffffffff)
        writer
            .write_all(&[
                0x18, 0x53, 0x80, 0x67, 0x01, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff,
            ])
            .map_err(|e| format!("写入 MKV Segment 头失败：{e}"))?;

        // 3. Segment Info
        let mut info = Vec::new();
        write_uint_el(&mut info, &[0x2a, 0xd7, 0xb1], 1_000_000); // TimestampScale = 1ms
        write_f64_el(&mut info, &[0x44, 0x89], duration_ms.max(100) as f64);
        write_str_el(&mut info, &[0x4d, 0x80], "Yunhugram");
        write_str_el(&mut info, &[0x57, 0x41], "Yunhugram Recorder");
        write_element(&mut writer, &[0x15, 0x49, 0xa9, 0x66], &info)?;

        // 4. Tracks
        let mut tracks_body = Vec::new();
        for t in tracks {
            let mut entry = Vec::new();
            write_uint_el(&mut entry, &[0xd7], t.number);
            write_uint_el(&mut entry, &[0x73, 0xc5], t.number);
            write_uint_el(&mut entry, &[0x83], if t.is_video { 1 } else { 2 });
            write_str_el(&mut entry, &[0x53, 0x6e], &t.name);
            if t.is_video {
                write_str_el(&mut entry, &[0x86], "V_MJPEG");
                let mut vinfo = Vec::new();
                write_uint_el(&mut vinfo, &[0xb0], t.width.max(16) as u64);
                write_uint_el(&mut vinfo, &[0xba], t.height.max(16) as u64);
                push_element(&mut entry, &[0xe0], &vinfo);
            } else {
                write_str_el(&mut entry, &[0x86], "A_PCM/INT/LIT");
                let mut ainfo = Vec::new();
                write_f64_el(&mut ainfo, &[0xb5], t.sample_rate.max(8000) as f64);
                write_uint_el(&mut ainfo, &[0x9f], t.channels.clamp(1, 2) as u64);
                write_uint_el(&mut ainfo, &[0x62, 0x64], 16);
                push_element(&mut entry, &[0xe1], &ainfo);
            }
            push_element(&mut tracks_body, &[0xae], &entry);
        }
        write_element(&mut writer, &[0x16, 0x54, 0xae, 0x6b], &tracks_body)?;

        Ok(Self {
            writer,
            current_cluster_ts: None,
            current_cluster_buf: Vec::new(),
        })
    }

    pub fn push_block(&mut self, block: &MkvBlock) -> Result<(), String> {
        let cluster_ts = match self.current_cluster_ts {
            Some(ts) if block.pts_ms >= ts && block.pts_ms - ts < 5000 => ts,
            Some(_) => {
                self.flush_cluster()?;
                self.current_cluster_ts = Some(block.pts_ms);
                write_uint_el(&mut self.current_cluster_buf, &[0xe7], block.pts_ms);
                block.pts_ms
            }
            None => {
                self.current_cluster_ts = Some(block.pts_ms);
                write_uint_el(&mut self.current_cluster_buf, &[0xe7], block.pts_ms);
                block.pts_ms
            }
        };
        let rel_ts = (block.pts_ms.saturating_sub(cluster_ts)).min(i16::MAX as u64) as i16;
        let mut sb = Vec::with_capacity(4 + block.data.len());
        encode_vint(&mut sb, block.track_number);
        sb.extend_from_slice(&rel_ts.to_be_bytes());
        sb.push(if block.keyframe { 0x80 } else { 0x00 });
        sb.extend_from_slice(&block.data);
        push_element(&mut self.current_cluster_buf, &[0xa3], &sb);
        Ok(())
    }

    fn flush_cluster(&mut self) -> Result<(), String> {
        if self.current_cluster_buf.is_empty() {
            return Ok(());
        }
        write_element(
            &mut self.writer,
            &[0x1f, 0x43, 0xb6, 0x75],
            &self.current_cluster_buf,
        )?;
        self.current_cluster_buf.clear();
        Ok(())
    }

    pub fn finalize(mut self) -> Result<(), String> {
        self.flush_cluster()?;
        self.writer
            .flush()
            .map_err(|e| format!("保存 MKV 文件失败：{e}"))
    }
}

fn encode_vint(out: &mut Vec<u8>, value: u64) {
    if value < 0x7f {
        out.push((value as u8) | 0x80);
    } else if value < 0x3fff {
        out.push(((value >> 8) as u8) | 0x40);
        out.push((value & 0xff) as u8);
    } else if value < 0x1f_ffff {
        out.push(((value >> 16) as u8) | 0x20);
        out.push(((value >> 8) & 0xff) as u8);
        out.push((value & 0xff) as u8);
    } else if value < 0x0fff_ffff {
        out.push(((value >> 24) as u8) | 0x10);
        out.push(((value >> 16) & 0xff) as u8);
        out.push(((value >> 8) & 0xff) as u8);
        out.push((value & 0xff) as u8);
    } else {
        out.push(0x01);
        for shift in (0..7).rev() {
            out.push(((value >> (shift * 8)) & 0xff) as u8);
        }
    }
}

fn push_element(out: &mut Vec<u8>, id: &[u8], body: &[u8]) {
    out.extend_from_slice(id);
    encode_vint(out, body.len() as u64);
    out.extend_from_slice(body);
}

fn write_element(w: &mut BufWriter<File>, id: &[u8], body: &[u8]) -> Result<(), String> {
    let mut hdr = Vec::with_capacity(12);
    hdr.extend_from_slice(id);
    encode_vint(&mut hdr, body.len() as u64);
    w.write_all(&hdr)
        .and_then(|_| w.write_all(body))
        .map_err(|e| format!("写入 MKV 数据块失败：{e}"))
}

fn write_uint_el(out: &mut Vec<u8>, id: &[u8], val: u64) {
    let bytes = val.to_be_bytes();
    let start = bytes.iter().position(|&b| b != 0).unwrap_or(7);
    push_element(out, id, &bytes[start..]);
}

fn write_f64_el(out: &mut Vec<u8>, id: &[u8], val: f64) {
    push_element(out, id, &val.to_be_bytes());
}

fn write_str_el(out: &mut Vec<u8>, id: &[u8], text: &str) {
    push_element(out, id, text.as_bytes());
}
