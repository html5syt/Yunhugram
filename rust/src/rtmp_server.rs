//! 本地单端口多房间 RTMP 1.0 推流接收服务（供 OBS 等外部直播软件推流转音视频通话摄像头画面）。
use crate::{
    media::rtmp_pipeline::{FfmpegRtmpPipeline, RtmpPerfConfig, RtmpPreviewHandle},
    rtmp_amf::{
        AmfValue, decode_amf0_all, encode_null, encode_number, encode_object, encode_string,
        parse_flv_video_header,
    },
    rtmp_bridge::{RtmpBridgeHub, RtmpBridgeSender},
    socket::{self, Updates},
};
use base64::Engine as _;
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    net::SocketAddr,
    path::PathBuf,
    sync::{Arc, Mutex},
    time::{Instant, SystemTime, UNIX_EPOCH},
};
use tokio::{
    io::{AsyncReadExt, AsyncWriteExt},
    net::{TcpListener, TcpStream},
    sync::oneshot,
    task::JoinHandle,
};

#[derive(Clone, Serialize, Deserialize)]
pub struct RtmpConfig {
    pub bind_ip: String,
    pub requested_port: u16,
    pub bitrate_kbps: u32,
    #[serde(default)]
    pub perf: RtmpPerfConfig,
}

impl Default for RtmpConfig {
    fn default() -> Self {
        Self {
            bind_ip: "127.0.0.1".to_owned(),
            requested_port: 0,
            bitrate_kbps: 2500,
            perf: RtmpPerfConfig::default(),
        }
    }
}

/// RTMP 服务与 FFmpeg 性能配置更新参数。
#[derive(Default)]
pub struct RtmpConfigureArgs<'a> {
    pub bind_ip: Option<&'a str>,
    pub port: Option<u16>,
    pub bitrate_kbps: Option<u32>,
    pub chat_id: Option<&'a str>,
    pub stream_key: Option<&'a str>,
    pub regenerate_key: bool,
    pub hwaccel: Option<&'a str>,
    pub threads: Option<u8>,
    pub low_latency: Option<bool>,
    pub buffer_ms: Option<u32>,
    pub max_fps: Option<u8>,
    pub scale_preset: Option<&'a str>,
    pub ffmpeg_path: Option<&'a str>,
    pub local_audio_mute: Option<bool>,
}

#[derive(Clone, Default)]
pub struct RoomStreamStats {
    pub publisher_connected: bool,
    pub width: u32,
    pub height: u32,
    pub fps: f64,
    pub bitrate_kbps: u32,
    pub video_frames: u64,
    pub audio_frames: u64,
    pub keyframes: u64,
    pub codec: String,
    pub audio_codec: String,
    pub audio_sample_rate: u32,
    pub audio_channels: u8,
    pub audio_level: f32,
    pub last_frame_ms: u64,
}

#[derive(Clone, Default, Serialize, Deserialize)]
struct PersistedRtmpConfig {
    bind_ip: String,
    requested_port: u16,
    bitrate_kbps: u32,
    #[serde(default)]
    room_keys: HashMap<String, String>,
    #[serde(default)]
    perf: RtmpPerfConfig,
}

struct RoomRoute {
    chat_id: String,
    room_id: String,
    stream_key: String,
    stats: RoomStreamStats,
    sps_pps: Vec<u8>,
    latest_video_frame: Vec<u8>,
    preview_handle: Option<RtmpPreviewHandle>,
}

/// 将外部 RTMP 推流伴音与本地麦克风 PCM 混合叠加，限幅防止削波失真。
#[allow(dead_code)]
pub fn mix_pcm_i16(mic: &[i16], rtmp: &[i16], mic_enabled: bool) -> Vec<i16> {
    if !mic_enabled {
        return rtmp.to_vec();
    }
    if rtmp.is_empty() {
        return mic.to_vec();
    }
    let len = mic.len().max(rtmp.len());
    let mut out = Vec::with_capacity(len);
    for i in 0..len {
        let a = *mic.get(i).unwrap_or(&0) as i32;
        let b = *rtmp.get(i).unwrap_or(&0) as i32;
        out.push((a + b).clamp(i16::MIN as i32, i16::MAX as i32) as i16);
    }
    out
}

struct SharedState {
    config: RtmpConfig,
    config_path: Option<PathBuf>,
    last_config_mtime: Option<SystemTime>,
    saved_room_keys: HashMap<String, String>,
    running: bool,
    bound_port: u16,
    bridge_port: u16,
    bridge_tx: Option<RtmpBridgeSender>,
    port_adjusted: bool,
    port_notice: String,
    rooms: HashMap<String, RoomRoute>,
    updates: Updates,
    generation: u64,
}

impl SharedState {
    fn status_json(&self, filter_chat_id: Option<&str>) -> Value {
        let rooms: Vec<Value> = self
            .rooms
            .values()
            .filter(|r| filter_chat_id.is_none_or(|id| r.chat_id == id))
            .map(|r| {
                let host = if self.config.bind_ip == "0.0.0.0" {
                    "127.0.0.1"
                } else {
                    self.config.bind_ip.as_str()
                };
                let port_part = if self.bound_port > 0 {
                    self.bound_port
                } else {
                    self.config.requested_port
                };
                let server_url = if port_part > 0 {
                    format!("rtmp://{host}:{port_part}/{}", r.chat_id)
                } else {
                    format!("rtmp://{host}/{}", r.chat_id)
                };
                json!({
                    "chatId": r.chat_id,
                    "roomId": r.room_id,
                    "serverUrl": server_url,
                    "streamKey": r.stream_key,
                    "publisherConnected": r.stats.publisher_connected,
                    "hasVideoInput": r.stats.publisher_connected && r.stats.video_frames > 0,
                    "hasAudioInput": r.stats.publisher_connected && r.stats.audio_frames > 0,
                    "width": r.stats.width,
                    "height": r.stats.height,
                    "fps": r.stats.fps,
                    "bitrateKbps": r.stats.bitrate_kbps,
                    "videoFrames": r.stats.video_frames,
                    "audioFrames": r.stats.audio_frames,
                    "keyframes": r.stats.keyframes,
                    "codec": r.stats.codec,
                    "audioCodec": r.stats.audio_codec,
                    "audioSampleRate": r.stats.audio_sample_rate,
                    "audioChannels": r.stats.audio_channels,
                    "audioLevel": r.stats.audio_level,
                    "lastFrameMs": r.stats.last_frame_ms,
                })
            })
            .collect();
        json!({
            "running": self.running,
            "bindIp": self.config.bind_ip,
            "requestedPort": self.config.requested_port,
            "boundPort": self.bound_port,
            "bridgePort": self.bridge_port,
            "portAdjusted": self.port_adjusted,
            "portNotice": self.port_notice,
            "bitrateKbps": self.config.bitrate_kbps,
            "hwaccel": self.config.perf.hwaccel,
            "decodeThreads": self.config.perf.threads,
            "lowLatency": self.config.perf.low_latency,
            "bufferMs": self.config.perf.buffer_ms,
            "maxFps": self.config.perf.max_fps,
            "scalePreset": self.config.perf.scale_preset,
            "ffmpegPath": self.config.perf.ffmpeg_path,
            "localAudioMute": self.config.perf.local_audio_mute,
            "activeCallCount": self.rooms.len(),
            "rooms": rooms,
        })
    }

