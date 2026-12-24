//! 纯 Rust 零外部命令行的 RTMP 音视频解包、AAC/MP3 音频解码与硬件直通管线：
//! - 视频：在 Rust 层直接将 FLV AVC（H.264）拆包为 Annex-B 码流并解析 SPS 宽高，经本机回环桥接直通
//!   至各平台原生硬件解码器（Windows Media Foundation / Android MediaCodec / Apple VideoToolbox）；
//! - 音频：使用内置精简 `symphonia` 纯 Rust 解码器实时解码 AAC / MP3 / PCM 为 48kHz 双声道 PCM 送往桥接层。
use crate::rtmp_bridge::RtmpBridgeSender;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use symphonia::core::{
    audio::SampleBuffer,
    codecs::{CODEC_TYPE_AAC, CODEC_TYPE_MP3, CodecParameters, Decoder, DecoderOptions},
    formats::Packet,
};

const TARGET_AUDIO_RATE: u32 = 48_000;

/// RTMP 媒体管线性能与音频控制参数（无外部命令行路径）。
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(default)]
pub struct RtmpPerfConfig {
    /// 硬件解码器选择："auto" | "none" | "hardware"
    pub hwaccel: String,
    /// 解码线程数：0 表示自动，1..=16 指定具体线程数
    pub threads: u8,
    /// 低延迟模式（默认开启，优先降低画面与伴音端到端延迟）
    pub low_latency: bool,
    /// 平滑缓冲时长（毫秒，0..=1000）
    pub buffer_ms: u32,
    /// 最大输出帧率限制（0 表示跟随推流源帧率，否则限制在 15..=60）
    pub max_fps: u8,
    /// 输出分辨率预设："source"（不限制分辨率） | "1080p" | "720p"
    pub scale_preset: String,
    /// 推流时本地静音但仍向房间传输音频（避免 OBS 桌面音频捕获形成循环噪音）
    pub local_audio_mute: bool,
}

impl Default for RtmpPerfConfig {
    fn default() -> Self {
        Self {
            hwaccel: "auto".to_owned(),
            threads: 0,
            low_latency: true,
            buffer_ms: 0,
            max_fps: 0,
            scale_preset: "source".to_owned(),
            local_audio_mute: true,
        }
    }
}

impl RtmpPerfConfig {
    /// 将所有性能参数裁剪到合法范围。
    pub fn sanitize(&mut self) {
        let hw = self.hwaccel.trim().to_ascii_lowercase();
        self.hwaccel = match hw.as_str() {
            "" | "auto" => "auto".to_owned(),
            "none" | "off" | "software" => "none".to_owned(),
            "hardware" | "d3d11va" | "cuda" | "qsv" | "dxva2" | "videotoolbox" | "mediacodec"
            | "vaapi" => "auto".to_owned(),
            _ => "auto".to_owned(),
        };
        self.threads = self.threads.min(16);
        self.buffer_ms = self.buffer_ms.min(1000);
        if self.max_fps > 0 {
            self.max_fps = self.max_fps.clamp(15, 60);
        }
        let sp = self.scale_preset.trim().to_ascii_lowercase();
        self.scale_preset = match sp.as_str() {
            "1080p" => "1080p".to_owned(),
            "720p" => "720p".to_owned(),
            _ => "source".to_owned(),
        };
    }
}

/// 返回当前内置媒体能力信息（不依赖任何外部命令行工具）。
pub fn media_capabilities_json() -> Value {
    let hw_name = if cfg!(target_os = "windows") {
        "Media Foundation (D3D11/DXVA)"
    } else if cfg!(target_os = "android") {
        "Android MediaCodec"
    } else if cfg!(target_os = "ios") || cfg!(target_os = "macos") {
        "Apple VideoToolbox"
    } else {
        "VAAPI / Built-in"
    };
    json!({
        "engine": "builtin-native",
        "hwDecoder": hw_name,
        "zeroCli": true,
        "rtmpSupported": true,
        "audioDecoders": ["aac", "mp3", "pcm"],
    })
}

/// 轻量预览占位句柄（视频预览直接由原生解码画布/LiveKit 渲染，零额外转码开销）。
#[derive(Clone, Default)]
pub struct RtmpPreviewHandle;

impl RtmpPreviewHandle {
    pub fn read_preview_image(&self) -> Vec<u8> {
        Vec::new()
    }
}

/// 纯 Rust RTMP 音视频解包与音频解码管线。
pub struct NativeRtmpPipeline {
    chat_id: String,
    bridge_tx: Option<RtmpBridgeSender>,
    meta_w: u32,
    meta_h: u32,
    nal_length_size: usize,
    sps_pps_annex_b: Vec<u8>,
    hevc_nal_length_size: usize,
    hevc_vps_sps_pps_annex_b: Vec<u8>,
    audio_decoder: Option<Box<dyn Decoder>>,
    audio_codec_id: u8,
    audio_sample_rate: u32,
    audio_channels: u8,
    sample_buf: Option<SampleBuffer<i16>>,
    pcm_accum: Vec<i16>,
    preview_handle: RtmpPreviewHandle,
}

