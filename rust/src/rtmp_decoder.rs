//! 应用内静态编解码器（Cisco OpenH264 + Symphonia AAC/MP3 + 纯 Rust JPEG）：
//! 不依赖系统外部 ffmpeg 可执行文件，在 Windows / Android / iOS / macOS / Linux 全平台原生可用。
use jpeg_encoder::{ColorType, Encoder as JpegEncoder};
use openh264::{decoder::Decoder as H264Decoder, formats::YUVSource};
use std::time::{Duration, Instant};
use symphonia::core::{
    audio::SampleBuffer,
    codecs::{
        CODEC_TYPE_AAC, CODEC_TYPE_MP3, CodecParameters, Decoder as AudioDecoder, DecoderOptions,
    },
    formats::Packet,
};

/// 解码后的一帧 BGRA 画面，用于桌面端实时推流桥接及预览编码。
#[derive(Clone)]
pub struct DecodedVideoFrame {
    pub width: u32,
    pub height: u32,
    pub bgra: Vec<u8>,
}

/// 单个 RTMP 房间内嵌的视频 + 音频实时解码器（纯应用内库，无外部进程）。
pub struct RtmpFrameDecoder {
    h264: Option<H264Decoder>,
    nalu_len_size: usize,
    sps_pps_annexb: Vec<u8>,
    aac_decoder: Option<Box<dyn AudioDecoder>>,
    mp3_decoder: Option<Box<dyn AudioDecoder>>,
    audio_sample_rate: u32,
    audio_channels: u8,
    latest_jpeg: Vec<u8>,
    last_jpeg_at: Option<Instant>,
}

impl RtmpFrameDecoder {
    pub fn new() -> Self {
        Self {
            h264: H264Decoder::new().ok(),
            nalu_len_size: 4,
            sps_pps_annexb: Vec::new(),
            aac_decoder: None,
            mp3_decoder: None,
            audio_sample_rate: 48_000,
            audio_channels: 2,
            latest_jpeg: Vec::new(),
            last_jpeg_at: None,
        }
    }

    pub fn latest_jpeg(&self) -> Vec<u8> {
        self.latest_jpeg.clone()
    }

    pub fn audio_sample_rate(&self) -> u32 {
        self.audio_sample_rate
    }

    pub fn audio_channels(&self) -> u8 {
        self.audio_channels
    }

    /// 喂入一条 RTMP FLV 视频标签（支持 H.264 AVCC 序列头与 NALU 帧），返回新解码出的 BGRA 画面。
    #[cfg(test)]
    pub fn push_flv_video_tag(
        &mut self,
        _timestamp_ms: u32,
        payload: &[u8],
    ) -> Option<DecodedVideoFrame> {
        self.push_flv_video_tag_opts(_timestamp_ms, payload, true)
    }

    /// 按需解码 FLV 视频帧：`need_preview_jpeg` 为 false 时跳过预览 JPEG 压缩以降低延迟和 CPU 占用。
    pub fn push_flv_video_tag_opts(
        &mut self,
        _timestamp_ms: u32,
        payload: &[u8],
        need_preview_jpeg: bool,
    ) -> Option<DecodedVideoFrame> {
        if payload.len() < 5 {
            return None;
        }
        let first = payload[0];
        let codec_id = first & 0x0F;
        let frame_type = (first >> 4) & 0x0F;
        if codec_id != 7 {
            // 仅 H.264 (AVC) 由内置 OpenH264 解码
            return None;
        }
        let avc_packet_type = payload[1];
        let body = &payload[5..];
        if avc_packet_type == 0 {
            if let Some((len_size, annexb)) = parse_avcc_to_annexb(body) {
                self.nalu_len_size = len_size;
                self.sps_pps_annexb = annexb.clone();
                if let Some(dec) = self.h264.as_mut() {
                    let _ = dec.decode(&annexb);
                }
            }
            return None;
        }
        if avc_packet_type != 1 || body.is_empty() {
            return None;
        }

        let mut annexb = Vec::with_capacity(body.len() + self.sps_pps_annexb.len() + 32);
        if frame_type == 1 && !self.sps_pps_annexb.is_empty() {
            annexb.extend_from_slice(&self.sps_pps_annexb);
        }
        append_avcc_nalus_as_annexb(body, self.nalu_len_size, &mut annexb);
        if annexb.is_empty() {
            return None;
        }

        let dec = self.h264.as_mut()?;
        let yuv = dec.decode(&annexb).ok()??;
        let (w, h) = yuv.dimensions();
        let byte_len = w.checked_mul(h)?.checked_mul(4)?;
        if byte_len == 0 {
            return None;
        }

        let mut bgra = vec![0u8; byte_len];
        yuv.write_rgba8(&mut bgra);
        // 仅在界面轮询预览时按需压缩 JPEG，避免推流热路径反复占用 CPU。
        if need_preview_jpeg {
            let due = self
                .last_jpeg_at
                .is_none_or(|t| t.elapsed() >= Duration::from_millis(90));
            if due && let Some(jpg) = encode_rgba_preview_jpeg(&bgra, w, h, 960) {
                self.latest_jpeg = jpg;
                self.last_jpeg_at = Some(Instant::now());
            }
        }
        // 原地 RGBA -> BGRA
        for px in bgra.as_chunks_mut::<4>().0 {
            px.swap(0, 2);
        }
        Some(DecodedVideoFrame {
            width: w as u32,
            height: h as u32,
            bgra,
        })
    }