    fn emit_status(&self) {
        let mut payload = self.status_json(None);
        if let Some(obj) = payload.as_object_mut() {
            obj.insert("@type".to_owned(), json!("updateRtmpStatus"));
            obj.insert("generation".to_owned(), json!(self.generation));
        }
        socket::publish(&self.updates, payload);
    }

    /// 原子化写入配置文件并记录修改时间，避免主窗口与独立通话窗口互相覆盖。
    fn save_config(&mut self) {
        let Some(path) = self.config_path.clone() else {
            return;
        };
        let mut keys = self.saved_room_keys.clone();
        for (cid, room) in &self.rooms {
            if !room.stream_key.is_empty() {
                keys.insert(cid.clone(), room.stream_key.clone());
            }
        }
        let persisted = PersistedRtmpConfig {
            bind_ip: self.config.bind_ip.clone(),
            requested_port: self.config.requested_port,
            bitrate_kbps: self.config.bitrate_kbps,
            room_keys: keys,
            perf: self.config.perf.clone(),
        };
        if let Some(parent) = path.parent()
            && !parent.as_os_str().is_empty()
        {
            let _ = std::fs::create_dir_all(parent);
        }
        if let Ok(bytes) = serde_json::to_vec_pretty(&persisted) {
            let tmp = path.with_extension(format!("json.{}.tmp", std::process::id()));
            let wrote = if std::fs::write(&tmp, &bytes).is_ok() {
                if std::fs::rename(&tmp, &path).is_ok() {
                    true
                } else {
                    let _ = std::fs::remove_file(&tmp);
                    std::fs::write(&path, &bytes).is_ok()
                }
            } else {
                std::fs::write(&path, &bytes).is_ok()
            };
            if wrote {
                self.last_config_mtime = file_mtime(&path);
            }
        }
    }

    /// 检测到磁盘配置文件有更新时重新读取，保持多窗口配置一致。
    fn reload_config_if_newer(&mut self) {
        let Some(path) = self.config_path.clone() else {
            return;
        };
        let Some(mtime) = file_mtime(&path) else {
            return;
        };
        if self.last_config_mtime == Some(mtime) {
            return;
        }
        let (cfg, keys) = load_persisted_config(&path);
        self.config = cfg;
        for (k, v) in keys {
            if let Some(room) = self.rooms.get_mut(&k)
                && !room.stats.publisher_connected
            {
                room.stream_key = v.clone();
            }
            self.saved_room_keys.insert(k, v);
        }
        self.last_config_mtime = Some(mtime);
    }
}

fn file_mtime(path: &PathBuf) -> Option<SystemTime> {
    std::fs::metadata(path).ok()?.modified().ok()
}

fn load_persisted_config(path: &PathBuf) -> (RtmpConfig, HashMap<String, String>) {
    let mut cfg = RtmpConfig::default();
    let mut keys = HashMap::new();
    let Ok(raw) = std::fs::read(path) else {
        return (cfg, keys);
    };
    let Ok(saved) = serde_json::from_slice::<PersistedRtmpConfig>(&raw) else {
        return (cfg, keys);
    };
    let ip = saved.bind_ip.trim();
    if !ip.is_empty() && ip.parse::<std::net::IpAddr>().is_ok() {
        cfg.bind_ip = ip.to_owned();
    }
    cfg.requested_port = saved.requested_port;
    if saved.bitrate_kbps > 0 {
        cfg.bitrate_kbps = saved.bitrate_kbps.clamp(300, 20000);
    }
    cfg.perf = saved.perf;
    cfg.perf.sanitize();
    for (k, v) in saved.room_keys {
        let trimmed = v.trim();
        if !k.is_empty() && !trimmed.is_empty() {
            keys.insert(k, trimmed.to_owned());
        }
    }
    (cfg, keys)
}

pub struct RtmpServerManager {
    state: Arc<Mutex<SharedState>>,
    shutdown_tx: Option<oneshot::Sender<()>>,
    server_task: Option<JoinHandle<()>>,
    bridge_hub: Option<RtmpBridgeHub>,
}

impl RtmpServerManager {
    #[cfg(test)]
    pub fn new(updates: Updates) -> Self {
        Self::create(updates, None)
    }

    /// 创建支持本地配置文件自动读取与保存的 RTMP 服务管理器。
    pub fn with_storage(updates: Updates, config_path: PathBuf) -> Self {
        Self::create(updates, Some(config_path))
    }

    fn create(updates: Updates, config_path: Option<PathBuf>) -> Self {
        let last_config_mtime = config_path.as_ref().and_then(file_mtime);
        let (config, saved_room_keys) = config_path
            .as_ref()
            .map(load_persisted_config)
            .unwrap_or_else(|| (RtmpConfig::default(), HashMap::new()));
        Self {
            state: Arc::new(Mutex::new(SharedState {
                config,
                config_path,
                last_config_mtime,
                saved_room_keys,
                running: false,
                bound_port: 0,
                bridge_port: 0,
                bridge_tx: None,
                port_adjusted: false,
                port_notice: String::new(),
                rooms: HashMap::new(),
                updates,
                generation: 0,
            })),
            shutdown_tx: None,
            server_task: None,
            bridge_hub: None,
        }
    }

    pub fn set_generation(&self, generation: u64) {
        if let Ok(mut s) = self.state.lock() {
            s.generation = generation;
        }
    }

    pub fn register_room(&self, chat_id: &str, room_id: &str, custom_key: Option<&str>) -> Value {
        let mut s = self.state.lock().unwrap();
        s.reload_config_if_newer();
        let saved_key = s.saved_room_keys.get(chat_id).cloned();
        let mut need_save = saved_key.is_none();
        let entry = s
            .rooms
            .entry(chat_id.to_owned())
            .or_insert_with(|| RoomRoute {
                chat_id: chat_id.to_owned(),
                room_id: room_id.to_owned(),
                stream_key: saved_key.unwrap_or_else(generate_stream_key),
                stats: RoomStreamStats::default(),
                sps_pps: Vec::new(),
                latest_video_frame: Vec::new(),
                preview_handle: None,
            });
        entry.room_id = room_id.to_owned();
        if let Some(key) = custom_key.map(str::trim).filter(|k| !k.is_empty())
            && entry.stream_key != key
        {
            entry.stream_key = key.to_owned();
            need_save = true;
        }
        let current_key = entry.stream_key.clone();
        s.saved_room_keys.insert(chat_id.to_owned(), current_key);
        if need_save {
            s.save_config();
        }
        s.emit_status();
        s.status_json(Some(chat_id))
    }

    pub fn unregister_room(&mut self, chat_id: &str) -> Value {
        let should_stop = {
            let mut s = self.state.lock().unwrap();
            s.rooms.remove(chat_id);
            s.rooms.is_empty() && s.running
        };
        if should_stop {
            self.stop();
        } else {
            self.state.lock().unwrap().emit_status();
        }
        self.status(None)
    }