impl NativeRtmpPipeline {
    pub fn new(
        chat_id: String,
        mut perf: RtmpPerfConfig,
        bridge_tx: Option<RtmpBridgeSender>,
    ) -> Self {
        perf.sanitize();
        Self {
            chat_id,
            bridge_tx,
            meta_w: 0,
            meta_h: 0,
            nal_length_size: 4,
            sps_pps_annex_b: Vec::new(),
            hevc_nal_length_size: 4,
            hevc_vps_sps_pps_annex_b: Vec::new(),
            audio_decoder: None,
            audio_codec_id: 0,
            audio_sample_rate: TARGET_AUDIO_RATE,
            audio_channels: 2,
            sample_buf: None,
            pcm_accum: Vec::with_capacity(4096),
            preview_handle: RtmpPreviewHandle,
        }
    }

    pub fn preview_handle(&self) -> RtmpPreviewHandle {
        self.preview_handle.clone()
    }

    pub fn set_metadata_dims(&mut self, w: u32, h: u32) {
        if w > 0 && h > 0 {
            self.meta_w = w;
            self.meta_h = h;
        }
    }

    /// 处理一条 FLV 视频标签（兼容传统 FLV AVC/HEVC 与 OBS Enhanced RTMP avc1/hvc1/hev1），返回已知画面宽高。
    pub fn push_video_tag(&mut self, _timestamp_ms: u32, payload: &[u8]) -> Option<(u32, u32)> {
        if payload.len() < 5 {
            return self.current_dims();
        }
        let is_ex = (payload[0] & 0x80) != 0;
        let (is_hevc, frame_type, packet_type, body) = if is_ex {
            let ft = (payload[0] >> 4) & 0x07;
            let pkt_type = payload[0] & 0x0f;
            let is_hevc = match &payload[1..5] {
                b"avc1" => false,
                b"hvc1" | b"hev1" => true,
                _ => return self.current_dims(),
            };
            match pkt_type {
                0 => (is_hevc, ft, 0u8, &payload[5..]),
                1 => {
                    if payload.len() < 8 {
                        return self.current_dims();
                    }
                    (is_hevc, ft, 1u8, &payload[8..])
                }
                3 => (is_hevc, ft, 1u8, &payload[5..]),
                _ => return self.current_dims(),
            }
        } else {
            let ft = (payload[0] >> 4) & 0x0f;
            let codec_id = payload[0] & 0x0f;
            let is_hevc = match codec_id {
                7 => false,
                12 => true,
                _ => return self.current_dims(),
            };
            (is_hevc, ft, payload[1], &payload[5..])
        };

        if packet_type == 0 {
            if is_hevc {
                if let Some((nal_len, vps_sps_pps, dims)) = parse_hevc_decoder_config(body) {
                    self.hevc_nal_length_size = nal_len;
                    self.hevc_vps_sps_pps_annex_b = vps_sps_pps;
                    if let Some((w, h)) = dims {
                        self.meta_w = w;
                        self.meta_h = h;
                    }
                }
            } else if let Some((nal_len, sps_pps, dims)) = parse_avc_decoder_config(body) {
                self.nal_length_size = nal_len;
                self.sps_pps_annex_b = sps_pps;
                if let Some((w, h)) = dims {
                    self.meta_w = w;
                    self.meta_h = h;
                }
            }
            return self.current_dims();
        }

        if packet_type != 1 || body.is_empty() {
            return self.current_dims();
        }

        let (param_sets, nal_len_size) = if is_hevc {
            (&self.hevc_vps_sps_pps_annex_b, self.hevc_nal_length_size)
        } else {
            (&self.sps_pps_annex_b, self.nal_length_size)
        };
        let mut raw_nalus = Vec::with_capacity(body.len() + 32);
        let nalu_count = append_avcc_to_annex_b(body, nal_len_size, &mut raw_nalus);
        if nalu_count == 0 || raw_nalus.is_empty() {
            return self.current_dims();
        }
        // 严禁在解码前丢弃任何 H.264/HEVC 帧间参考帧，避免破坏 OBS 硬件编码（AMD/NVENC/QSV）参考链导致无画面。
        let keyframe = frame_type == 1 || annex_b_contains_idr(&raw_nalus, is_hevc);
        let mut annex_b = Vec::with_capacity(param_sets.len() + raw_nalus.len());
        if keyframe && !param_sets.is_empty() && !annex_b_contains_sps(&raw_nalus, is_hevc) {
            annex_b.extend_from_slice(param_sets);
        }
        annex_b.extend_from_slice(&raw_nalus);
        if let Some(tx) = &self.bridge_tx {
            let w = self.meta_w;
            let h = self.meta_h;
            if is_hevc {
                tx.publish_hevc(&self.chat_id, w, h, keyframe, &annex_b);
            } else {
                tx.publish_h264(&self.chat_id, w, h, keyframe, &annex_b);
            }
        }
        self.current_dims()
    }