    /// 喂入一条 RTMP FLV 音频标签（支持 AAC / MP3 / 原始 PCM），解码为交错 16-bit PCM 与电平值。
    pub fn push_flv_audio_tag(&mut self, payload: &[u8]) -> Option<(Vec<i16>, u32, u8, f32)> {
        let &hdr = payload.first()?;
        let fmt = hdr >> 4;
        match fmt {
            // Raw PCM (LE/BE)
            0 | 3 if payload.len() >= 3 => {
                let sr = match (hdr >> 2) & 0x03 {
                    0 => 5512,
                    1 => 11025,
                    2 => 22050,
                    _ => 44100,
                };
                let ch = if (hdr & 0x01) == 1 { 2 } else { 1 };
                self.audio_sample_rate = sr;
                self.audio_channels = ch;
                let pcm: Vec<i16> = payload[1..]
                    .as_chunks::<2>()
                    .0
                    .iter()
                    .map(|&c| i16::from_le_bytes(c))
                    .collect();
                let level = calc_pcm_level(&pcm);
                Some((pcm, sr, ch, level))
            }
            // AAC
            10 if payload.len() >= 2 => {
                let packet_type = payload[1];
                let data = &payload[2..];
                if packet_type == 0 {
                    if let Some((sr, ch)) = parse_aac_audio_specific_config(data) {
                        self.audio_sample_rate = sr;
                        self.audio_channels = ch;
                    }
                    let mut params = CodecParameters::new();
                    params
                        .for_codec(CODEC_TYPE_AAC)
                        .with_sample_rate(self.audio_sample_rate)
                        .with_extra_data(data.to_vec().into_boxed_slice());
                    self.aac_decoder = symphonia::default::get_codecs()
                        .make(&params, &DecoderOptions::default())
                        .ok();
                    return None;
                }
                if packet_type != 1 || data.is_empty() {
                    return None;
                }
                let dec = self.aac_decoder.as_mut()?;
                let pkt = Packet::new_from_slice(0, 0, 0, data);
                let decoded = dec.decode(&pkt).ok()?;
                let spec = *decoded.spec();
                let sr = spec.rate;
                let ch = spec.channels.count().clamp(1, 2) as u8;
                self.audio_sample_rate = sr;
                self.audio_channels = ch;
                let mut sb = SampleBuffer::<i16>::new(decoded.capacity() as u64, spec);
                sb.copy_interleaved_ref(decoded);
                let pcm = sb.samples().to_vec();
                let level = calc_pcm_level(&pcm);
                Some((pcm, sr, ch, level))
            }
            // MP3
            2 if payload.len() >= 2 => {
                let data = &payload[1..];
                if self.mp3_decoder.is_none() {
                    let mut params = CodecParameters::new();
                    params.for_codec(CODEC_TYPE_MP3);
                    self.mp3_decoder = symphonia::default::get_codecs()
                        .make(&params, &DecoderOptions::default())
                        .ok();
                }
                let dec = self.mp3_decoder.as_mut()?;
                let pkt = Packet::new_from_slice(0, 0, 0, data);
                let decoded = dec.decode(&pkt).ok()?;
                let spec = *decoded.spec();
                let sr = spec.rate;
                let ch = spec.channels.count().clamp(1, 2) as u8;
                self.audio_sample_rate = sr;
                self.audio_channels = ch;
                let mut sb = SampleBuffer::<i16>::new(decoded.capacity() as u64, spec);
                sb.copy_interleaved_ref(decoded);
                let pcm = sb.samples().to_vec();
                let level = calc_pcm_level(&pcm);
                Some((pcm, sr, ch, level))
            }
            _ => None,
        }
    }
}

