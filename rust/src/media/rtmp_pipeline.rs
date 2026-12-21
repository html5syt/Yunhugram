//! 基于 FFmpeg 的高性能 RTMP 音视频硬件加速解码与平滑送帧管线。
//! 将 RTMP 接收与解码彻底解耦：网络协程仅向有界通道投递 FLV 数据包，
//! 独立后台线程驱动 FFmpeg 输出原生 BGRA 画面与 48kHz PCM 音频直达桥接层。
use crate::{
    media::ffmpeg::{
        configure_background_command, pick_best_hwaccel, probe_ffmpeg_capabilities,
        resolve_ffmpeg_path,
    },
    rtmp_bridge::RtmpBridgeSender,
};
use serde::{Deserialize, Serialize};
use std::{
    collections::VecDeque,
    io::{Read, Write},
    path::PathBuf,
    process::{Child, Command, Stdio},
    sync::{
        Arc, Condvar, Mutex,
        atomic::{AtomicBool, AtomicU32, AtomicU64, Ordering},
        mpsc::{self, SyncSender},
    },
    thread::{self, JoinHandle},
    time::{Duration, Instant},
};

/// RTMP 媒体管线性能与音频控制参数。
#[derive(Clone, Debug, Serialize, Deserialize, PartialEq, Eq)]
#[serde(default)]
pub struct RtmpPerfConfig {
    /// 硬件解码器选择："auto" | "none" | "d3d11va" | "cuda" | "qsv" | "dxva2" | "videotoolbox" | "vaapi"
    pub hwaccel: String,
    /// 解码线程数：0 表示自动，1..=16 指定具体线程数
    pub threads: u8,
    /// 低延迟解码模式（开启时启用无缓冲与低延迟参数，关闭时允许解码器内部平滑缓冲）
    pub low_latency: bool,
    /// 平滑缓冲时长（毫秒，0 表示解码即送出，50..=1000 表示按帧间隔平滑缓冲防卡顿）
    pub buffer_ms: u32,
    /// 最大输出帧率限制（0 表示跟随推流源帧率，否则限制在 15..=60）
    pub max_fps: u8,
    /// 输出分辨率缩放预设："source"（不限制分辨率） | "1080p" | "720p"
    pub scale_preset: String,
    /// 自定义 FFmpeg 可执行路径（留空则自动查找）
    pub ffmpeg_path: String,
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
            ffmpeg_path: String::new(),
            local_audio_mute: true,
        }
    }
}

