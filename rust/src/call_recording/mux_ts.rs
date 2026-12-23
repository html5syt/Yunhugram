//! 标准 188 字节 MPEG-TS 容器封装器，支持动态 PMT 轨道增删：
//! 当多轨录制中某条视频或音频轨道动态开启或关闭时，递增 `pmt_version` 并重新下发 PAT + 新 PMT，
//! 播放器与解码器按 90kHz PTS 精准切换活跃轨道，无需用占位帧浪费空间。
use std::{
    collections::HashMap,
    fs::File,
    io::{BufWriter, Write},
    path::Path,
};

const PAT_PID: u16 = 0x0000;
const PMT_PID: u16 = 0x1000;
const PCR_PID: u16 = 0x0100;

/// MPEG-TS 流类型常量（私有/标准映射：JPEG/MJPEG 视频流、LPCM 音频流）。
pub const TS_STREAM_MJPEG: u8 = 0x06;
pub const TS_STREAM_LPCM: u8 = 0x83;
pub const TS_STREAM_H264: u8 = 0x1b;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct TsElementaryStream {
    pub pid: u16,
    pub stream_type: u8,
    pub stream_id: u8,
    pub descriptor_tag: [u8; 4],
}

pub struct DynamicMpegTsWriter {
    writer: BufWriter<File>,
    cc: HashMap<u16, u8>,
    active_streams: Vec<TsElementaryStream>,
    pmt_version: u8,
    packet_counter: u64,
}

impl DynamicMpegTsWriter {
    pub fn create(path: &Path) -> Result<Self, String> {
        let f = File::create(path).map_err(|e| format!("无法创建 MPEG-TS 文件：{e}"))?;
        Ok(Self {
            writer: BufWriter::new(f),
            cc: HashMap::new(),
            active_streams: Vec::new(),
            pmt_version: 0,
            packet_counter: 0,
        })
    }

    /// 动态更新当前活跃轨道集合；若轨道集合发生变化，立即递增 PMT 版本号并重发 PAT + PMT。
    pub fn set_active_streams(&mut self, streams: Vec<TsElementaryStream>) -> Result<(), String> {
        if self.active_streams == streams && self.packet_counter > 0 {
            return Ok(());
        }
        self.active_streams = streams;
        self.pmt_version = (self.pmt_version + 1) & 0x1f;
        self.emit_pat()?;
        self.emit_pmt()?;
        Ok(())
    }

    pub fn push_pes(
        &mut self,
        pid: u16,
        stream_id: u8,
        pts_ms: u64,
        payload: &[u8],
    ) -> Result<(), String> {
        if payload.is_empty() {
            return Ok(());
        }
        if self.packet_counter.is_multiple_of(200) {
            self.emit_pat()?;
            self.emit_pmt()?;
        }
        let pts_90k = pts_ms.saturating_mul(90);
        let mut pes = Vec::with_capacity(14 + payload.len());
        pes.extend_from_slice(&[0x00, 0x00, 0x01, stream_id]);
        let pes_len = payload.len() + 8;
        let len_u16 = if pes_len <= 0xffff { pes_len as u16 } else { 0 };
        pes.extend_from_slice(&len_u16.to_be_bytes());
        pes.push(0x80); // '10' marker
        pes.push(0x80); // PTS present
        pes.push(0x05); // PTS length
        encode_pts(&mut pes, pts_90k);
        pes.extend_from_slice(payload);

        self.write_ts_packets(pid, &pes, Some(pts_90k))
    }

    pub fn finalize(mut self) -> Result<(), String> {
        self.writer
            .flush()
            .map_err(|e| format!("保存 MPEG-TS 文件失败：{e}"))
    }

    fn next_cc(&mut self, pid: u16) -> u8 {
        let entry = self.cc.entry(pid).or_insert(0);
        let cur = *entry;
        *entry = (*entry + 1) & 0x0f;
        cur
    }

    fn emit_pat(&mut self) -> Result<(), String> {
        let mut sec = Vec::with_capacity(17);
        sec.push(0x00); // pointer_field
        let sec_start = sec.len();
        sec.push(0x00); // table_id = PAT
        let sec_len = 13u16; // 5 + 4 + 4(CRC)
        sec.push(0xb0 | ((sec_len >> 8) as u8 & 0x0f));
        sec.push((sec_len & 0xff) as u8);
        sec.extend_from_slice(&1u16.to_be_bytes()); // transport_stream_id
        sec.push(0xc1 | ((self.pmt_version & 0x1f) << 1));
        sec.push(0x00); // section_number
        sec.push(0x00); // last_section_number
        sec.extend_from_slice(&1u16.to_be_bytes()); // program_number = 1
        sec.push(0xe0 | ((PMT_PID >> 8) as u8 & 0x1f));
        sec.push((PMT_PID & 0xff) as u8);
        let crc = mpeg_crc32(&sec[sec_start..]);
        sec.extend_from_slice(&crc.to_be_bytes());
        self.write_psi_packet(PAT_PID, &sec)
    }