    pub async fn configure(&mut self, opts: RtmpConfigureArgs<'_>) -> Result<Value, String> {
        let (was_running, addr_changed) = {
            let mut s = self.state.lock().unwrap();
            s.reload_config_if_newer();
            let mut changed = false;
            if let Some(ip) = opts.bind_ip.map(str::trim).filter(|v| !v.is_empty()) {
                if ip.parse::<std::net::IpAddr>().is_err() {
                    return Err("监听 IP 格式无效".to_owned());
                }
                if s.config.bind_ip != ip {
                    s.config.bind_ip = ip.to_owned();
                    changed = true;
                }
            }
            if let Some(p) = opts.port
                && s.config.requested_port != p
            {
                s.config.requested_port = p;
                changed = true;
            }
            if let Some(br) = opts.bitrate_kbps {
                s.config.bitrate_kbps = br.clamp(300, 20000);
            }
            if let Some(hw) = opts.hwaccel {
                s.config.perf.hwaccel = hw.to_owned();
            }
            if let Some(th) = opts.threads {
                s.config.perf.threads = th;
            }
            if let Some(ll) = opts.low_latency {
                s.config.perf.low_latency = ll;
            }
            if let Some(bm) = opts.buffer_ms {
                s.config.perf.buffer_ms = bm;
            }
            if let Some(fps) = opts.max_fps {
                s.config.perf.max_fps = fps;
            }
            if let Some(sp) = opts.scale_preset {
                s.config.perf.scale_preset = sp.to_owned();
            }
            if let Some(fp) = opts.ffmpeg_path {
                s.config.perf.ffmpeg_path = fp.to_owned();
            }
            if let Some(mute) = opts.local_audio_mute {
                s.config.perf.local_audio_mute = mute;
            }
            s.config.perf.sanitize();
            if let Some(cid) = opts.chat_id.filter(|v| !v.is_empty()) {
                let updated_key = if let Some(room) = s.rooms.get_mut(cid) {
                    if opts.regenerate_key {
                        room.stream_key = generate_stream_key();
                    } else if let Some(k) = opts.stream_key.map(str::trim).filter(|v| !v.is_empty())
                    {
                        room.stream_key = k.to_owned();
                    }
                    Some(room.stream_key.clone())
                } else {
                    opts.stream_key
                        .map(str::trim)
                        .filter(|v| !v.is_empty())
                        .map(str::to_owned)
                };
                if let Some(k) = updated_key {
                    s.saved_room_keys.insert(cid.to_owned(), k);
                }
            }
            s.save_config();
            (s.running, changed)
        };
        if was_running && addr_changed {
            self.stop();
            self.start().await?;
        } else {
            self.state.lock().unwrap().emit_status();
        }
        Ok(self.status(opts.chat_id))
    }

    pub async fn start(&mut self) -> Result<Value, String> {
        if self.state.lock().unwrap().running {
            return Ok(self.status(None));
        }
        let (bind_ip, requested_port) = {
            let mut s = self.state.lock().unwrap();
            s.reload_config_if_newer();
            let ip: std::net::IpAddr = s
                .config
                .bind_ip
                .parse()
                .map_err(|_| "RTMP 监听地址格式无效".to_owned())?;
            (ip, s.config.requested_port)
        };
        let (listener, local_port, port_adjusted, port_notice) = if requested_port == 0 {
            let listener = TcpListener::bind(SocketAddr::new(bind_ip, 0))
                .await
                .map_err(|e| format!("无法启动本地 RTMP 服务：{e}"))?;
            let p = listener
                .local_addr()
                .map_err(|e| format!("无法获取监听端口：{e}"))?
                .port();
            (listener, p, false, String::new())
        } else {
            let mut bound: Option<(TcpListener, u16)> = None;
            let mut last_err = String::new();
            let mut candidate = requested_port;
            for _ in 0..256 {
                match TcpListener::bind(SocketAddr::new(bind_ip, candidate)).await {
                    Ok(l) => {
                        let p = l.local_addr().map(|a| a.port()).unwrap_or(candidate);
                        bound = Some((l, p));
                        break;
                    }
                    Err(e) => {
                        last_err = e.to_string();
                        if candidate == u16::MAX {
                            break;
                        }
                        candidate = candidate.saturating_add(1);
                    }
                }
            }
            let (listener, p) = bound.ok_or_else(|| {
                format!("无法启动本地 RTMP 服务（端口 {requested_port} 起连续占用）：{last_err}")
            })?;
            let adjusted = p != requested_port;
            let notice = if adjusted {
                format!("自定义端口 {requested_port} 已被占用，已自动顺延至空闲端口 {p}")
            } else {
                String::new()
            };
            (listener, p, adjusted, notice)
        };

        let bridge_hub = RtmpBridgeHub::start().await.ok();
        let bridge_port = bridge_hub.as_ref().map(RtmpBridgeHub::port).unwrap_or(0);
        let bridge_tx = bridge_hub.as_ref().map(RtmpBridgeHub::sender);
        self.bridge_hub = bridge_hub;

        let (tx, mut rx) = oneshot::channel::<()>();
        let state = self.state.clone();
        {
            let mut s = state.lock().unwrap();
            s.running = true;
            s.bound_port = local_port;
            s.bridge_port = bridge_port;
            s.bridge_tx = bridge_tx;
            s.port_adjusted = port_adjusted;
            s.port_notice = port_notice;
            s.emit_status();
        }
        let task = tokio::spawn(async move {
            loop {
                tokio::select! {
                    _ = &mut rx => break,
                    accepted = listener.accept() => {
                        match accepted {
                            Ok((stream, _)) => {
                                let _ = stream.set_nodelay(true);
                                let st = state.clone();
                                tokio::spawn(async move {
                                    let _ = handle_rtmp_client(stream, st).await;
                                });
                            }
                            Err(_) => break,
                        }
                    }
                }
            }
        });
        self.shutdown_tx = Some(tx);
        self.server_task = Some(task);
        Ok(self.status(None))
    }

    pub fn stop(&mut self) -> Value {
        if let Some(tx) = self.shutdown_tx.take() {
            let _ = tx.send(());
        }
        if let Some(task) = self.server_task.take() {
            task.abort();
        }
        if let Some(mut hub) = self.bridge_hub.take() {
            hub.stop();
        }
        let mut s = self.state.lock().unwrap();
        s.running = false;
        s.bound_port = 0;
        s.bridge_port = 0;
        s.bridge_tx = None;
        s.port_adjusted = false;
        s.port_notice.clear();
        for room in s.rooms.values_mut() {
            room.stats = RoomStreamStats::default();
            room.sps_pps.clear();
            room.latest_video_frame.clear();
            room.preview_handle = None;
            room.stats.audio_level = 0.0;
        }
        s.emit_status();
        s.status_json(None)
    }

    pub fn clear_all(&mut self) {
        {
            let mut s = self.state.lock().unwrap();
            s.rooms.clear();
        }
        self.stop();
    }

    pub fn status(&self, chat_id: Option<&str>) -> Value {
        let mut s = self.state.lock().unwrap();
        s.reload_config_if_newer();
        s.status_json(chat_id)
    }