impl RtmpPerfConfig {
    /// 将所有性能参数裁剪到合法范围，防止异常输入影响解码进程启动。
    pub fn sanitize(&mut self) {
        let hw = self.hwaccel.trim().to_ascii_lowercase();
        self.hwaccel = match hw.as_str() {
            "" | "auto" => "auto".to_owned(),
            "none" | "off" | "software" => "none".to_owned(),
            "d3d11va" | "cuda" | "qsv" | "dxva2" | "videotoolbox" | "vaapi" | "vdpau" => hw,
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
        self.ffmpeg_path = self.ffmpeg_path.trim().to_owned();
    }
}

struct FlvTag {
    tag_type: u8,
    timestamp_ms: u32,
    payload: Vec<u8>,
}

struct VideoWorker {
    tx: SyncSender<FlvTag>,
    stop: Arc<AtomicBool>,
    out_w: u32,
    out_h: u32,
    hw_failed_zero_frames: Arc<AtomicBool>,
    handles: Vec<JoinHandle<()>>,
}

impl VideoWorker {
    fn shutdown(mut self) {
        self.stop.store(true, Ordering::Relaxed);
        drop(self.tx);
        for h in self.handles.drain(..) {
            let _ = h.join();
        }
    }
}

struct AudioWorker {
    tx: SyncSender<FlvTag>,
    stop: Arc<AtomicBool>,
    handles: Vec<JoinHandle<()>>,
}

impl AudioWorker {
    fn shutdown(mut self) {
        self.stop.store(true, Ordering::Relaxed);
        drop(self.tx);
        for h in self.handles.drain(..) {
            let _ = h.join();
        }
    }
}

#[derive(Default)]
struct PreviewFrameSlot {
    width: u32,
    height: u32,
    bgra: Vec<u8>,
}

/// 跨线程按需读取最新预览图的轻量句柄（未打开预览窗口时零开销）。
#[derive(Clone)]
pub struct RtmpPreviewHandle {
    slot: Arc<Mutex<PreviewFrameSlot>>,
    deadline_ms: Arc<AtomicU64>,
}

impl RtmpPreviewHandle {
    pub fn read_preview_image(&self) -> Vec<u8> {
        let now_ms = monotonic_ms();
        self.deadline_ms
            .store(now_ms.saturating_add(2500), Ordering::Relaxed);
        let Ok(slot) = self.slot.lock() else {
            return Vec::new();
        };
        if slot.width == 0 || slot.height == 0 || slot.bgra.is_empty() {
            return Vec::new();
        }
        encode_bgra_to_preview_bmp(&slot.bgra, slot.width, slot.height)
    }
}

/// 单个推流会话对应的 FFmpeg 音视频解码管线。
pub struct FfmpegRtmpPipeline {
    chat_id: String,
    config: RtmpPerfConfig,
    ffmpeg_bin: Option<PathBuf>,
    picked_hwaccel: Option<String>,
    force_software: bool,
    bridge_tx: Option<RtmpBridgeSender>,
    meta_dims: Option<(u32, u32)>,
    sps_dims: Option<(u32, u32)>,
    video_seq_header: Option<Vec<u8>>,
    audio_seq_header: Option<Vec<u8>>,
    video_worker: Option<VideoWorker>,
    audio_worker: Option<AudioWorker>,
    preview_slot: Arc<Mutex<PreviewFrameSlot>>,
    preview_deadline_ms: Arc<AtomicU64>,
    audio_level_bits: Arc<AtomicU32>,
    decoded_video_frames: Arc<AtomicU64>,
}

impl FfmpegRtmpPipeline {
    pub fn new(
        chat_id: String,
        mut config: RtmpPerfConfig,
        bridge_tx: Option<RtmpBridgeSender>,
    ) -> Self {
        config.sanitize();
        let custom = if config.ffmpeg_path.is_empty() {
            None
        } else {
            Some(config.ffmpeg_path.as_str())
        };
        let caps = probe_ffmpeg_capabilities(custom);
        let ffmpeg_bin = resolve_ffmpeg_path(custom);
        let picked_hwaccel = pick_best_hwaccel(&config.hwaccel, &caps.hwaccels);
        Self {
            chat_id,
            config,
            ffmpeg_bin,
            picked_hwaccel,
            force_software: false,
            bridge_tx,
            meta_dims: None,
            sps_dims: None,
            video_seq_header: None,
            audio_seq_header: None,
            video_worker: None,
            audio_worker: None,
            preview_slot: Arc::new(Mutex::new(PreviewFrameSlot::default())),
            preview_deadline_ms: Arc::new(AtomicU64::new(0)),
            audio_level_bits: Arc::new(AtomicU32::new(0)),
            decoded_video_frames: Arc::new(AtomicU64::new(0)),
        }
    }

    pub fn set_metadata_dims(&mut self, w: u32, h: u32) {
        if w >= 16 && h >= 16 {
            self.meta_dims = Some((w, h));
        }
    }

    pub fn preview_handle(&self) -> RtmpPreviewHandle {
        RtmpPreviewHandle {
            slot: self.preview_slot.clone(),
            deadline_ms: self.preview_deadline_ms.clone(),
        }
    }