    fn emit_pmt(&mut self) -> Result<(), String> {
        let mut es_bytes = Vec::new();
        for s in &self.active_streams {
            es_bytes.push(s.stream_type);
            es_bytes.push(0xe0 | ((s.pid >> 8) as u8 & 0x1f));
            es_bytes.push((s.pid & 0xff) as u8);
            // Registration descriptor (0x05, len=4, FourCC)
            es_bytes.push(0xf0);
            es_bytes.push(6);
            es_bytes.push(0x05);
            es_bytes.push(4);
            es_bytes.extend_from_slice(&s.descriptor_tag);
        }
        let pcr_pid = self
            .active_streams
            .first()
            .map(|s| s.pid)
            .unwrap_or(PCR_PID);

        let mut sec = Vec::with_capacity(20 + es_bytes.len());
        sec.push(0x00); // pointer_field
        let sec_start = sec.len();
        sec.push(0x02); // table_id = PMT
        let sec_len = (9 + es_bytes.len() + 4) as u16;
        sec.push(0xb0 | ((sec_len >> 8) as u8 & 0x0f));
        sec.push((sec_len & 0xff) as u8);
        sec.extend_from_slice(&1u16.to_be_bytes()); // program_number = 1
        sec.push(0xc1 | ((self.pmt_version & 0x1f) << 1));
        sec.push(0x00);
        sec.push(0x00);
        sec.push(0xe0 | ((pcr_pid >> 8) as u8 & 0x1f));
        sec.push((pcr_pid & 0xff) as u8);
        sec.extend_from_slice(&[0xf0, 0x00]); // program_info_length = 0
        sec.extend_from_slice(&es_bytes);
        let crc = mpeg_crc32(&sec[sec_start..]);
        sec.extend_from_slice(&crc.to_be_bytes());
        self.write_psi_packet(PMT_PID, &sec)
    }

    fn write_psi_packet(&mut self, pid: u16, section: &[u8]) -> Result<(), String> {
        let mut pkt = [0xffu8; 188];
        pkt[0] = 0x47;
        pkt[1] = 0x40 | ((pid >> 8) as u8 & 0x1f);
        pkt[2] = (pid & 0xff) as u8;
        pkt[3] = 0x10 | self.next_cc(pid);
        let n = section.len().min(184);
        pkt[4..4 + n].copy_from_slice(&section[..n]);
        self.packet_counter += 1;
        self.writer
            .write_all(&pkt)
            .map_err(|e| format!("写入 MPEG-TS PSI 包失败：{e}"))
    }

    fn write_ts_packets(
        &mut self,
        pid: u16,
        data: &[u8],
        pcr_90k: Option<u64>,
    ) -> Result<(), String> {
        let mut offset = 0usize;
        let mut first = true;
        while offset < data.len() {
            let mut pkt = [0xffu8; 188];
            pkt[0] = 0x47;
            pkt[1] = (if first { 0x40 } else { 0x00 }) | ((pid >> 8) as u8 & 0x1f);
            pkt[2] = (pid & 0xff) as u8;
            let cc = self.next_cc(pid);
            let remain = data.len() - offset;

            let write_pcr = first && pcr_90k.is_some();
            if write_pcr {
                let pcr = pcr_90k.unwrap();
                let max_payload = 188 - 4 - 8; // 8 bytes adaptation (1 len + 1 flags + 6 pcr)
                let take = remain.min(max_payload);
                let stuff = max_payload - take;
                pkt[3] = 0x30 | cc;
                pkt[4] = (7 + stuff) as u8;
                pkt[5] = 0x10; // PCR flag
                encode_pcr(&mut pkt[6..12], pcr);
                let payload_pos = 12 + stuff;
                pkt[payload_pos..payload_pos + take].copy_from_slice(&data[offset..offset + take]);
                offset += take;
            } else if remain < 184 {
                let stuff = 184 - remain;
                pkt[3] = 0x30 | cc;
                pkt[4] = (stuff - 1) as u8;
                if stuff >= 2 {
                    pkt[5] = 0x00;
                }
                pkt[4 + stuff..188].copy_from_slice(&data[offset..offset + remain]);
                offset += remain;
            } else {
                pkt[3] = 0x10 | cc;
                pkt[4..188].copy_from_slice(&data[offset..offset + 184]);
                offset += 184;
            }

            first = false;
            self.packet_counter += 1;
            self.writer
                .write_all(&pkt)
                .map_err(|e| format!("写入 MPEG-TS 包失败：{e}"))?;
        }
        Ok(())
    }
}

fn encode_pts(out: &mut Vec<u8>, pts: u64) {
    let p = pts & 0x1_ffff_ffff;
    out.push(0x21 | (((p >> 30) & 0x07) as u8) << 1);
    out.push(((p >> 22) & 0xff) as u8);
    out.push(0x01 | (((p >> 15) & 0x7f) as u8) << 1);
    out.push(((p >> 7) & 0xff) as u8);
    out.push(0x01 | ((p & 0x7f) as u8) << 1);
}

fn encode_pcr(dst: &mut [u8], base_90k: u64) {
    let b = base_90k & 0x1_ffff_ffff;
    dst[0] = ((b >> 25) & 0xff) as u8;
    dst[1] = ((b >> 17) & 0xff) as u8;
    dst[2] = ((b >> 9) & 0xff) as u8;
    dst[3] = ((b >> 1) & 0xff) as u8;
    dst[4] = (((b & 1) as u8) << 7) | 0x7e;
    dst[5] = 0x00;
}

fn mpeg_crc32(data: &[u8]) -> u32 {
    let mut crc = 0xffff_ffffu32;
    for &byte in data {
        crc ^= (byte as u32) << 24;
        for _ in 0..8 {
            if (crc & 0x8000_0000) != 0 {
                crc = (crc << 1) ^ 0x04c1_1db7;
            } else {
                crc <<= 1;
            }
        }
    }
    crc
}
