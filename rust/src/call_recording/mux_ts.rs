//! 标准 188 字节 MPEG-TS 容器封装器（ISO/IEC 13818-1）：
//! - 视频支持标准 MPEG-1 Video (0x01) 与 H.264 Annex-B (0x1b)，杜绝非标准私有流导致播放器崩溃；
//! - 音频采用标准 Blu-ray HDMV LPCM (0x80，含 4 字节 HDMV 头与大端 16-bit 48kHz 立体声 PCM)，
//!   并按 5ms（240 采样帧 / 960 字节）精确切片封包，杜绝 PES 长度溢出与声道解析异常；
//! - 仅在主视频 PCR PID 上输出单调递增 PCR，按固定周期重发 PAT + PMT，支持动态增删轨道。
use std::{
    collections::HashMap,
    fs::File,
    io::{BufWriter, Write},
    path::Path,
};

const PAT_PID: u16 = 0x0000;
const PMT_PID: u16 = 0x1000;
const DEFAULT_PCR_PID: u16 = 0x0101;

/// 标准 MPEG-TS 流类型常量
pub const TS_STREAM_MPEG1_VIDEO: u8 = 0x01;
pub const TS_STREAM_H264: u8 = 0x1b;
pub const TS_STREAM_HDMV_LPCM: u8 = 0x80;

/// 48kHz 立体声 16-bit 5ms 标准 HDMV LPCM 单元（240 帧 = 480 i16 = 960 字节）
const HDMV_UNIT_SAMPLES_PER_CH: usize = 240;
const HDMV_UNIT_I16_LEN: usize = HDMV_UNIT_SAMPLES_PER_CH * 2;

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
    pcr_pid: u16,
    pmt_version: u8,
    packet_counter: u64,
    last_psi_pts_ms: Option<u64>,
}

impl DynamicMpegTsWriter {
    pub fn create(path: &Path) -> Result<Self, String> {
        let f = File::create(path).map_err(|e| format!("无法创建 MPEG-TS 文件：{e}"))?;
        Ok(Self {
            writer: BufWriter::new(f),
            cc: HashMap::new(),
            active_streams: Vec::new(),
            pcr_pid: DEFAULT_PCR_PID,
            pmt_version: 0,
            packet_counter: 0,
            last_psi_pts_ms: None,
        })
    }

    /// 动态更新当前活跃轨道集合；若轨道集合发生变化，立即递增 PMT 版本号并重发 PAT + PMT。
    pub fn set_active_streams(&mut self, streams: Vec<TsElementaryStream>) -> Result<(), String> {
        if self.active_streams == streams && self.packet_counter > 0 {
            return Ok(());
        }
        self.pcr_pid = streams
            .iter()
            .find(|s| s.stream_type == TS_STREAM_MPEG1_VIDEO || s.stream_type == TS_STREAM_H264)
            .or_else(|| streams.first())
            .map(|s| s.pid)
            .unwrap_or(DEFAULT_PCR_PID);
        self.active_streams = streams;
        self.pmt_version = (self.pmt_version + 1) & 0x1f;
        self.emit_pat()?;
        self.emit_pmt()?;
        self.last_psi_pts_ms = None;
        Ok(())
    }

    /// 推送视频 PES（MPEG-1 或 H.264），仅在主 PCR PID 上携带 PCR。
    pub fn push_video_pes(
        &mut self,
        pid: u16,
        stream_id: u8,
        pts_ms: u64,
        payload: &[u8],
    ) -> Result<(), String> {
        if payload.is_empty() {
            return Ok(());
        }
        let need_psi = match self.last_psi_pts_ms {
            None => true,
            Some(prev) => pts_ms.saturating_sub(prev) >= 400,
        };
        if need_psi {
            self.emit_pat()?;
            self.emit_pmt()?;
            self.last_psi_pts_ms = Some(pts_ms);
        }
        let pts_90k = pts_ms.saturating_mul(90);
        let mut pes = Vec::with_capacity(14 + payload.len());
        pes.extend_from_slice(&[0x00, 0x00, 0x01, stream_id]);
        let pes_len = payload.len() + 8;
        // ISO/IEC 13818-1 允许视频基本流 (0xE0..0xEF) 超过 65535 字节时使用 0 表示不定长
        let len_u16 = if pes_len <= 0xffff { pes_len as u16 } else { 0 };
        pes.extend_from_slice(&len_u16.to_be_bytes());
        pes.push(0x80); // '10' marker
        pes.push(0x80); // PTS present
        pes.push(0x05); // PTS length
        encode_pts(&mut pes, pts_90k);
        pes.extend_from_slice(payload);

        let pcr = (pid == self.pcr_pid).then_some(pts_90k);
        self.write_ts_packets(pid, &pes, pcr)
    }