    /// 处理一条 FLV 音频标签（AAC / MP3 / PCM -> 48kHz 双声道 PCM），返回 `(采样率, 声道数, 电平 0..1)`。
    pub fn push_audio_tag(&mut self, timestamp_ms: u32, payload: &[u8]) -> (u32, u8, f32) {
        if payload.is_empty() {
            return (self.audio_sample_rate, self.audio_channels, 0.0);
        }
        let header = payload[0];
        let sound_format = (header >> 4) & 0x0f;
        let flv_rate = match (header >> 2) & 0x03 {
            0 => 5512,
            1 => 11025,
            2 => 22050,
            _ => 44100,
        };
        let flv_bits_16 = ((header >> 1) & 0x01) != 0;
        let flv_channels: u8 = if (header & 0x01) != 0 { 2 } else { 1 };

        match sound_format {
            9 => {
                // Enhanced RTMP 音频（mp4a / AAC）
                if payload.len() < 5 {
                    return (self.audio_sample_rate, self.audio_channels, 0.0);
                }
                let pkt_type = header & 0x0f;
                if &payload[1..5] != b"mp4a" {
                    return (self.audio_sample_rate, self.audio_channels, 0.0);
                }
                let data = &payload[5..];
                if pkt_type == 0 {
                    if let Some((sr, ch)) = parse_aac_audio_specific_config(data) {
                        self.audio_sample_rate = sr;
                        self.audio_channels = ch;
                    }
                    self.init_aac_decoder(data);
                    return (self.audio_sample_rate, self.audio_channels, 0.0);
                }
                if pkt_type == 1 && !data.is_empty() {
                    if self.audio_decoder.is_none() {
                        let fallback_asc = build_aac_lc_asc(TARGET_AUDIO_RATE, 2);
                        self.init_aac_decoder(&fallback_asc);
                    }
                    return self.decode_symphonia_packet(timestamp_ms, data);
                }
            }
            10 => {
                // AAC
                if payload.len() < 2 {
                    return (self.audio_sample_rate, self.audio_channels, 0.0);
                }
                let aac_type = payload[1];
                let data = &payload[2..];
                if aac_type == 0 {
                    if let Some((sr, ch)) = parse_aac_audio_specific_config(data) {
                        self.audio_sample_rate = sr;
                        self.audio_channels = ch;
                    }
                    self.init_aac_decoder(data);
                    return (self.audio_sample_rate, self.audio_channels, 0.0);
                }
                if aac_type == 1 && !data.is_empty() {
                    if self.audio_decoder.is_none() {
                        let fallback_asc = build_aac_lc_asc(flv_rate, flv_channels);
                        self.init_aac_decoder(&fallback_asc);
                    }
                    return self.decode_symphonia_packet(timestamp_ms, data);
                }
            }
            2 => {
                // MP3
                let data = &payload[1..];
                if data.is_empty() {
                    return (self.audio_sample_rate, self.audio_channels, 0.0);
                }
                if self.audio_codec_id != 2 || self.audio_decoder.is_none() {
                    self.init_mp3_decoder(flv_rate, flv_channels);
                }
                return self.decode_symphonia_packet(timestamp_ms, data);
            }
            0 | 3 => {
                // Linear PCM（0: 平台字节序, 3: 小端）
                let data = &payload[1..];
                if data.is_empty() {
                    return (flv_rate, flv_channels, 0.0);
                }
                self.audio_sample_rate = flv_rate;
                self.audio_channels = flv_channels;
                let samples = decode_raw_pcm(data, flv_bits_16);
                let stereo_48k = resample_to_48k_stereo(&samples, flv_rate, flv_channels as usize);
                let level = compute_rms_level(&stereo_48k);
                self.emit_pcm_48k(&stereo_48k);
                return (flv_rate, flv_channels, level);
            }
            _ => {}
        }
        (self.audio_sample_rate, self.audio_channels, 0.0)
    }

    fn current_dims(&self) -> Option<(u32, u32)> {
        if self.meta_w > 0 && self.meta_h > 0 {
            Some((self.meta_w, self.meta_h))
        } else {
            None
        }
    }

    fn init_aac_decoder(&mut self, asc: &[u8]) {
        let mut params = CodecParameters::new();
        params
            .for_codec(CODEC_TYPE_AAC)
            .with_sample_rate(self.audio_sample_rate)
            .with_extra_data(asc.to_vec().into_boxed_slice());
        if let Ok(dec) = symphonia::default::get_codecs().make(&params, &DecoderOptions::default())
        {
            self.audio_decoder = Some(dec);
            self.audio_codec_id = 10;
            self.sample_buf = None;
        }
    }

    fn init_mp3_decoder(&mut self, sample_rate: u32, channels: u8) {
        self.audio_sample_rate = sample_rate;
        self.audio_channels = channels;
        let mut params = CodecParameters::new();
        params
            .for_codec(CODEC_TYPE_MP3)
            .with_sample_rate(sample_rate);
        if let Ok(dec) = symphonia::default::get_codecs().make(&params, &DecoderOptions::default())
        {
            self.audio_decoder = Some(dec);
            self.audio_codec_id = 2;
            self.sample_buf = None;
        }
    }