fn calc_pcm_level(pcm: &[i16]) -> f32 {
    if pcm.is_empty() {
        return 0.0;
    }
    let peak = pcm.iter().map(|&v| (v as i32).abs()).max().unwrap_or(0);
    (peak as f32 / 32768.0).clamp(0.0, 1.0)
}

/// 解析 FLV AVCDecoderConfigurationRecord，提取长度字段字节数与 Annex-B 格式 SPS/PPS。
pub fn parse_avcc_to_annexb(avcc: &[u8]) -> Option<(usize, Vec<u8>)> {
    if avcc.len() < 7 {
        return None;
    }
    let nalu_len_size = ((avcc[4] & 0x03) as usize) + 1;
    let num_sps = (avcc[5] & 0x1F) as usize;
    let mut pos = 6usize;
    let mut out = Vec::new();
    for _ in 0..num_sps {
        if pos + 2 > avcc.len() {
            return None;
        }
        let len = u16::from_be_bytes([avcc[pos], avcc[pos + 1]]) as usize;
        pos += 2;
        if pos + len > avcc.len() {
            return None;
        }
        out.extend_from_slice(&[0, 0, 0, 1]);
        out.extend_from_slice(&avcc[pos..pos + len]);
        pos += len;
    }
    if pos < avcc.len() {
        let num_pps = avcc[pos] as usize;
        pos += 1;
        for _ in 0..num_pps {
            if pos + 2 > avcc.len() {
                break;
            }
            let len = u16::from_be_bytes([avcc[pos], avcc[pos + 1]]) as usize;
            pos += 2;
            if pos + len > avcc.len() {
                break;
            }
            out.extend_from_slice(&[0, 0, 0, 1]);
            out.extend_from_slice(&avcc[pos..pos + len]);
            pos += len;
        }
    }
    Some((nalu_len_size, out))
}

/// 将 AVCC 长度前缀 NALU 序列转为 Annex-B 起始码序列。
pub fn append_avcc_nalus_as_annexb(data: &[u8], nalu_len_size: usize, out: &mut Vec<u8>) {
    let step = nalu_len_size.clamp(1, 4);
    let mut pos = 0usize;
    while pos + step <= data.len() {
        let mut nalu_len = 0usize;
        for i in 0..step {
            nalu_len = (nalu_len << 8) | (data[pos + i] as usize);
        }
        pos += step;
        if nalu_len == 0 || pos + nalu_len > data.len() {
            break;
        }
        out.extend_from_slice(&[0, 0, 0, 1]);
        out.extend_from_slice(&data[pos..pos + nalu_len]);
        pos += nalu_len;
    }
}

/// 解析 2 字节 AAC AudioSpecificConfig 获取采样率与声道数。
pub fn parse_aac_audio_specific_config(asc: &[u8]) -> Option<(u32, u8)> {
    if asc.len() < 2 {
        return None;
    }
    const SAMPLE_RATES: [u32; 13] = [
        96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350,
    ];
    let sr_idx = (((asc[0] & 0x07) << 1) | ((asc[1] & 0x80) >> 7)) as usize;
    let ch_cfg = (asc[1] >> 3) & 0x0F;
    let sr = *SAMPLE_RATES.get(sr_idx).unwrap_or(&48000);
    let ch = if ch_cfg == 1 { 1 } else { 2 };
    Some((sr, ch))
}