    /// 将 48kHz 立体声 16-bit PCM 按标准 5ms Blu-ray HDMV LPCM 单元封装写入 MPEG-TS。
    pub fn push_hdmv_lpcm(
        &mut self,
        pid: u16,
        pts_ms: u64,
        pcm_stereo_48k: &[i16],
    ) -> Result<(), String> {
        if pcm_stereo_48k.is_empty() {
            return Ok(());
        }
        let base_pts_90k = pts_ms.saturating_mul(90);
        let mut sample_offset_ch = 0u64;
        for chunk in pcm_stereo_48k.chunks(HDMV_UNIT_I16_LEN) {
            let frames_ch = (chunk.len() / 2) as u64;
            if frames_ch == 0 {
                continue;
            }
            let pcm_bytes_len = (frames_ch as usize) * 4;
            let pts_90k = base_pts_90k + (sample_offset_ch * 90_000) / 48_000;
            sample_offset_ch += frames_ch;

            let payload_len = 4 + pcm_bytes_len;
            let pes_len = (payload_len + 8) as u16;
            let mut pes = Vec::with_capacity(6 + pes_len as usize);
            pes.extend_from_slice(&[0x00, 0x00, 0x01, 0xbd]); // private_stream_1
            pes.extend_from_slice(&pes_len.to_be_bytes());
            pes.push(0x84); // '10' + data_alignment_indicator
            pes.push(0x80); // PTS present
            pes.push(0x05); // PTS length
            encode_pts(&mut pes, pts_90k);

            // 4 字节标准 Blu-ray HDMV LPCM 头：
            // [0..2] payload_size (BE), [2] channel_layout=3(stereo)<<4 | rate=1(48kHz), [3] bits=1(16-bit)<<6
            pes.extend_from_slice(&(pcm_bytes_len as u16).to_be_bytes());
            pes.push(0x31);
            pes.push(0x40);

            for &sample in &chunk[..(frames_ch as usize) * 2] {
                pes.extend_from_slice(&sample.to_be_bytes());
            }

            let pcr = (pid == self.pcr_pid).then_some(pts_90k);
            self.write_ts_packets(pid, &pes, pcr)?;
        }
        Ok(())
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
        let has_hdmv = self
            .active_streams
            .iter()
            .any(|s| s.stream_type == TS_STREAM_HDMV_LPCM);
        let program_info: &[u8] = if has_hdmv {
            // Registration descriptor: tag=0x05, len=4, format_identifier="HDMV"
            &[0x05, 0x04, b'H', b'D', b'M', b'V']
        } else {
            &[]
        };

        let mut es_bytes = Vec::new();
        for s in &self.active_streams {
            es_bytes.push(s.stream_type);
            es_bytes.push(0xe0 | ((s.pid >> 8) as u8 & 0x1f));
            es_bytes.push((s.pid & 0xff) as u8);
            if s.stream_type == TS_STREAM_HDMV_LPCM {
                // HDMV LPCM 注册描述符，确保所有解复用器精准识别为 pcm_bluray
                es_bytes.push(0xf0);
                es_bytes.push(6);
                es_bytes.push(0x05);
                es_bytes.push(4);
                es_bytes.extend_from_slice(b"HDMV");
            } else {
                es_bytes.push(0xf0);
                es_bytes.push(0);
            }
        }

        let mut sec = Vec::with_capacity(24 + program_info.len() + es_bytes.len());
        sec.push(0x00); // pointer_field
        let sec_start = sec.len();
        sec.push(0x02); // table_id = PMT
        let sec_len = (9 + program_info.len() + es_bytes.len() + 4) as u16;
        sec.push(0xb0 | ((sec_len >> 8) as u8 & 0x0f));
        sec.push((sec_len & 0xff) as u8);
        sec.extend_from_slice(&1u16.to_be_bytes()); // program_number = 1
        sec.push(0xc1 | ((self.pmt_version & 0x1f) << 1));
        sec.push(0x00);
        sec.push(0x00);
        sec.push(0xe0 | ((self.pcr_pid >> 8) as u8 & 0x1f));
        sec.push((self.pcr_pid & 0xff) as u8);
        let pil = program_info.len() as u16;
        sec.push(0xf0 | ((pil >> 8) as u8 & 0x0f));
        sec.push((pil & 0xff) as u8);
        sec.extend_from_slice(program_info);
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
    out.push(0x21 | ((((p >> 30) & 0x07) as u8) << 1));
    out.push(((p >> 22) & 0xff) as u8);
    out.push(0x01 | ((((p >> 15) & 0x7f) as u8) << 1));
    out.push(((p >> 7) & 0xff) as u8);
    out.push(0x01 | (((p & 0x7f) as u8) << 1));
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