    fn decode_symphonia_packet(&mut self, timestamp_ms: u32, data: &[u8]) -> (u32, u8, f32) {
        let Some(dec) = self.audio_decoder.as_mut() else {
            return (self.audio_sample_rate, self.audio_channels, 0.0);
        };
        let pkt = Packet::new_from_slice(0, timestamp_ms as u64, 0, data);
        let Ok(decoded) = dec.decode(&pkt) else {
            dec.reset();
            return (self.audio_sample_rate, self.audio_channels, 0.0);
        };
        let spec = *decoded.spec();
        let frames = decoded.frames();
        if frames == 0 {
            return (self.audio_sample_rate, self.audio_channels, 0.0);
        }
        let channels = spec.channels.count().max(1);
        let rate = spec.rate.max(8000);
        self.audio_sample_rate = rate;
        self.audio_channels = channels.min(2) as u8;

        let need_new = self
            .sample_buf
            .as_ref()
            .is_none_or(|b| b.capacity() < frames * channels);
        if need_new {
            self.sample_buf = Some(SampleBuffer::<i16>::new(frames as u64, spec));
        }
        let buf = self.sample_buf.as_mut().unwrap();
        buf.copy_interleaved_ref(decoded);
        let stereo_48k = resample_to_48k_stereo(buf.samples(), rate, channels);
        let level = compute_rms_level(&stereo_48k);
        self.emit_pcm_48k(&stereo_48k);
        (rate, self.audio_channels, level)
    }

    fn emit_pcm_48k(&mut self, samples: &[i16]) {
        if samples.is_empty() {
            return;
        }
        self.pcm_accum.extend_from_slice(samples);
        // 每次发送 20ms（48000 * 0.02 * 2 = 1920 样本）平滑送达桥接层。
        const CHUNK_SAMPLES: usize = 1920;
        while self.pcm_accum.len() >= CHUNK_SAMPLES {
            let chunk: Vec<i16> = self.pcm_accum.drain(..CHUNK_SAMPLES).collect();
            if let Some(tx) = &self.bridge_tx {
                tx.publish_audio(&self.chat_id, TARGET_AUDIO_RATE, 2, &chunk);
            }
        }
    }
}

/// 解析 FLV `AVCDecoderConfigurationRecord`，提取 NALU 长度字节数、Annex-B SPS+PPS 与画面宽高。
pub type AvcDecoderConfig = (usize, Vec<u8>, Option<(u32, u32)>);

pub fn parse_avc_decoder_config(data: &[u8]) -> Option<AvcDecoderConfig> {
    if data.len() < 7 || data[0] != 1 {
        return None;
    }
    let nal_length_size = ((data[4] & 0x03) as usize) + 1;
    let num_sps = (data[5] & 0x1f) as usize;
    let mut pos = 6usize;
    let mut out = Vec::new();
    let mut dims = None;

    for _ in 0..num_sps {
        if pos + 2 > data.len() {
            return None;
        }
        let len = u16::from_be_bytes([data[pos], data[pos + 1]]) as usize;
        pos += 2;
        if pos + len > data.len() {
            return None;
        }
        let sps = &data[pos..pos + len];
        if dims.is_none() {
            dims = parse_h264_sps_dimensions(sps);
        }
        out.extend_from_slice(&[0, 0, 0, 1]);
        out.extend_from_slice(sps);
        pos += len;
    }

    if pos < data.len() {
        let num_pps = data[pos] as usize;
        pos += 1;
        for _ in 0..num_pps {
            if pos + 2 > data.len() {
                break;
            }
            let len = u16::from_be_bytes([data[pos], data[pos + 1]]) as usize;
            pos += 2;
            if pos + len > data.len() {
                break;
            }
            out.extend_from_slice(&[0, 0, 0, 1]);
            out.extend_from_slice(&data[pos..pos + len]);
            pos += len;
        }
    }
    Some((nal_length_size, out, dims))
}

/// 将 AVCC 长度前缀格式转换为 Annex-B 起始码格式（`00 00 00 01`）。
pub fn append_avcc_to_annex_b(body: &[u8], nal_length_size: usize, out: &mut Vec<u8>) -> usize {
    let len_bytes = nal_length_size.clamp(1, 4);
    let mut pos = 0usize;
    let mut count = 0usize;
    while pos + len_bytes <= body.len() {
        let mut nalu_len = 0usize;
        for b in &body[pos..pos + len_bytes] {
            nalu_len = (nalu_len << 8) | (*b as usize);
        }
        pos += len_bytes;
        if nalu_len == 0 || pos + nalu_len > body.len() {
            break;
        }
        out.extend_from_slice(&[0, 0, 0, 1]);
        out.extend_from_slice(&body[pos..pos + nalu_len]);
        pos += nalu_len;
        count += 1;
    }
    count
}

/// 解析 AAC `AudioSpecificConfig` 得到采样率与声道数。
pub fn parse_aac_audio_specific_config(asc: &[u8]) -> Option<(u32, u8)> {
    if asc.len() < 2 {
        return None;
    }
    let sr_index = ((asc[0] & 0x07) << 1) | ((asc[1] >> 7) & 0x01);
    const RATES: [u32; 13] = [
        96000, 88200, 64000, 48000, 44100, 32000, 24000, 22050, 16000, 12000, 11025, 8000, 7350,
    ];
    let sample_rate = *RATES.get(sr_index as usize)?;
    let ch_cfg = (asc[1] >> 3) & 0x0f;
    let channels = match ch_cfg {
        1 => 1,
        2 => 2,
        3..=6 => 2,
        _ => 2,
    };
    Some((sample_rate, channels))
}