    /// 推入一条 FLV 视频数据包，异步交由 FFmpeg 解码并直出桥接层。
    pub fn push_video_tag(&mut self, ts_ms: u32, payload: &[u8]) -> Option<(u32, u32)> {
        if payload.len() < 2 {
            return None;
        }
        let codec_id = payload[0] & 0x0f;
        let is_avc_seq = codec_id == 7 && payload.len() >= 5 && payload[1] == 0;
        if is_avc_seq {
            self.video_seq_header = Some(payload.to_vec());
            if let Some(dims) = parse_avcc_dimensions(payload) {
                self.sps_dims = Some(dims);
            }
            let (out_w, out_h) = self.target_output_dims();
            let need_respawn = self
                .video_worker
                .as_ref()
                .is_none_or(|w| w.out_w != out_w || w.out_h != out_h);
            if need_respawn {
                self.spawn_video_worker(out_w, out_h);
            } else if let Some(w) = &self.video_worker {
                let _ = w.tx.send(FlvTag {
                    tag_type: 9,
                    timestamp_ms: ts_ms,
                    payload: payload.to_vec(),
                });
            }
            return self.video_worker.as_ref().map(|w| (w.out_w, w.out_h));
        }

        // 若硬件解码启动后零帧退出，自动回退一次软件解码，避免黑屏。
        if !self.force_software
            && self
                .video_worker
                .as_ref()
                .is_some_and(|w| w.hw_failed_zero_frames.load(Ordering::Relaxed))
        {
            self.force_software = true;
            let (out_w, out_h) = self.target_output_dims();
            self.spawn_video_worker(out_w, out_h);
        }

        if self.video_worker.is_none() {
            let (out_w, out_h) = self.target_output_dims();
            self.spawn_video_worker(out_w, out_h);
        }

        if let Some(w) = &self.video_worker {
            let _ = w.tx.try_send(FlvTag {
                tag_type: 9,
                timestamp_ms: ts_ms,
                payload: payload.to_vec(),
            });
            return Some((w.out_w, w.out_h));
        }
        None
    }

    /// 推入一条 FLV 音频数据包，异步交由 FFmpeg 解码为 48kHz 双声道 PCM 直出桥接层。
    pub fn push_audio_tag(&mut self, ts_ms: u32, payload: &[u8]) -> (u32, u8, f32) {
        if payload.is_empty() {
            return (48000, 2, 0.0);
        }
        let sound_fmt = payload[0] >> 4;
        let is_aac_seq = sound_fmt == 10 && payload.len() >= 2 && payload[1] == 0;
        if is_aac_seq {
            self.audio_seq_header = Some(payload.to_vec());
        }
        if self.audio_worker.is_none() {
            self.spawn_audio_worker();
        }
        if let Some(w) = &self.audio_worker {
            let tag = FlvTag {
                tag_type: 8,
                timestamp_ms: ts_ms,
                payload: payload.to_vec(),
            };
            if is_aac_seq {
                let _ = w.tx.send(tag);
            } else {
                let _ = w.tx.try_send(tag);
            }
        }
        let level = f32::from_bits(self.audio_level_bits.load(Ordering::Relaxed));
        (48000, 2, level)
    }

    fn target_output_dims(&self) -> (u32, u32) {
        let (sw, sh) = self.sps_dims.or(self.meta_dims).unwrap_or((1280, 720));
        compute_output_dims(sw, sh, &self.config.scale_preset)
    }

    fn spawn_video_worker(&mut self, out_w: u32, out_h: u32) {
        if let Some(old) = self.video_worker.take() {
            old.shutdown();
        }
        let Some(ffmpeg) = self.ffmpeg_bin.clone() else {
            return;
        };
        let hw = if self.force_software {
            None
        } else {
            self.picked_hwaccel.clone()
        };

        let mut cmd = Command::new(&ffmpeg);
        configure_background_command(&mut cmd);
        cmd.args(["-hide_banner", "-loglevel", "error"]);
        if self.config.low_latency {
            cmd.args([
                "-fflags",
                "discardcorrupt",
                "-flags",
                "low_delay",
                "-probesize",
                "32768",
                "-analyzeduration",
                "50000",
            ]);
        }
        if self.config.threads > 0 {
            cmd.args(["-threads", &self.config.threads.to_string()]);
        }
        if let Some(ref accel) = hw {
            cmd.args(["-hwaccel", accel]);
        }
        cmd.args(["-f", "flv", "-i", "pipe:0", "-an", "-sn", "-dn"]);

        let mut filters = Vec::new();
        if self.config.max_fps > 0 {
            filters.push(format!("fps={}", self.config.max_fps));
        }
        filters.push(format!("scale={out_w}:{out_h}:flags=fast_bilinear"));
        cmd.args(["-vf", &filters.join(",")]);
        cmd.args([
            "-fps_mode",
            "passthrough",
            "-flush_packets",
            "1",
            "-f",
            "rawvideo",
            "-pix_fmt",
            "bgra",
            "pipe:1",
        ]);
        cmd.stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null());