    pub fn read_latest_frame(&self, chat_id: &str) -> Value {
        let (preview_handle, latest_frame, sps_pps, stats) = {
            let s = self.state.lock().unwrap();
            let Some(room) = s.rooms.get(chat_id) else {
                return json!({"available": false});
            };
            (
                room.preview_handle.clone(),
                room.latest_video_frame.clone(),
                room.sps_pps.clone(),
                room.stats.clone(),
            )
        };
        let b64 = if latest_frame.is_empty() {
            String::new()
        } else {
            base64::engine::general_purpose::STANDARD.encode(&latest_frame)
        };
        let sps_b64 = if sps_pps.is_empty() {
            String::new()
        } else {
            base64::engine::general_purpose::STANDARD.encode(&sps_pps)
        };
        let preview_jpeg = preview_handle
            .map(|h| h.read_preview_image())
            .unwrap_or_default();
        let preview_b64 = if preview_jpeg.is_empty() {
            String::new()
        } else {
            base64::engine::general_purpose::STANDARD.encode(&preview_jpeg)
        };
        json!({
            "available": stats.publisher_connected && !latest_frame.is_empty(),
            "publisherConnected": stats.publisher_connected,
            "previewJpegBase64": preview_b64,
            "width": stats.width,
            "height": stats.height,
            "fps": stats.fps,
            "bitrateKbps": stats.bitrate_kbps,
            "videoFrames": stats.video_frames,
            "keyframes": stats.keyframes,
            "codec": stats.codec,
            "lastFrameMs": stats.last_frame_ms,
            "spsPpsBase64": sps_b64,
            "frameBase64": b64,
        })
    }
}

fn generate_stream_key() -> String {
    format!("yh_{}", uuid::Uuid::new_v4().simple())
}

fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as u64
}

#[derive(Default, Clone)]
struct ChunkHeaderState {
    timestamp: u32,
    timestamp_delta: u32,
    has_ext_timestamp: bool,
    msg_len: usize,
    msg_type_id: u8,
    msg_stream_id: u32,
    buffer: Vec<u8>,
}