/// 构造 2 字节 AAC-LC AudioSpecificConfig（缺少序列头时按 FLV 头部参数回退初始化）。
fn build_aac_lc_asc(sample_rate: u32, channels: u8) -> [u8; 2] {
    let sr_idx: u8 = match sample_rate {
        96000 => 0,
        88200 => 1,
        64000 => 2,
        48000 => 3,
        44100 => 4,
        32000 => 5,
        24000 => 6,
        22050 => 7,
        16000 => 8,
        12000 => 9,
        11025 => 10,
        8000 => 11,
        _ => 3,
    };
    let ch = channels.clamp(1, 2);
    let b0 = (2u8 << 3) | ((sr_idx >> 1) & 0x07);
    let b1 = ((sr_idx & 0x01) << 7) | ((ch & 0x0f) << 3);
    [b0, b1]
}

fn decode_raw_pcm(data: &[u8], bits_16: bool) -> Vec<i16> {
    if bits_16 {
        data.as_chunks::<2>()
            .0
            .iter()
            .map(|&c| i16::from_le_bytes(c))
            .collect()
    } else {
        data.iter().map(|&b| ((b as i16) - 128) * 256).collect()
    }
}

fn resample_to_48k_stereo(samples: &[i16], src_rate: u32, src_channels: usize) -> Vec<i16> {
    let ch = src_channels.max(1);
    let src_frames = samples.len() / ch;
    if src_frames == 0 {
        return Vec::new();
    }
    if src_rate == TARGET_AUDIO_RATE && ch == 2 {
        return samples[..src_frames * 2].to_vec();
    }
    let dst_frames =
        ((src_frames as u64) * (TARGET_AUDIO_RATE as u64) / (src_rate as u64)).max(1) as usize;
    let mut out = Vec::with_capacity(dst_frames * 2);
    let step = (src_frames as f64) / (dst_frames as f64);
    for i in 0..dst_frames {
        let pos = (i as f64) * step;
        let idx = (pos as usize).min(src_frames - 1);
        let next = (idx + 1).min(src_frames - 1);
        let frac = pos - (idx as f64);
        let l0 = samples[idx * ch] as f64;
        let l1 = samples[next * ch] as f64;
        let r0 = if ch >= 2 {
            samples[idx * ch + 1] as f64
        } else {
            l0
        };
        let r1 = if ch >= 2 {
            samples[next * ch + 1] as f64
        } else {
            l1
        };
        let l = (l0 * (1.0 - frac) + l1 * frac)
            .round()
            .clamp(i16::MIN as f64, i16::MAX as f64) as i16;
        let r = (r0 * (1.0 - frac) + r1 * frac)
            .round()
            .clamp(i16::MIN as f64, i16::MAX as f64) as i16;
        out.push(l);
        out.push(r);
    }
    out
}

fn compute_rms_level(pcm: &[i16]) -> f32 {
    if pcm.is_empty() {
        return 0.0;
    }
    let sum_sq: f64 = pcm.iter().map(|&s| (s as f64) * (s as f64)).sum();
    let rms = (sum_sq / (pcm.len() as f64)).sqrt() / 32768.0;
    (rms * 3.0).clamp(0.0, 1.0) as f32
}