        let Ok(mut child) = cmd.spawn() else {
            return;
        };
        let Some(mut stdin) = child.stdin.take() else {
            let _ = child.kill();
            return;
        };
        let Some(mut stdout) = child.stdout.take() else {
            let _ = child.kill();
            return;
        };

        let (tx, rx) = mpsc::sync_channel::<FlvTag>(64);
        let stop = Arc::new(AtomicBool::new(false));
        let hw_failed_zero = Arc::new(AtomicBool::new(false));
        let seq_header = self.video_seq_header.clone();
        let stop_w = stop.clone();

        // 写入线程：向 FFmpeg stdin 持续写入标准 FLV 封装流。
        let child_arc: Arc<Mutex<Option<Child>>> = Arc::new(Mutex::new(Some(child)));
        let child_for_writer = child_arc.clone();
        let writer_handle = thread::spawn(move || {
            let header = build_flv_header(true, false);
            if stdin.write_all(&header).is_err() {
                return;
            }
            if let Some(seq) = seq_header
                && write_flv_tag(&mut stdin, 9, 0, &seq).is_err()
            {
                return;
            }
            while !stop_w.load(Ordering::Relaxed) {
                match rx.recv() {
                    Ok(tag) => {
                        if write_flv_tag(&mut stdin, tag.tag_type, tag.timestamp_ms, &tag.payload)
                            .is_err()
                        {
                            break;
                        }
                    }
                    Err(_) => break,
                }
            }
            drop(stdin);
            if let Ok(mut guard) = child_for_writer.lock()
                && let Some(mut c) = guard.take()
            {
                let _ = c.kill();
                let _ = c.wait();
            }
        });

        let frame_bytes = (out_w as usize) * (out_h as usize) * 4;
        let chat_id = self.chat_id.clone();
        let bridge_tx = self.bridge_tx.clone();
        let preview_slot = self.preview_slot.clone();
        let preview_deadline = self.preview_deadline_ms.clone();
        let decoded_counter = self.decoded_video_frames.clone();
        let stop_r = stop.clone();
        let hw_used = hw.is_some();
        let hw_failed_r = hw_failed_zero.clone();
        let buffer_ms = self.config.buffer_ms;

        // 当用户配置了平滑缓冲时长时，用独立定时队列按帧送出以抑制网络抖动卡顿。
        let mut handles = vec![writer_handle];
        let jitter_queue = if buffer_ms > 0 {
            let q = Arc::new((
                Mutex::new(VecDeque::<(Instant, Vec<u8>)>::with_capacity(32)),
                Condvar::new(),
            ));
            let q_pacer = q.clone();
            let stop_p = stop.clone();
            let bridge_p = bridge_tx.clone();
            let chat_p = chat_id.clone();
            let pacer_handle = thread::spawn(move || {
                let (lock, cvar) = &*q_pacer;
                loop {
                    let mut guard = match lock.lock() {
                        Ok(g) => g,
                        Err(_) => break,
                    };
                    while guard.is_empty() && !stop_p.load(Ordering::Relaxed) {
                        guard = match cvar.wait_timeout(guard, Duration::from_millis(50)) {
                            Ok((g, _)) => g,
                            Err(_) => return,
                        };
                    }
                    if stop_p.load(Ordering::Relaxed) && guard.is_empty() {
                        break;
                    }
                    if let Some((due, _)) = guard.front() {
                        let now = Instant::now();
                        if *due > now {
                            let wait = due.saturating_duration_since(now);
                            let _ = cvar.wait_timeout(guard, wait);
                            continue;
                        }
                    }
                    if let Some((_, frame)) = guard.pop_front() {
                        drop(guard);
                        if let Some(ref btx) = bridge_p {
                            btx.publish_video(&chat_p, out_w, out_h, &frame);
                        }
                    }
                }
            });
            handles.push(pacer_handle);
            Some(q)
        } else {
            None
        };