async fn handle_rtmp_client(
    mut stream: TcpStream,
    state: Arc<Mutex<SharedState>>,
) -> std::io::Result<()> {
    let _ = stream.set_nodelay(true);
    let mut c0 = [0u8; 1];
    stream.read_exact(&mut c0).await?;
    if c0[0] != 0x03 {
        return Ok(());
    }
    let mut c1 = vec![0u8; 1536];
    stream.read_exact(&mut c1).await?;

    let mut s012 = Vec::with_capacity(1 + 1536 + 1536);
    s012.push(0x03);
    s012.extend_from_slice(&[0u8; 1536]);
    s012.extend_from_slice(&c1);
    stream.write_all(&s012).await?;
    stream.flush().await?;

    let mut c2 = vec![0u8; 1536];
    stream.read_exact(&mut c2).await?;

    let mut in_chunk_size: usize = 128;
    let mut out_chunk_size: usize = 128;
    let mut ack_window: u64 = 2_500_000;
    let mut total_bytes_in: u64 = 0;
    let mut last_ack_sent: u64 = 0;
    let mut streams: HashMap<u32, ChunkHeaderState> = HashMap::new();
    let mut current_app = String::new();
    let mut published_chat: Option<String> = None;
    let mut window_bytes: u64 = 0;
    let mut window_frames: u64 = 0;
    let mut window_start = Instant::now();
    let mut pipeline: Option<FfmpegRtmpPipeline> = None;

    let result: std::io::Result<()> = async {
        loop {
            let mut b0 = [0u8; 1];
            if stream.read_exact(&mut b0).await.is_err() {
                break;
            }
            total_bytes_in = total_bytes_in.wrapping_add(1);
            let fmt = (b0[0] >> 6) & 0x03;
            let mut csid = (b0[0] & 0x3f) as u32;
            if csid == 0 {
                let mut b1 = [0u8; 1];
                stream.read_exact(&mut b1).await?;
                total_bytes_in = total_bytes_in.wrapping_add(1);
                csid = 64 + b1[0] as u32;
            } else if csid == 1 {
                let mut b12 = [0u8; 2];
                stream.read_exact(&mut b12).await?;
                total_bytes_in = total_bytes_in.wrapping_add(2);
                csid = 64 + b12[0] as u32 + 256 * b12[1] as u32;
            }

            let entry = streams.entry(csid).or_default();
            match fmt {
                0 => {
                    let mut h = [0u8; 11];
                    stream.read_exact(&mut h).await?;
                    total_bytes_in = total_bytes_in.wrapping_add(11);
                    let ts = ((h[0] as u32) << 16) | ((h[1] as u32) << 8) | h[2] as u32;
                    entry.msg_len =
                        ((h[3] as usize) << 16) | ((h[4] as usize) << 8) | h[5] as usize;
                    entry.msg_type_id = h[6];
                    entry.msg_stream_id = u32::from_le_bytes([h[7], h[8], h[9], h[10]]);
                    entry.has_ext_timestamp = ts == 0x00ff_ffff;
                    if entry.has_ext_timestamp {
                        let mut ext = [0u8; 4];
                        stream.read_exact(&mut ext).await?;
                        total_bytes_in = total_bytes_in.wrapping_add(4);
                        entry.timestamp = u32::from_be_bytes(ext);
                    } else {
                        entry.timestamp = ts;
                    }
                    entry.timestamp_delta = 0;
                    entry.buffer.clear();
                }
                1 => {
                    let mut h = [0u8; 7];
                    stream.read_exact(&mut h).await?;
                    total_bytes_in = total_bytes_in.wrapping_add(7);
                    let delta = ((h[0] as u32) << 16) | ((h[1] as u32) << 8) | h[2] as u32;
                    entry.msg_len =
                        ((h[3] as usize) << 16) | ((h[4] as usize) << 8) | h[5] as usize;
                    entry.msg_type_id = h[6];
                    entry.has_ext_timestamp = delta == 0x00ff_ffff;
                    let actual_delta = if entry.has_ext_timestamp {
                        let mut ext = [0u8; 4];
                        stream.read_exact(&mut ext).await?;
                        total_bytes_in = total_bytes_in.wrapping_add(4);
                        u32::from_be_bytes(ext)
                    } else {
                        delta
                    };
                    entry.timestamp_delta = actual_delta;
                    entry.timestamp = entry.timestamp.wrapping_add(actual_delta);
                    entry.buffer.clear();
                }
                2 => {
                    let mut h = [0u8; 3];
                    stream.read_exact(&mut h).await?;
                    total_bytes_in = total_bytes_in.wrapping_add(3);
                    let delta = ((h[0] as u32) << 16) | ((h[1] as u32) << 8) | h[2] as u32;
                    entry.has_ext_timestamp = delta == 0x00ff_ffff;
                    let actual_delta = if entry.has_ext_timestamp {
                        let mut ext = [0u8; 4];
                        stream.read_exact(&mut ext).await?;
                        total_bytes_in = total_bytes_in.wrapping_add(4);
                        u32::from_be_bytes(ext)
                    } else {
                        delta
                    };
                    entry.timestamp_delta = actual_delta;
                    entry.timestamp = entry.timestamp.wrapping_add(actual_delta);
                    entry.buffer.clear();
                }
                _ => {
                    if entry.has_ext_timestamp {
                        let mut ext = [0u8; 4];
                        stream.read_exact(&mut ext).await?;
                        total_bytes_in = total_bytes_in.wrapping_add(4);
                        if entry.buffer.is_empty() {
                            entry.timestamp = u32::from_be_bytes(ext);
                        }
                    } else if entry.buffer.is_empty() {
                        entry.timestamp = entry.timestamp.wrapping_add(entry.timestamp_delta);
                    }
                }
            }
            if entry.msg_len > 8 * 1024 * 1024 {
                break;
            }
            let remaining = entry.msg_len.saturating_sub(entry.buffer.len());
            let to_read = remaining.min(in_chunk_size);
            if to_read > 0 {
                let start_len = entry.buffer.len();
                entry.buffer.resize(start_len + to_read, 0);
                stream.read_exact(&mut entry.buffer[start_len..]).await?;
                total_bytes_in = total_bytes_in.wrapping_add(to_read as u64);
            }
            if ack_window > 0 && total_bytes_in.saturating_sub(last_ack_sent) >= ack_window / 2 {
                last_ack_sent = total_bytes_in;
                send_ack(&mut stream, total_bytes_in as u32, out_chunk_size).await?;
                stream.flush().await?;
            }
            if entry.buffer.len() < entry.msg_len {
                continue;
            }
            let msg_type = entry.msg_type_id;
            let msg_ts = entry.timestamp;
            let payload = std::mem::take(&mut entry.buffer);

            match msg_type {
                1 if payload.len() >= 4 => {
                    let size = u32::from_be_bytes([payload[0], payload[1], payload[2], payload[3]])
                        as usize;
                    in_chunk_size = size.clamp(128, 1024 * 1024);
                }
                4 if payload.len() >= 6 => {
                    let event_type = u16::from_be_bytes([payload[0], payload[1]]);
                    if event_type == 6 {
                        let mut resp = Vec::with_capacity(6);
                        resp.extend_from_slice(&7u16.to_be_bytes());
                        resp.extend_from_slice(&payload[2..6]);
                        write_rtmp_message(&mut stream, 2, 4, 0, &resp, out_chunk_size).await?;
                        stream.flush().await?;
                    }
                }
                5 if payload.len() >= 4 => {
                    let sz =
                        u32::from_be_bytes([payload[0], payload[1], payload[2], payload[3]]) as u64;
                    if sz >= 16_384 {
                        ack_window = sz;
                    }
                }
                17 | 20 => {
                    let amf_slice = if msg_type == 17 && !payload.is_empty() {
                        &payload[1..]
                    } else {
                        &payload[..]
                    };
                    let values = decode_amf0_all(amf_slice);
                    let cmd = values
                        .first()
                        .and_then(AmfValue::as_str)
                        .unwrap_or_default();
                    let tx_id = values.get(1).and_then(AmfValue::as_f64).unwrap_or(0.0);
                    match cmd {
                        "connect" => {
                            if let Some(obj) = values.get(2).and_then(AmfValue::as_obj) {
                                if let Some(app) = obj.get("app").and_then(AmfValue::as_str) {
                                    current_app = app
                                        .split('?')
                                        .next()
                                        .unwrap_or(app)
                                        .trim_matches('/')
                                        .to_owned();
                                }
                                if current_app.is_empty()
                                    && let Some(tc) = obj.get("tcUrl").and_then(AmfValue::as_str)
                                    && let Ok(parsed) = reqwest::Url::parse(tc)
                                {
                                    current_app = parsed.path().trim_matches('/').to_owned();
                                }
                            }
                            send_window_ack(&mut stream, 2_500_000, out_chunk_size).await?;
                            send_peer_bandwidth(&mut stream, 2_500_000, out_chunk_size).await?;
                            send_stream_begin(&mut stream, 0, out_chunk_size).await?;
                            send_set_chunk_size(&mut stream, 4096, out_chunk_size).await?;
                            out_chunk_size = 4096;
                            send_connect_result(&mut stream, tx_id, out_chunk_size).await?;
                            stream.flush().await?;
                        }
                        "releaseStream" | "FCUnpublish" => {
                            if tx_id > 0.0 {
                                send_simple_result(&mut stream, tx_id, None, out_chunk_size)
                                    .await?;
                                stream.flush().await?;
                            }
                        }
                        "FCPublish" => {
                            send_on_fc_publish(&mut stream, out_chunk_size).await?;
                            if tx_id > 0.0 {
                                send_simple_result(&mut stream, tx_id, None, out_chunk_size)
                                    .await?;
                            }
                            stream.flush().await?;
                        }
                        "createStream" => {
                            send_simple_result(&mut stream, tx_id, Some(1.0), out_chunk_size)
                                .await?;
                            stream.flush().await?;
                        }
                        "publish" => {
                            let raw_key = values
                                .get(3)
                                .and_then(AmfValue::as_str)
                                .unwrap_or_default()
                                .split('?')
                                .next()
                                .unwrap_or_default()
                                .trim_matches('/');
                            let matched_chat = {
                                let mut s = state.lock().unwrap();
                                let target_key = if s
                                    .rooms
                                    .get(&current_app)
                                    .is_some_and(|r| r.stream_key == raw_key)
                                {
                                    Some(current_app.clone())
                                } else {
                                    s.rooms
                                        .iter()
                                        .find(|(_, r)| r.stream_key == raw_key)
                                        .map(|(k, _)| k.clone())
                                };
                                if let Some(cid) = target_key {
                                    if let Some(room) = s.rooms.get_mut(&cid) {
                                        room.stats.publisher_connected = true;
                                        room.stats.last_frame_ms = now_ms();
                                        s.emit_status();
                                    }
                                    Some(cid)
                                } else {
                                    None
                                }
                            };
                            if let Some(cid) = matched_chat {
                                let (perf_cfg, bridge_tx) = {
                                    let s = state.lock().unwrap();
                                    (s.config.perf.clone(), s.bridge_tx.clone())
                                };
                                let pipe =
                                    FfmpegRtmpPipeline::new(cid.clone(), perf_cfg, bridge_tx);
                                if let Ok(mut s) = state.lock()
                                    && let Some(room) = s.rooms.get_mut(&cid)
                                {
                                    room.preview_handle = Some(pipe.preview_handle());
                                }
                                pipeline = Some(pipe);
                                published_chat = Some(cid);
                                send_stream_begin(&mut stream, 1, out_chunk_size).await?;
                                send_on_status(
                                    &mut stream,
                                    "status",
                                    "NetStream.Publish.Start",
                                    "Start publishing",
                                    out_chunk_size,
                                )
                                .await?;
                                stream.flush().await?;
                            } else {
                                send_on_status(
                                    &mut stream,
                                    "error",
                                    "NetStream.Publish.BadName",
                                    "Invalid room or stream key",
                                    out_chunk_size,
                                )
                                .await?;
                                stream.flush().await?;
                                break;
                            }
                        }
                        "deleteStream" => break,
                        _ => {}
                    }
                }
                18 => {
                    if let Some(chat_id) = &published_chat {
                        let vals = decode_amf0_all(&payload);
                        for v in &vals {
                            if let Some(obj) = v.as_obj() {
                                let mut s = state.lock().unwrap();
                                if let Some(room) = s.rooms.get_mut(chat_id) {
                                    if let Some(w) = obj.get("width").and_then(AmfValue::as_f64) {
                                        room.stats.width = w.round().max(0.0) as u32;
                                    }
                                    if let Some(h) = obj.get("height").and_then(AmfValue::as_f64) {
                                        room.stats.height = h.round().max(0.0) as u32;
                                    }
                                    if let Some(ref mut pipe) = pipeline
                                        && room.stats.width > 0
                                        && room.stats.height > 0
                                    {
                                        pipe.set_metadata_dims(room.stats.width, room.stats.height);
                                    }
                                    if let Some(fps) =
                                        obj.get("framerate").and_then(AmfValue::as_f64)
                                    {
                                        room.stats.fps = fps;
                                    }
                                    s.emit_status();
                                }
                            }
                        }
                    }
                }
                9 => {
                    if let Some(chat_id) = &published_chat {
                        window_bytes += payload.len() as u64;
                        window_frames += 1;
                        let info = parse_flv_video_header(&payload);
                        // 异步投递至 FFmpeg 解码管线，不阻塞网络读循环与其他房间查询。
                        let decoded_dims = pipeline
                            .as_mut()
                            .and_then(|pipe| pipe.push_video_tag(msg_ts, &payload));
                        let elapsed = window_start.elapsed().as_secs_f64();
                        let should_emit = elapsed >= 1.0;
                        let mut s = state.lock().unwrap();
                        if let Some(room) = s.rooms.get_mut(chat_id) {
                            let is_first_video = room.stats.video_frames == 0;
                            room.stats.video_frames += 1;
                            room.stats.last_frame_ms = now_ms();
                            let mut dims_changed = false;
                            if let Some(v) = info {
                                room.stats.codec = match v.codec_id {
                                    7 => "H.264".to_owned(),
                                    12 => "HEVC".to_owned(),
                                    13 => "AV1".to_owned(),
                                    14 => "VP9".to_owned(),
                                    _ => format!("FLV-{}", v.codec_id),
                                };
                                if v.keyframe {
                                    room.stats.keyframes += 1;
                                }
                                if v.codec_id == 7 && v.avc_packet_type == 0 {
                                    room.sps_pps = payload;
                                } else {
                                    room.latest_video_frame = payload;
                                }
                            }
                            if let Some((w, h)) = decoded_dims
                                && w > 0
                                && h > 0
                                && (room.stats.width != w || room.stats.height != h)
                            {
                                room.stats.width = w;
                                room.stats.height = h;
                                dims_changed = true;
                            }

                            if is_first_video || dims_changed {
                                s.emit_status();
                            } else if should_emit {
                                room.stats.fps =
                                    ((window_frames as f64 / elapsed) * 10.0).round() / 10.0;
                                room.stats.bitrate_kbps =
                                    ((window_bytes as f64 * 8.0 / 1000.0) / elapsed) as u32;
                                window_bytes = 0;
                                window_frames = 0;
                                window_start = Instant::now();
                                s.emit_status();
                            }
                        }
                    }
                }
                8 => {
                    if let Some(chat_id) = &published_chat {
                        window_bytes += payload.len() as u64;
                        let (sr, ch, level) = pipeline
                            .as_mut()
                            .map(|pipe| pipe.push_audio_tag(msg_ts, &payload))
                            .unwrap_or((48000, 2, 0.0));
                        let mut s = state.lock().unwrap();
                        if let Some(room) = s.rooms.get_mut(chat_id) {
                            let is_first_audio = room.stats.audio_frames == 0;
                            room.stats.audio_frames += 1;
                            if let Some(&hdr) = payload.first() {
                                let fmt = hdr >> 4;
                                room.stats.audio_codec = match fmt {
                                    10 => "AAC".to_owned(),
                                    2 => "MP3".to_owned(),
                                    0 | 3 => "PCM".to_owned(),
                                    11 => "Speex".to_owned(),
                                    _ => format!("FLV-A{fmt}"),
                                };
                            }
                            room.stats.audio_sample_rate = sr;
                            room.stats.audio_channels = ch;
                            room.stats.audio_level = level;
                            if is_first_audio {
                                s.emit_status();
                            }
                        }
                    }
                }
                _ => {}
            }
        }
        Ok(())
    }
    .await;

    if let Some(chat_id) = published_chat {
        let mut s = state.lock().unwrap();
        if let Some(btx) = s.bridge_tx.as_ref() {
            btx.clear_video(&chat_id);
        }
        if let Some(room) = s.rooms.get_mut(&chat_id) {
            room.stats = RoomStreamStats::default();
            room.latest_video_frame.clear();
            room.preview_handle = None;
            s.emit_status();
        }
    }
    result
}