/// 精简 H.264 SPS 比特流解析器，用于直接提取推流分辨率（无需依赖外部解析器）。
pub fn parse_h264_sps_dimensions(sps_nalu: &[u8]) -> Option<(u32, u32)> {
    if sps_nalu.len() < 4 || (sps_nalu[0] & 0x1f) != 7 {
        return None;
    }
    // 去除防竞争字节 0x00 0x00 0x03 -> 0x00 0x00
    let mut rbsp = Vec::with_capacity(sps_nalu.len());
    let mut i = 1usize;
    while i < sps_nalu.len() {
        if i + 2 < sps_nalu.len()
            && sps_nalu[i] == 0
            && sps_nalu[i + 1] == 0
            && sps_nalu[i + 2] == 3
        {
            rbsp.push(0);
            rbsp.push(0);
            i += 3;
        } else {
            rbsp.push(sps_nalu[i]);
            i += 1;
        }
    }
    let mut br = BitReader::new(&rbsp);
    let profile_idc = br.read_bits(8)?;
    let _constraint = br.read_bits(8)?;
    let _level_idc = br.read_bits(8)?;
    let _sps_id = br.read_ue()?;

    let mut chroma_format_idc = 1u32;
    let mut separate_colour_plane = false;
    if matches!(
        profile_idc,
        100 | 110 | 122 | 244 | 44 | 83 | 86 | 118 | 128 | 138 | 139 | 134 | 135
    ) {
        chroma_format_idc = br.read_ue()?;
        if chroma_format_idc == 3 {
            separate_colour_plane = br.read_bit()? != 0;
        }
        let _bit_depth_luma = br.read_ue()?;
        let _bit_depth_chroma = br.read_ue()?;
        let _qpprime = br.read_bit()?;
        if br.read_bit()? != 0 {
            let count = if chroma_format_idc != 3 { 8 } else { 12 };
            for idx in 0..count {
                if br.read_bit()? != 0 {
                    let size = if idx < 6 { 16 } else { 64 };
                    let mut last_scale = 8i32;
                    let mut next_scale = 8i32;
                    for _ in 0..size {
                        if next_scale != 0 {
                            let delta = br.read_se()?;
                            next_scale = (last_scale + delta + 256) % 256;
                        }
                        if next_scale != 0 {
                            last_scale = next_scale;
                        }
                    }
                }
            }
        }
    }

    let _log2_max_frame_num = br.read_ue()?;
    let pic_order_cnt_type = br.read_ue()?;
    if pic_order_cnt_type == 0 {
        let _log2_max_poc = br.read_ue()?;
    } else if pic_order_cnt_type == 1 {
        let _delta_pic_order_always_zero = br.read_bit()?;
        let _offset_for_non_ref = br.read_se()?;
        let _offset_for_top_to_bottom = br.read_se()?;
        let num_ref = br.read_ue()?;
        for _ in 0..num_ref {
            let _ = br.read_se()?;
        }
    }
    let _max_num_ref_frames = br.read_ue()?;
    let _gaps = br.read_bit()?;
    let pic_width_in_mbs_minus1 = br.read_ue()?;
    let pic_height_in_map_units_minus1 = br.read_ue()?;
    let frame_mbs_only = br.read_bit()?;
    if frame_mbs_only == 0 {
        let _mb_adaptive = br.read_bit()?;
    }
    let _direct_8x8 = br.read_bit()?;

    let (mut crop_l, mut crop_r, mut crop_t, mut crop_b) = (0u32, 0u32, 0u32, 0u32);
    if br.read_bit()? != 0 {
        crop_l = br.read_ue()?;
        crop_r = br.read_ue()?;
        crop_t = br.read_ue()?;
        crop_b = br.read_ue()?;
    }

    let (crop_unit_x, crop_unit_y) = if separate_colour_plane || chroma_format_idc == 0 {
        (1u32, 2 - frame_mbs_only)
    } else {
        let sub_w = if chroma_format_idc == 3 { 1 } else { 2 };
        let sub_h = if chroma_format_idc == 1 { 2 } else { 1 };
        (sub_w, sub_h * (2 - frame_mbs_only))
    };

    let raw_w = (pic_width_in_mbs_minus1 + 1) * 16;
    let raw_h = (2 - frame_mbs_only) * (pic_height_in_map_units_minus1 + 1) * 16;
    let w = raw_w.saturating_sub((crop_l + crop_r) * crop_unit_x);
    let h = raw_h.saturating_sub((crop_t + crop_b) * crop_unit_y);
    if w > 0 && h > 0 && w <= 16384 && h <= 16384 {
        Some((w, h))
    } else {
        None
    }
}

struct BitReader<'a> {
    data: &'a [u8],
    bit_pos: usize,
}

impl<'a> BitReader<'a> {
    fn new(data: &'a [u8]) -> Self {
        Self { data, bit_pos: 0 }
    }

    fn read_bit(&mut self) -> Option<u32> {
        let byte_idx = self.bit_pos / 8;
        if byte_idx >= self.data.len() {
            return None;
        }
        let bit_idx = 7 - (self.bit_pos % 8);
        self.bit_pos += 1;
        Some(((self.data[byte_idx] >> bit_idx) & 1) as u32)
    }

    fn read_bits(&mut self, count: usize) -> Option<u32> {
        let mut val = 0u32;
        for _ in 0..count {
            val = (val << 1) | self.read_bit()?;
        }
        Some(val)
    }

    fn read_ue(&mut self) -> Option<u32> {
        let mut zeros = 0usize;
        while self.read_bit()? == 0 {
            zeros += 1;
            if zeros > 31 {
                return None;
            }
        }
        if zeros == 0 {
            return Some(0);
        }
        let suffix = self.read_bits(zeros)?;
        Some(((1u32 << zeros) - 1) + suffix)
    }

    fn read_se(&mut self) -> Option<i32> {
        let code = self.read_ue()?;
        let val = code.div_ceil(2) as i32;
        Some(if code % 2 == 0 { -val } else { val })
    }
}

/// 解析 ISO/IEC 14496-15 `HEVCDecoderConfigurationRecord`，提取 NALU 长度字节数、Annex-B VPS+SPS+PPS 与画面宽高。
pub fn parse_hevc_decoder_config(data: &[u8]) -> Option<AvcDecoderConfig> {
    if data.len() < 23 {
        return None;
    }
    let nal_length_size = ((data[21] & 0x03) as usize) + 1;
    let num_arrays = data[22] as usize;
    let mut pos = 23usize;
    let mut out = Vec::new();
    let mut dims = None;

    for _ in 0..num_arrays {
        if pos + 3 > data.len() {
            break;
        }
        let nal_type = data[pos] & 0x3f;
        let num_nalus = u16::from_be_bytes([data[pos + 1], data[pos + 2]]) as usize;
        pos += 3;
        for _ in 0..num_nalus {
            if pos + 2 > data.len() {
                break;
            }
            let len = u16::from_be_bytes([data[pos], data[pos + 1]]) as usize;
            pos += 2;
            if pos + len > data.len() {
                break;
            }
            let nalu = &data[pos..pos + len];
            if nal_type == 33 && dims.is_none() {
                dims = parse_hevc_sps_dimensions(nalu);
            }
            out.extend_from_slice(&[0, 0, 0, 1]);
            out.extend_from_slice(nalu);
            pos += len;
        }
    }
    if out.is_empty() {
        return None;
    }
    Some((nal_length_size, out, dims))
}