        // 读取线程：从 FFmpeg stdout 零拷贝整帧读取 BGRA 画面。
        let reader_handle = thread::spawn(move || {
            let mut local_frames = 0u64;
            let mut buf = vec![0u8; frame_bytes];
            while !stop_r.load(Ordering::Relaxed) {
                if stdout.read_exact(&mut buf).is_err() {
                    break;
                }
                local_frames += 1;
                decoded_counter.fetch_add(1, Ordering::Relaxed);

                let now_ms = monotonic_ms();
                if (local_frames == 1 || now_ms <= preview_deadline.load(Ordering::Relaxed))
                    && let Ok(mut slot) = preview_slot.lock()
                {
                    slot.width = out_w;
                    slot.height = out_h;
                    slot.bgra.clear();
                    slot.bgra.extend_from_slice(&buf);
                }

                if let Some(ref q) = jitter_queue {
                    let (lock, cvar) = &**q;
                    if let Ok(mut guard) = lock.lock() {
                        while guard.len() >= 30 {
                            guard.pop_front();
                        }
                        guard.push_back((
                            Instant::now() + Duration::from_millis(buffer_ms as u64),
                            buf.clone(),
                        ));
                        cvar.notify_one();
                    }
                } else if let Some(ref btx) = bridge_tx {
                    btx.publish_video(&chat_id, out_w, out_h, &buf);
                }
            }
            if hw_used && local_frames == 0 && !stop_r.load(Ordering::Relaxed) {
                hw_failed_r.store(true, Ordering::Relaxed);
            }
            if let Some(ref q) = jitter_queue {
                q.1.notify_all();
            }
        });
        handles.push(reader_handle);

        self.video_worker = Some(VideoWorker {
            tx,
            stop,
            out_w,
            out_h,
            hw_failed_zero_frames: hw_failed_zero,
            handles,
        });
    }

    fn spawn_audio_worker(&mut self) {
        if let Some(old) = self.audio_worker.take() {
            old.shutdown();
        }
        let Some(ffmpeg) = self.ffmpeg_bin.clone() else {
            return;
        };

        let mut cmd = Command::new(&ffmpeg);
        configure_background_command(&mut cmd);
        cmd.args([
            "-hide_banner",
            "-loglevel",
            "error",
            "-fflags",
            "discardcorrupt",
            "-probesize",
            "16384",
            "-analyzeduration",
            "50000",
            "-f",
            "flv",
            "-i",
            "pipe:0",
            "-vn",
            "-sn",
            "-dn",
            "-f",
            "s16le",
            "-ar",
            "48000",
            "-ac",
            "2",
            "-flush_packets",
            "1",
            "pipe:1",
        ]);
        cmd.stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null());

        let Ok(mut child) = cmd.spawn() else {
            return;
        };
        let Some(mut stdin) = child.stdin.take() else {
            let _ = child.kill();
            return;
        };
        let Some(mut stdout) = child.stdout.take() else {
            let _ = child.kill();
            return;
        };

        let (tx, rx) = mpsc::sync_channel::<FlvTag>(128);
        let stop = Arc::new(AtomicBool::new(false));
        let seq_header = self.audio_seq_header.clone();
        let stop_w = stop.clone();

        let child_arc: Arc<Mutex<Option<Child>>> = Arc::new(Mutex::new(Some(child)));
        let child_for_writer = child_arc.clone();
        let writer_handle = thread::spawn(move || {
            let header = build_flv_header(false, true);
            if stdin.write_all(&header).is_err() {
                return;
            }
            if let Some(seq) = seq_header
                && write_flv_tag(&mut stdin, 8, 0, &seq).is_err()
            {
                return;
            }
            while !stop_w.load(Ordering::Relaxed) {
                match rx.recv() {
                    Ok(tag) => {
                        if write_flv_tag(&mut stdin, tag.tag_type, tag.timestamp_ms, &tag.payload)
                            .is_err()
                        {
                            break;
                        }
                    }
                    Err(_) => break,
                }
            }
            drop(stdin);
            if let Ok(mut guard) = child_for_writer.lock()
                && let Some(mut c) = guard.take()
            {
                let _ = c.kill();
                let _ = c.wait();
            }
        });