async fn write_rtmp_message(
    stream: &mut TcpStream,
    csid: u8,
    msg_type_id: u8,
    msg_stream_id: u32,
    payload: &[u8],
    chunk_size: usize,
) -> std::io::Result<()> {
    let cs = chunk_size.max(128);
    let len = payload.len();
    let mut buf = Vec::with_capacity(12 + len + len / cs + 2);
    buf.push(csid & 0x3f);
    buf.extend_from_slice(&[0, 0, 0]);
    buf.push(((len >> 16) & 0xff) as u8);
    buf.push(((len >> 8) & 0xff) as u8);
    buf.push((len & 0xff) as u8);
    buf.push(msg_type_id);
    buf.extend_from_slice(&msg_stream_id.to_le_bytes());

    let mut offset = 0;
    while offset < len {
        if offset > 0 {
            buf.push(0xc0 | (csid & 0x3f));
        }
        let end = (offset + cs).min(len);
        buf.extend_from_slice(&payload[offset..end]);
        offset = end;
    }
    stream.write_all(&buf).await
}

async fn send_ack(stream: &mut TcpStream, bytes: u32, chunk_size: usize) -> std::io::Result<()> {
    write_rtmp_message(stream, 2, 3, 0, &bytes.to_be_bytes(), chunk_size).await
}

async fn send_stream_begin(
    stream: &mut TcpStream,
    stream_id: u32,
    chunk_size: usize,
) -> std::io::Result<()> {
    let mut p = Vec::with_capacity(6);
    p.extend_from_slice(&0u16.to_be_bytes());
    p.extend_from_slice(&stream_id.to_be_bytes());
    write_rtmp_message(stream, 2, 4, 0, &p, chunk_size).await
}

async fn send_window_ack(
    stream: &mut TcpStream,
    size: u32,
    chunk_size: usize,
) -> std::io::Result<()> {
    write_rtmp_message(stream, 2, 5, 0, &size.to_be_bytes(), chunk_size).await
}

async fn send_peer_bandwidth(
    stream: &mut TcpStream,
    size: u32,
    chunk_size: usize,
) -> std::io::Result<()> {
    let mut p = Vec::with_capacity(5);
    p.extend_from_slice(&size.to_be_bytes());
    p.push(2);
    write_rtmp_message(stream, 2, 6, 0, &p, chunk_size).await
}

async fn send_set_chunk_size(
    stream: &mut TcpStream,
    size: u32,
    chunk_size: usize,
) -> std::io::Result<()> {
    write_rtmp_message(stream, 2, 1, 0, &size.to_be_bytes(), chunk_size).await
}

async fn send_connect_result(
    stream: &mut TcpStream,
    tx_id: f64,
    chunk_size: usize,
) -> std::io::Result<()> {
    let mut body = Vec::new();
    encode_string(&mut body, "_result");
    encode_number(&mut body, tx_id);
    encode_object(
        &mut body,
        &[
            ("fmsVer", AmfValue::String("FMS/3,0,1,123".into())),
            ("capabilities", AmfValue::Number(31.0)),
        ],
    );
    encode_object(
        &mut body,
        &[
            ("level", AmfValue::String("status".into())),
            (
                "code",
                AmfValue::String("NetConnection.Connect.Success".into()),
            ),
            (
                "description",
                AmfValue::String("Connection succeeded.".into()),
            ),
            ("objectEncoding", AmfValue::Number(0.0)),
        ],
    );
    write_rtmp_message(stream, 3, 20, 0, &body, chunk_size).await
}