/// 从 HEVC SPS NALU 解析精确画面宽高（含一致性裁剪窗口）。
fn parse_hevc_sps_dimensions(sps_nalu: &[u8]) -> Option<(u32, u32)> {
    if sps_nalu.len() < 4 {
        return None;
    }
    let mut rbsp = Vec::with_capacity(sps_nalu.len());
    let mut i = 2usize; // 跳过 2 字节 HEVC NALU 头
    while i < sps_nalu.len() {
        if i + 2 < sps_nalu.len()
            && sps_nalu[i] == 0
            && sps_nalu[i + 1] == 0
            && sps_nalu[i + 2] == 3
        {
            rbsp.push(0);
            rbsp.push(0);
            i += 3;
        } else {
            rbsp.push(sps_nalu[i]);
            i += 1;
        }
    }
    let mut br = BitReader::new(&rbsp);
    let _vps_id = br.read_bits(4)?;
    let max_sub_layers_minus1 = br.read_bits(3)? as usize;
    let _temporal_id_nesting = br.read_bits(1)?;

    // profile_tier_level(1, max_sub_layers_minus1)
    let _general_profile_space = br.read_bits(2)?;
    let _general_tier_flag = br.read_bits(1)?;
    let _general_profile_idc = br.read_bits(5)?;
    let _compat_flags = br.read_bits(32)?;
    let _constraint_hi = br.read_bits(32)?;
    let _constraint_lo = br.read_bits(16)?;
    let _general_level_idc = br.read_bits(8)?;

    let mut sub_profile_present = vec![false; max_sub_layers_minus1];
    let mut sub_level_present = vec![false; max_sub_layers_minus1];
    for idx in 0..max_sub_layers_minus1 {
        sub_profile_present[idx] = br.read_bits(1)? != 0;
        sub_level_present[idx] = br.read_bits(1)? != 0;
    }
    if max_sub_layers_minus1 > 0 {
        for _ in max_sub_layers_minus1..8 {
            let _reserved = br.read_bits(2)?;
        }
    }
    for idx in 0..max_sub_layers_minus1 {
        if sub_profile_present[idx] {
            let _ = br.read_bits(32)?;
            let _ = br.read_bits(32)?;
            let _ = br.read_bits(24)?;
        }
        if sub_level_present[idx] {
            let _ = br.read_bits(8)?;
        }
    }

    let _sps_id = br.read_ue()?;
    let chroma_format_idc = br.read_ue()?;
    if chroma_format_idc == 3 {
        let _separate_colour_plane = br.read_bits(1)?;
    }
    let pic_w = br.read_ue()?;
    let pic_h = br.read_ue()?;
    let conformance_window_flag = br.read_bits(1)?;
    let (mut crop_l, mut crop_r, mut crop_t, mut crop_b) = (0u32, 0u32, 0u32, 0u32);
    if conformance_window_flag != 0 {
        crop_l = br.read_ue()?;
        crop_r = br.read_ue()?;
        crop_t = br.read_ue()?;
        crop_b = br.read_ue()?;
    }
    let sub_w = if chroma_format_idc == 1 || chroma_format_idc == 2 {
        2
    } else {
        1
    };
    let sub_h = if chroma_format_idc == 1 { 2 } else { 1 };
    let w = pic_w.saturating_sub((crop_l + crop_r) * sub_w);
    let h = pic_h.saturating_sub((crop_t + crop_b) * sub_h);
    if w >= 16 && h >= 16 && w <= 8192 && h <= 8192 {
        Some((w, h))
    } else {
        None
    }
}

fn annex_b_contains_idr(data: &[u8], is_hevc: bool) -> bool {
    let mut i = 0usize;
    while i + 4 < data.len() {
        let start_len = if data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 1 {
            3
        } else if i + 5 <= data.len()
            && data[i] == 0
            && data[i + 1] == 0
            && data[i + 2] == 0
            && data[i + 3] == 1
        {
            4
        } else {
            i += 1;
            continue;
        };
        let hdr = data[i + start_len];
        if is_hevc {
            let nal_type = (hdr >> 1) & 0x3f;
            if (19..=21).contains(&nal_type) {
                return true;
            }
        } else {
            let nal_type = hdr & 0x1f;
            if nal_type == 5 {
                return true;
            }
        }
        i += start_len + 1;
    }
    false
}