        let chat_id = self.chat_id.clone();
        let bridge_tx = self.bridge_tx.clone();
        let level_bits = self.audio_level_bits.clone();
        let stop_r = stop.clone();

        // 每次读取 20ms（960 帧 * 2 声道 * 2 字节 = 3840 字节）并计算实时音量。
        let reader_handle = thread::spawn(move || {
            let mut raw = [0u8; 3840];
            let mut pcm = vec![0i16; 1920];
            while !stop_r.load(Ordering::Relaxed) {
                if stdout.read_exact(&mut raw).is_err() {
                    break;
                }
                let mut sum_sq = 0f64;
                for (i, chunk) in raw.as_chunks::<2>().0.iter().enumerate() {
                    let s = i16::from_le_bytes([chunk[0], chunk[1]]);
                    pcm[i] = s;
                    let norm = (s as f64) / 32768.0;
                    sum_sq += norm * norm;
                }
                let rms = ((sum_sq / pcm.len() as f64).sqrt() as f32).clamp(0.0, 1.0);
                level_bits.store(rms.to_bits(), Ordering::Relaxed);
                if let Some(ref btx) = bridge_tx {
                    btx.publish_audio(&chat_id, 48000, 2, &pcm);
                }
            }
        });

        self.audio_worker = Some(AudioWorker {
            tx,
            stop,
            handles: vec![writer_handle, reader_handle],
        });
    }
}

impl Drop for FfmpegRtmpPipeline {
    fn drop(&mut self) {
        if let Some(w) = self.video_worker.take() {
            w.shutdown();
        }
        if let Some(w) = self.audio_worker.take() {
            w.shutdown();
        }
    }
}

fn build_flv_header(has_video: bool, has_audio: bool) -> [u8; 13] {
    let flags = (if has_video { 0x01 } else { 0 }) | (if has_audio { 0x04 } else { 0 });
    [
        b'F', b'L', b'V', 1, flags, 0, 0, 0, 9, // header size = 9
        0, 0, 0, 0, // PreviousTagSize0 = 0
    ]
}

fn write_flv_tag<W: Write>(
    w: &mut W,
    tag_type: u8,
    ts_ms: u32,
    payload: &[u8],
) -> std::io::Result<()> {
    let len = payload.len();
    let mut hdr = [0u8; 11];
    hdr[0] = tag_type;
    hdr[1] = ((len >> 16) & 0xff) as u8;
    hdr[2] = ((len >> 8) & 0xff) as u8;
    hdr[3] = (len & 0xff) as u8;
    hdr[4] = ((ts_ms >> 16) & 0xff) as u8;
    hdr[5] = ((ts_ms >> 8) & 0xff) as u8;
    hdr[6] = (ts_ms & 0xff) as u8;
    hdr[7] = ((ts_ms >> 24) & 0xff) as u8;
    w.write_all(&hdr)?;
    w.write_all(payload)?;
    let prev = (11 + len) as u32;
    w.write_all(&prev.to_be_bytes())?;
    w.flush()
}

/// 根据用户选择的缩放预设计算偶数对齐的输出分辨率。
pub fn compute_output_dims(src_w: u32, src_h: u32, preset: &str) -> (u32, u32) {
    let sw = src_w.max(16);
    let sh = src_h.max(16);
    let (max_long, max_short) = match preset {
        "1080p" => (1920u32, 1080u32),
        "720p" => (1280u32, 720u32),
        _ => return ((sw & !1).max(2), (sh & !1).max(2)),
    };
    let (limit_w, limit_h) = if sw >= sh {
        (max_long, max_short)
    } else {
        (max_short, max_long)
    };
    if sw <= limit_w && sh <= limit_h {
        return ((sw & !1).max(2), (sh & !1).max(2));
    }
    let scale = (limit_w as f64 / sw as f64).min(limit_h as f64 / sh as f64);
    let ow = ((sw as f64 * scale).round() as u32 & !1).max(2);
    let oh = ((sh as f64 * scale).round() as u32 & !1).max(2);
    (ow, oh)
}