async fn send_simple_result(
    stream: &mut TcpStream,
    tx_id: f64,
    value: Option<f64>,
    chunk_size: usize,
) -> std::io::Result<()> {
    let mut body = Vec::new();
    encode_string(&mut body, "_result");
    encode_number(&mut body, tx_id);
    encode_null(&mut body);
    if let Some(v) = value {
        encode_number(&mut body, v);
    } else {
        encode_null(&mut body);
    }
    write_rtmp_message(stream, 3, 20, 0, &body, chunk_size).await
}

async fn send_on_fc_publish(stream: &mut TcpStream, chunk_size: usize) -> std::io::Result<()> {
    let mut body = Vec::new();
    encode_string(&mut body, "onFCPublish");
    encode_number(&mut body, 0.0);
    encode_null(&mut body);
    encode_object(
        &mut body,
        &[
            ("code", AmfValue::String("NetStream.Publish.Start".into())),
            (
                "description",
                AmfValue::String("FCPublish to stream".into()),
            ),
        ],
    );
    write_rtmp_message(stream, 3, 20, 0, &body, chunk_size).await
}

async fn send_on_status(
    stream: &mut TcpStream,
    level: &str,
    code: &str,
    description: &str,
    chunk_size: usize,
) -> std::io::Result<()> {
    let mut body = Vec::new();
    encode_string(&mut body, "onStatus");
    encode_number(&mut body, 0.0);
    encode_null(&mut body);
    encode_object(
        &mut body,
        &[
            ("level", AmfValue::String(level.into())),
            ("code", AmfValue::String(code.into())),
            ("description", AmfValue::String(description.into())),
        ],
    );
    write_rtmp_message(stream, 5, 20, 1, &body, chunk_size).await
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::collections::VecDeque;

    #[tokio::test]
    async fn single_port_multiplexes_rooms_and_auto_stops_when_all_calls_end() {
        let updates = Arc::new(Mutex::new(VecDeque::new()));
        let mut mgr = RtmpServerManager::new(updates);
        mgr.register_room("group_100", "room_a", Some("key_a"));
        mgr.register_room("group_200", "room_b", Some("key_b"));

        let started = mgr.start().await.expect("start rtmp");
        assert_eq!(started["running"], true);
        let port = started["boundPort"].as_u64().unwrap() as u16;
        assert!(port > 0);

        let mut client = TcpStream::connect(("127.0.0.1", port)).await.unwrap();
        let mut c01 = vec![0x03];
        c01.extend_from_slice(&vec![0x11; 1536]);
        client.write_all(&c01).await.unwrap();
        let mut s012 = vec![0u8; 1 + 1536 + 1536];
        client.read_exact(&mut s012).await.unwrap();
        assert_eq!(s012[0], 0x03);
        client.write_all(&vec![0x22; 1536]).await.unwrap();

        let mut connect_body = Vec::new();
        encode_string(&mut connect_body, "connect");
        encode_number(&mut connect_body, 1.0);
        encode_object(
            &mut connect_body,
            &[("app", AmfValue::String("group_100".into()))],
        );
        write_rtmp_message(&mut client, 3, 20, 0, &connect_body, 128)
            .await
            .unwrap();

        let mut pub_body = Vec::new();
        encode_string(&mut pub_body, "publish");
        encode_number(&mut pub_body, 2.0);
        encode_null(&mut pub_body);
        encode_string(&mut pub_body, "key_a");
        encode_string(&mut pub_body, "live");
        write_rtmp_message(&mut client, 4, 20, 1, &pub_body, 128)
            .await
            .unwrap();

        let video_tag = vec![
            0x17, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x02, 0x65, 0x88,
        ];
        write_rtmp_message(&mut client, 6, 9, 1, &video_tag, 128)
            .await
            .unwrap();

        tokio::time::sleep(std::time::Duration::from_millis(80)).await;
        let frame = mgr.read_latest_frame("group_100");
        assert_eq!(frame["publisherConnected"], true);
        assert_eq!(frame["available"], true);
        assert_eq!(frame["codec"], "H.264");
        assert_eq!(frame["keyframes"], 1);
        assert_eq!(
            mgr.read_latest_frame("group_200")["publisherConnected"],
            false
        );

        let after_one = mgr.unregister_room("group_100");
        assert_eq!(after_one["running"], true);
        assert_eq!(after_one["activeCallCount"], 1);

        let after_all = mgr.unregister_room("group_200");
        assert_eq!(after_all["running"], false);
        assert_eq!(after_all["boundPort"], 0);
        assert_eq!(after_all["activeCallCount"], 0);
    }

    #[test]
    fn rtmp_audio_mixes_with_microphone_and_clamps_without_overflow() {
        let mic = vec![20000_i16, -25000, 1000];
        let rtmp = vec![18000_i16, -15000, 2500];
        let mixed = mix_pcm_i16(&mic, &rtmp, true);
        assert_eq!(mixed, vec![i16::MAX, i16::MIN, 3500]);

        let muted = mix_pcm_i16(&mic, &rtmp, false);
        assert_eq!(muted, rtmp);
    }

    #[tokio::test]
    async fn occupied_custom_port_increments_until_free_and_reports_notice() {
        let blocker = TcpListener::bind(("127.0.0.1", 0)).await.unwrap();
        let occupied_port = blocker.local_addr().unwrap().port();

        let updates = Arc::new(Mutex::new(VecDeque::new()));
        let mut mgr = RtmpServerManager::new(updates);
        mgr.configure(RtmpConfigureArgs {
            bind_ip: Some("127.0.0.1"),
            port: Some(occupied_port),
            ..Default::default()
        })
        .await
        .unwrap();
        let started = mgr.start().await.expect("start with +1 fallback");
        assert_eq!(started["running"], true);
        let bound = started["boundPort"].as_u64().unwrap() as u16;
        assert!(bound > occupied_port);
        assert_eq!(started["portAdjusted"], true);
        assert!(
            started["portNotice"]
                .as_str()
                .unwrap_or_default()
                .contains(&occupied_port.to_string())
        );
        mgr.stop();
        drop(blocker);
    }

    #[test]
    fn amf0_decodes_obs_enhanced_rtmp_strict_array_in_connect() {
        let mut buf = Vec::new();
        encode_string(&mut buf, "connect");
        encode_number(&mut buf, 1.0);
        buf.push(0x03);
        let k1 = b"fourCcList";
        buf.extend_from_slice(&(k1.len() as u16).to_be_bytes());
        buf.extend_from_slice(k1);
        buf.push(0x0a);
        buf.extend_from_slice(&2u32.to_be_bytes());
        encode_string(&mut buf, "av01");
        encode_string(&mut buf, "hvc1");
        let k2 = b"app";
        buf.extend_from_slice(&(k2.len() as u16).to_be_bytes());
        buf.extend_from_slice(k2);
        encode_string(&mut buf, "680267908");
        buf.extend_from_slice(&[0x00, 0x00, 0x09]);

        let vals = decode_amf0_all(&buf);
        assert_eq!(vals.first().and_then(AmfValue::as_str), Some("connect"));
        let obj = vals.get(2).and_then(AmfValue::as_obj).expect("connect obj");
        assert_eq!(obj.get("app").and_then(AmfValue::as_str), Some("680267908"));
    }

    #[tokio::test]
    async fn real_ffmpeg_can_push_h264_aac_stream_to_local_rtmp_server() {
        let has_ffmpeg = std::process::Command::new("ffmpeg")
            .arg("-version")
            .output()
            .is_ok();
        if !has_ffmpeg {
            return;
        }
        let updates = Arc::new(Mutex::new(VecDeque::new()));
        let mut mgr = RtmpServerManager::new(updates.clone());
        mgr.register_room("group_ffmpeg", "room_ff", Some("key_ff"));
        let started = mgr.start().await.expect("start rtmp");
        let port = started["boundPort"].as_u64().unwrap() as u16;
        let bridge_port = started["bridgePort"].as_u64().unwrap() as u16;
        let url = format!("rtmp://127.0.0.1:{port}/group_ffmpeg/key_ff");

        // 连接本地桥接端口，实时验证 FFmpeg 管线解出的 BGRA 视频帧与 48kHz PCM 音频包。
        let bridge_task = tokio::spawn(async move {
            let mut client = TcpStream::connect(("127.0.0.1", bridge_port))
                .await
                .expect("connect bridge");
            client
                .write_all(
                    b"group_ffmpeg
",
                )
                .await
                .unwrap();
            let mut got_video = 0u32;
            let mut got_audio = 0u32;
            let deadline = tokio::time::Instant::now() + std::time::Duration::from_secs(5);
            while tokio::time::Instant::now() < deadline && (got_video == 0 || got_audio == 0) {
                let mut hdr = [0u8; 14];
                match tokio::time::timeout(
                    std::time::Duration::from_secs(2),
                    client.read_exact(&mut hdr),
                )
                .await
                {
                    Ok(Ok(_)) if hdr[0] == 0x59 => {
                        let body_len = u32::from_le_bytes(hdr[10..14].try_into().unwrap()) as usize;
                        let mut body = vec![0u8; body_len];
                        if client.read_exact(&mut body).await.is_err() {
                            break;
                        }
                        if hdr[1] == 1 {
                            got_video += 1;
                        } else if hdr[1] == 2 {
                            got_audio += 1;
                        }
                    }
                    _ => break,
                }
            }
            (got_video, got_audio)
        });

        let status = tokio::task::spawn_blocking(move || {
            std::process::Command::new("ffmpeg")
                .args([
                    "-hide_banner",
                    "-loglevel",
                    "error",
                    "-re",
                    "-f",
                    "lavfi",
                    "-i",
                    "testsrc=duration=1.5:size=320x240:rate=30",
                    "-f",
                    "lavfi",
                    "-i",
                    "sine=frequency=440:duration=1.5",
                    "-c:v",
                    "libx264",
                    "-preset",
                    "ultrafast",
                    "-tune",
                    "zerolatency",
                    "-pix_fmt",
                    "yuv420p",
                    "-c:a",
                    "aac",
                    "-ar",
                    "44100",
                    "-ac",
                    "2",
                    "-f",
                    "flv",
                    &url,
                ])
                .status()
        })
        .await
        .unwrap()
        .expect("spawn ffmpeg");
        assert!(status.success(), "ffmpeg RTMP push failed with {status}");
        let (got_video, got_audio) = bridge_task.await.unwrap();
        assert!(got_video > 0, "expected decoded BGRA video frames > 0");
        assert!(got_audio > 0, "expected decoded PCM audio packets > 0");
        let saw_stats = {
            let q = updates.lock().unwrap();
            q.iter().any(|ev| {
                ev["@type"] == "updateRtmpStatus"
                    && ev["rooms"].as_array().is_some_and(|arr| {
                        arr.iter().any(|r| {
                            r["chatId"] == "group_ffmpeg"
                                && r["videoFrames"].as_u64().unwrap_or(0) > 0
                                && r["audioFrames"].as_u64().unwrap_or(0) > 0
                        })
                    })
            })
        };
        assert!(
            saw_stats,
            "expected RTMP status updates with video & audio frames"
        );
        mgr.stop();
    }

    #[tokio::test]
    async fn persists_rtmp_config_and_room_key_across_restarts() {
        let dir = std::env::temp_dir().join(format!("yh_rtmp_cfg_{}", std::process::id()));
        let _ = std::fs::create_dir_all(&dir);
        let cfg_path = dir.join("rtmp_config.json");

        {
            let updates = Arc::new(Mutex::new(std::collections::VecDeque::new()));
            let mut mgr = RtmpServerManager::with_storage(updates, cfg_path.clone());
            mgr.register_room("group_cfg", "room_1", None);
            mgr.configure(RtmpConfigureArgs {
                bind_ip: Some("0.0.0.0"),
                port: Some(19360),
                bitrate_kbps: Some(6500),
                chat_id: Some("group_cfg"),
                stream_key: Some("my_saved_key_42"),
                regenerate_key: false,
                hwaccel: Some("d3d11va"),
                threads: Some(4),
                low_latency: Some(false),
                buffer_ms: Some(150),
                max_fps: Some(60),
                scale_preset: Some("1080p"),
                local_audio_mute: Some(true),
                ..Default::default()
            })
            .await
            .unwrap();
        }

        // 模拟应用重启：新建管理器并重新注册同一房间，配置和推流密钥应保持不变。
        let updates2 = Arc::new(Mutex::new(std::collections::VecDeque::new()));
        let mgr2 = RtmpServerManager::with_storage(updates2, cfg_path.clone());
        let st = mgr2.register_room("group_cfg", "room_2", None);
        assert_eq!(st["bindIp"].as_str(), Some("0.0.0.0"));
        assert_eq!(st["requestedPort"].as_u64(), Some(19360));
        assert_eq!(st["bitrateKbps"].as_u64(), Some(6500));
        assert_eq!(st["hwaccel"].as_str(), Some("d3d11va"));
        assert_eq!(st["decodeThreads"].as_u64(), Some(4));
        assert_eq!(st["lowLatency"].as_bool(), Some(false));
        assert_eq!(st["bufferMs"].as_u64(), Some(150));
        assert_eq!(st["maxFps"].as_u64(), Some(60));
        assert_eq!(st["scalePreset"].as_str(), Some("1080p"));
        assert_eq!(st["localAudioMute"].as_bool(), Some(true));
        let rooms = st["rooms"].as_array().unwrap();
        assert_eq!(rooms[0]["streamKey"].as_str(), Some("my_saved_key_42"));

        // 模拟多窗口同步：另一个管理器更新磁盘配置后，原管理器自动读取最新值。
        let updates3 = Arc::new(Mutex::new(std::collections::VecDeque::new()));
        let mut mgr3 = RtmpServerManager::with_storage(updates3, cfg_path.clone());
        std::thread::sleep(std::time::Duration::from_millis(25));
        mgr3.configure(RtmpConfigureArgs {
            port: Some(19361),
            buffer_ms: Some(250),
            ..Default::default()
        })
        .await
        .unwrap();
        let synced = mgr2.status(Some("group_cfg"));
        assert_eq!(synced["requestedPort"].as_u64(), Some(19361));
        assert_eq!(synced["bufferMs"].as_u64(), Some(250));

        let _ = std::fs::remove_dir_all(&dir);
    }
}