fn annex_b_contains_sps(data: &[u8], is_hevc: bool) -> bool {
    let mut i = 0usize;
    while i + 4 < data.len() {
        let start_len = if data[i] == 0 && data[i + 1] == 0 && data[i + 2] == 1 {
            3
        } else if i + 5 <= data.len()
            && data[i] == 0
            && data[i + 1] == 0
            && data[i + 2] == 0
            && data[i + 3] == 1
        {
            4
        } else {
            i += 1;
            continue;
        };
        let hdr = data[i + start_len];
        if is_hevc {
            let nal_type = (hdr >> 1) & 0x3f;
            if nal_type == 33 {
                return true;
            }
        } else {
            let nal_type = hdr & 0x1f;
            if nal_type == 7 {
                return true;
            }
        }
        i += start_len + 1;
    }
    false
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn converts_avcc_to_annex_b_and_parses_aac_asc() {
        // AVCDecoderConfigurationRecord with 1 dummy SPS + 1 dummy PPS
        let avcc_cfg = [
            1u8, 0x64, 0x00, 0x1f, 0xff, // version, profile, compat, level, nalLen=4
            0xe1, 0x00, 0x04, 0x67, 0x64, 0x00, 0x1f, // 1 SPS (4 bytes)
            0x01, 0x00, 0x03, 0x68, 0xee, 0x3c, // 1 PPS (3 bytes)
        ];
        let (nal_len, annex, _) = parse_avc_decoder_config(&avcc_cfg).unwrap();
        assert_eq!(nal_len, 4);
        assert_eq!(
            annex,
            vec![
                0, 0, 0, 1, 0x67, 0x64, 0x00, 0x1f, 0, 0, 0, 1, 0x68, 0xee, 0x3c
            ]
        );

        let body = [0, 0, 0, 3, 0x65, 0x88, 0x84];
        let mut out = Vec::new();
        assert_eq!(append_avcc_to_annex_b(&body, 4, &mut out), 1);
        assert_eq!(out, vec![0, 0, 0, 1, 0x65, 0x88, 0x84]);

        // AAC-LC 48000 Hz stereo ASC = 0x11 0x90
        assert_eq!(
            parse_aac_audio_specific_config(&[0x11, 0x90]),
            Some((48000, 2))
        );
        // AAC-LC 44100 Hz mono ASC = 0x12 0x08
        assert_eq!(
            parse_aac_audio_specific_config(&[0x12, 0x08]),
            Some((44100, 1))
        );
    }

    #[test]
    fn resamples_mono_to_48k_stereo_and_computes_rms() {
        let mono_24k = vec![10000i16; 480];
        let stereo_48k = resample_to_48k_stereo(&mono_24k, 24000, 1);
        assert_eq!(stereo_48k.len(), 960 * 2);
        let lvl = compute_rms_level(&stereo_48k);
        assert!(lvl > 0.5 && lvl <= 1.0);
    }

    #[test]
    fn perf_config_sanitizes_bounds() {
        let mut cfg = RtmpPerfConfig {
            hwaccel: "INVALID".to_owned(),
            threads: 99,
            low_latency: true,
            buffer_ms: 5000,
            max_fps: 120,
            scale_preset: "4k".to_owned(),
            local_audio_mute: true,
        };
        cfg.sanitize();
        assert_eq!(cfg.hwaccel, "auto");
        assert_eq!(cfg.threads, 16);
        assert_eq!(cfg.buffer_ms, 1000);
        assert_eq!(cfg.max_fps, 60);
        assert_eq!(cfg.scale_preset, "source");
    }

    #[test]
    fn parses_enhanced_rtmp_avc1_and_builds_fallback_aac_asc() {
        let mut pipe = NativeRtmpPipeline::new("g_ex".to_owned(), RtmpPerfConfig::default(), None);
        // Enhanced RTMP SequenceStart (0x90 = ex|keyframe|seq_start) + FourCC "avc1"
        let mut seq_start = vec![0x90u8, b'a', b'v', b'c', b'1'];
        seq_start.extend_from_slice(&[
            1, 0x64, 0x00, 0x1f, 0xff, 0xe1, 0x00, 0x04, 0x67, 0x64, 0x00, 0x1f, 0x01, 0x00, 0x03,
            0x68, 0xee, 0x3c,
        ]);
        pipe.push_video_tag(0, &seq_start);
        assert!(!pipe.sps_pps_annex_b.is_empty());
        assert_eq!(pipe.nal_length_size, 4);

        let asc = build_aac_lc_asc(48000, 2);
        assert_eq!(parse_aac_audio_specific_config(&asc), Some((48000, 2)));
        let asc_mono = build_aac_lc_asc(44100, 1);
        assert_eq!(parse_aac_audio_specific_config(&asc_mono), Some((44100, 1)));
    }

    #[test]
    fn parses_enhanced_rtmp_hevc_hvc1_sequence_and_frame() {
        let mut pipe =
            NativeRtmpPipeline::new("g_hevc".to_owned(), RtmpPerfConfig::default(), None);
        // 最小合法 HEVCDecoderConfigurationRecord（23 字节头 + 1 个 VPS 数组）
        let mut hvcc = vec![0u8; 23];
        hvcc[0] = 1;
        hvcc[21] = 0xff; // nal_length_size = 4
        hvcc[22] = 1; // num_arrays = 1
        hvcc.push(32); // VPS
        hvcc.extend_from_slice(&1u16.to_be_bytes());
        hvcc.extend_from_slice(&4u16.to_be_bytes());
        hvcc.extend_from_slice(&[0x40, 0x01, 0x0c, 0x01]);

        let mut seq_start = vec![0x90u8, b'h', b'v', b'c', b'1'];
        seq_start.extend_from_slice(&hvcc);
        pipe.push_video_tag(0, &seq_start);
        assert!(!pipe.hevc_vps_sps_pps_annex_b.is_empty());
        assert_eq!(pipe.hevc_nal_length_size, 4);
    }
}