/// 将 BGRA 画面缩小至最大宽度 320px 并封装为标准 24 位 BMP（无需第三方编码库）。
pub fn encode_bgra_to_preview_bmp(bgra: &[u8], w: u32, h: u32) -> Vec<u8> {
    if w == 0 || h == 0 || bgra.len() < (w as usize) * (h as usize) * 4 {
        return Vec::new();
    }
    let max_w = 320u32;
    let (dw, dh) = if w > max_w {
        let nh = ((h as u64 * max_w as u64) / w as u64).max(2) as u32;
        (max_w, nh)
    } else {
        (w, h)
    };
    let row_bytes = (dw as usize) * 3;
    let row_stride = (row_bytes + 3) & !3;
    let pixel_bytes = row_stride * (dh as usize);
    let file_size = 54 + pixel_bytes;

    let mut out = vec![0u8; file_size];
    out[0] = b'B';
    out[1] = b'M';
    out[2..6].copy_from_slice(&(file_size as u32).to_le_bytes());
    out[10..14].copy_from_slice(&54u32.to_le_bytes());
    out[14..18].copy_from_slice(&40u32.to_le_bytes());
    out[18..22].copy_from_slice(&(dw as i32).to_le_bytes());
    out[22..26].copy_from_slice(&(dh as i32).to_le_bytes());
    out[26..28].copy_from_slice(&1u16.to_le_bytes());
    out[28..30].copy_from_slice(&24u16.to_le_bytes());
    out[34..38].copy_from_slice(&(pixel_bytes as u32).to_le_bytes());

    let sw = w as usize;
    let sh = h as usize;
    for y in 0..(dh as usize) {
        let sy = (y * sh) / (dh as usize);
        let dst_row = 54 + ((dh as usize) - 1 - y) * row_stride;
        for x in 0..(dw as usize) {
            let sx = (x * sw) / (dw as usize);
            let si = (sy * sw + sx) * 4;
            let di = dst_row + x * 3;
            out[di] = bgra[si];
            out[di + 1] = bgra[si + 1];
            out[di + 2] = bgra[si + 2];
        }
    }
    out
}

/// 从 FLV AVC Sequence Header（avcC）中的首条 SPS 解析真实画面宽高。
pub fn parse_avcc_dimensions(flv_payload: &[u8]) -> Option<(u32, u32)> {
    if flv_payload.len() < 13 || (flv_payload[0] & 0x0f) != 7 || flv_payload[1] != 0 {
        return None;
    }
    let avcc = &flv_payload[5..];
    if avcc.len() < 8 {
        return None;
    }
    let num_sps = avcc[5] & 0x1f;
    if num_sps == 0 {
        return None;
    }
    let sps_len = u16::from_be_bytes([avcc[6], avcc[7]]) as usize;
    if sps_len < 4 || avcc.len() < 8 + sps_len {
        return None;
    }
    let sps_nal = &avcc[8..8 + sps_len];
    parse_h264_sps_dimensions(sps_nal)
}