fn encode_rgba_preview_jpeg(rgba: &[u8], w: usize, h: usize, max_w: usize) -> Option<Vec<u8>> {
    if w == 0 || h == 0 || rgba.len() < w * h * 4 {
        return None;
    }
    let (tw, th, rgb) = if w <= max_w {
        let mut rgb = Vec::with_capacity(w * h * 3);
        for px in rgba.as_chunks::<4>().0.iter().take(w * h) {
            rgb.push(px[0]);
            rgb.push(px[1]);
            rgb.push(px[2]);
        }
        (w, h, rgb)
    } else {
        let tw = max_w & !1;
        let th = ((h * tw) / w).max(2) & !1;
        let mut rgb = Vec::with_capacity(tw * th * 3);
        for y in 0..th {
            let sy = (y * h) / th;
            for x in 0..tw {
                let sx = (x * w) / tw;
                let idx = (sy * w + sx) * 4;
                rgb.push(rgba[idx]);
                rgb.push(rgba[idx + 1]);
                rgb.push(rgba[idx + 2]);
            }
        }
        (tw, th, rgb)
    };
    let mut out = Vec::with_capacity(32 * 1024);
    let enc = JpegEncoder::new(&mut out, 78);
    enc.encode(&rgb, tw as u16, th as u16, ColorType::Rgb)
        .ok()?;
    Some(out)
}

#[cfg(test)]
mod tests {
    use super::*;
    use openh264::{encoder::Encoder as H264Encoder, formats::RgbaSliceU8};

    #[test]
    fn in_app_openh264_roundtrip_without_external_ffmpeg() {
        let w = 64usize;
        let h = 64usize;
        let mut rgba = vec![0u8; w * h * 4];
        for y in 0..h {
            for x in 0..w {
                let i = (y * w + x) * 4;
                rgba[i] = (x * 4) as u8;
                rgba[i + 1] = (y * 4) as u8;
                rgba[i + 2] = 180;
                rgba[i + 3] = 255;
            }
        }
        let mut enc = H264Encoder::new().expect("openh264 encoder");
        let yuv = openh264::formats::YUVBuffer::from_rgb_source(RgbaSliceU8::new(&rgba, (w, h)));
        let bs = enc.encode(&yuv).expect("encode keyframe");
        let annexb = bs.to_vec();
        assert!(!annexb.is_empty());

        // 拆出 Annex-B NALU 组装为标准 FLV AVC 序列头 + 帧标签喂入内置解码器。
        let nalus = split_annexb_nalus(&annexb);
        let sps = nalus
            .iter()
            .find(|n| !n.is_empty() && (n[0] & 0x1F) == 7)
            .unwrap();
        let pps = nalus
            .iter()
            .find(|n| !n.is_empty() && (n[0] & 0x1F) == 8)
            .unwrap();
        let slice = nalus
            .iter()
            .find(|n| !n.is_empty() && ((n[0] & 0x1F) == 5 || (n[0] & 0x1F) == 1))
            .unwrap();

        let mut seq_tag = vec![0x17, 0x00, 0x00, 0x00, 0x00];
        seq_tag.extend_from_slice(&[1, sps[1], sps[2], sps[3], 0xFF, 0xE1]);
        seq_tag.extend_from_slice(&(sps.len() as u16).to_be_bytes());
        seq_tag.extend_from_slice(sps);
        seq_tag.push(1);
        seq_tag.extend_from_slice(&(pps.len() as u16).to_be_bytes());
        seq_tag.extend_from_slice(pps);

        let mut frame_tag = vec![0x17, 0x01, 0x00, 0x00, 0x00];
        frame_tag.extend_from_slice(&(slice.len() as u32).to_be_bytes());
        frame_tag.extend_from_slice(slice);

        let mut dec = RtmpFrameDecoder::new();
        assert!(dec.push_flv_video_tag(0, &seq_tag).is_none());
        let decoded = dec
            .push_flv_video_tag(33, &frame_tag)
            .expect("decoded frame");
        assert_eq!(decoded.width, 64);
        assert_eq!(decoded.height, 64);
        assert_eq!(decoded.bgra.len(), 64 * 64 * 4);
        let jpg = dec.latest_jpeg();
        assert!(jpg.len() > 100 && jpg[0] == 0xFF && jpg[1] == 0xD8);
    }

    #[test]
    fn parses_aac_audio_specific_config() {
        // AAC-LC (2), 48000Hz (idx=3), stereo (ch=2) -> 0x11 0x90
        let (sr, ch) = parse_aac_audio_specific_config(&[0x11, 0x90]).unwrap();
        assert_eq!(sr, 48000);
        assert_eq!(ch, 2);
    }

    fn split_annexb_nalus(data: &[u8]) -> Vec<&[u8]> {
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
}