fn parse_h264_sps_dimensions(nal: &[u8]) -> Option<(u32, u32)> {
    if nal.len() < 4 || (nal[0] & 0x1f) != 7 {
        return None;
    }
    // 去除防竞争字节 0x00 0x00 0x03 -> 0x00 0x00
    let mut rbsp = Vec::with_capacity(nal.len());
    let mut i = 1;
    let mut zeros = 0u8;
    while i < nal.len() {
        let b = nal[i];
        if zeros == 2 && b == 0x03 {
            zeros = 0;
            i += 1;
            continue;
        }
        rbsp.push(b);
        zeros = if b == 0 { zeros.saturating_add(1) } else { 0 };
        i += 1;
    }
    let mut br = BitReader::new(&rbsp);
    let profile_idc = br.read_bits(8)?;
    let _constraints = br.read_bits(8)?;
    let _level_idc = br.read_bits(8)?;
    let _sps_id = br.read_ue()?;

    let mut chroma_format_idc = 1u32;
    if matches!(
        profile_idc,
        100 | 110 | 122 | 244 | 44 | 83 | 86 | 118 | 128 | 138 | 139 | 134
    ) {
        chroma_format_idc = br.read_ue()?;
        if chroma_format_idc == 3 {
            let _separate_colour_plane = br.read_bit()?;
        }
        let _bit_depth_luma = br.read_ue()?;
        let _bit_depth_chroma = br.read_ue()?;
        let _qpprime = br.read_bit()?;
        let scaling_present = br.read_bit()?;
        if scaling_present != 0 {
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
                        last_scale = if next_scale == 0 {
                            last_scale
                        } else {
                            next_scale
                        };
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
        let _delta_pic_order = br.read_bit()?;
        let _offset_non_ref = br.read_se()?;
        let _offset_top_bottom = br.read_se()?;
        let num_ref = br.read_ue()?;
        for _ in 0..num_ref.min(256) {
            let _ = br.read_se()?;
        }
    }
    let _max_num_ref_frames = br.read_ue()?;
    let _gaps_in_frame_num = br.read_bit()?;

    let pic_width_in_mbs_minus1 = br.read_ue()?;
    let pic_height_in_map_units_minus1 = br.read_ue()?;
    let frame_mbs_only_flag = br.read_bit()?;
    if frame_mbs_only_flag == 0 {
        let _mb_adaptive_frame_field = br.read_bit()?;
    }
    let _direct_8x8 = br.read_bit()?;
    let frame_cropping_flag = br.read_bit()?;
    let (crop_l, crop_r, crop_t, crop_b) = if frame_cropping_flag != 0 {
        (br.read_ue()?, br.read_ue()?, br.read_ue()?, br.read_ue()?)
    } else {
        (0, 0, 0, 0)
    };

    let (crop_unit_x, crop_unit_y) = match chroma_format_idc {
        0 => (1, 2 - frame_mbs_only_flag),
        1 => (2, 2 * (2 - frame_mbs_only_flag)),
        2 => (2, 2 - frame_mbs_only_flag),
        _ => (1, 2 - frame_mbs_only_flag),
    };

    let raw_w = (pic_width_in_mbs_minus1 + 1).saturating_mul(16);
    let raw_h = (pic_height_in_map_units_minus1 + 1)
        .saturating_mul(16)
        .saturating_mul(2 - frame_mbs_only_flag);
    let w = raw_w.saturating_sub((crop_l + crop_r).saturating_mul(crop_unit_x));
    let h = raw_h.saturating_sub((crop_t + crop_b).saturating_mul(crop_unit_y));
    if w >= 16 && h >= 16 && w <= 7680 && h <= 4320 {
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

    fn read_bits(&mut self, n: usize) -> Option<u32> {
        let mut val = 0u32;
        for _ in 0..n {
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
        Some(((1u32 << zeros) - 1).saturating_add(suffix))
    }

    fn read_se(&mut self) -> Option<i32> {
        let code = self.read_ue()?;
        let val = code.div_ceil(2);
        if code % 2 == 0 {
            Some(-(val as i32))
        } else {
            Some(val as i32)
        }
    }
}

fn monotonic_ms() -> u64 {
    static START: std::sync::OnceLock<Instant> = std::sync::OnceLock::new();
    START.get_or_init(Instant::now).elapsed().as_millis() as u64
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn computes_output_dims_correctly() {
        assert_eq!(compute_output_dims(1920, 1080, "source"), (1920, 1080));
        assert_eq!(compute_output_dims(2560, 1440, "1080p"), (1920, 1080));
        assert_eq!(compute_output_dims(1920, 1080, "720p"), (1280, 720));
        assert_eq!(compute_output_dims(1080, 1920, "720p"), (720, 1280));
        assert_eq!(compute_output_dims(640, 480, "720p"), (640, 480));
    }

    #[test]
    fn encodes_valid_bmp_preview() {
        let bgra = vec![200u8; 64 * 32 * 4];
        let bmp = encode_bgra_to_preview_bmp(&bgra, 64, 32);
        assert_eq!(&bmp[0..2], b"BM");
        assert!(bmp.len() > 54);
    }
}
