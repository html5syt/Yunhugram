//! RTMP 音视频本机回环传输通道，供全平台（Windows/Android/iOS/macOS/Linux）硬件解码器低延迟取流并注入通话房间。
//! 统一 14 字节小端帧头 `[0x59][kind:u8][a:u32][b:u32][len:u32][payload...]`：
//! - Type 1: `a=width, b=height`, payload 为原始 BGRA 画面
//! - Type 2: `a=sample_rate, b=channels`, payload 为 48kHz 小端 16 位交错 PCM 伴音
//! - Type 3: `a=width, b=(height & 0x7fffffff) | (keyframe ? 0x80000000 : 0)`, payload 为 Annex-B H.264 访问单元
use std::{
    collections::HashMap,
    net::{IpAddr, Ipv4Addr, SocketAddr},
    sync::{Arc, Mutex},
};
use tokio::{
    io::{AsyncBufReadExt, AsyncWriteExt, BufReader},
    net::{TcpListener, TcpStream},
    sync::{Notify, broadcast, oneshot},
    task::JoinHandle,
};

const MAX_CACHED_GOP_FRAMES: usize = 120;

#[derive(Clone)]
struct AudioPacket {
    chat_id: String,
    payload: Arc<Vec<u8>>,
}

#[derive(Clone)]
struct H264Packet {
    chat_id: String,
    seq: u64,
    keyframe: bool,
    payload: Arc<Vec<u8>>,
}

#[derive(Default)]
struct CachedGop {
    next_seq: u64,
    frames: Vec<(u64, Arc<Vec<u8>>)>,
}

#[derive(Clone)]
struct LatestVideoEntry {
    seq: u64,
    payload: Arc<Vec<u8>>,
}

#[derive(Default)]
struct VideoSlotState {
    notify: Notify,
}

/// 本机回环分发中心：
/// - 原始画面保留最新帧实现零排队；
/// - H.264 码流缓存当前完整 GOP（关键帧及后续参考帧）并实时广播，新连接解码器可连续无花屏立即出图；
/// - 伴音经低延迟广播频道连续送达。
pub struct RtmpBridgeHub {
    port: u16,
    video_slots: Arc<VideoSlotState>,
    video_lock: Arc<Mutex<HashMap<String, LatestVideoEntry>>>,
    h264_gops: Arc<Mutex<HashMap<String, CachedGop>>>,
    h264_tx: broadcast::Sender<H264Packet>,
    audio_tx: broadcast::Sender<AudioPacket>,
    shutdown_tx: Option<oneshot::Sender<()>>,
    task: Option<JoinHandle<()>>,
}

impl RtmpBridgeHub {
    pub async fn start() -> std::io::Result<Self> {
        let listener =
            TcpListener::bind(SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), 0)).await?;
        let port = listener.local_addr()?.port();
        let video_slots = Arc::new(VideoSlotState::default());
        let video_lock: Arc<Mutex<HashMap<String, LatestVideoEntry>>> =
            Arc::new(Mutex::new(HashMap::new()));
        let h264_gops: Arc<Mutex<HashMap<String, CachedGop>>> =
            Arc::new(Mutex::new(HashMap::new()));
        let (h264_tx, _) = broadcast::channel::<H264Packet>(256);
        let (audio_tx, _) = broadcast::channel::<AudioPacket>(128);
        let (shutdown_tx, mut shutdown_rx) = oneshot::channel::<()>();

        let slots_bg = video_slots.clone();
        let lock_bg = video_lock.clone();
        let gop_bg = h264_gops.clone();
        let h264_bg = h264_tx.clone();
        let audio_bg = audio_tx.clone();

        let task = tokio::spawn(async move {
            loop {
                tokio::select! {
                    _ = &mut shutdown_rx => break,
                    accepted = listener.accept() => {
                        match accepted {
                            Ok((stream, _)) => {
                                let _ = stream.set_nodelay(true);
                                let slots = slots_bg.clone();
                                let vlock = lock_bg.clone();
                                let glock = gop_bg.clone();
                                let hrx = h264_bg.subscribe();
                                let arx = audio_bg.subscribe();
                                tokio::spawn(async move {
                                    let _ = serve_client(stream, slots, vlock, glock, hrx, arx).await;
                                });
                            }
                            Err(_) => break,
                        }
                    }
                }
            }
        });

        Ok(Self {
            port,
            video_slots,
            video_lock,
            h264_gops,
            h264_tx,
            audio_tx,
            shutdown_tx: Some(shutdown_tx),
            task: Some(task),
        })
    }

    pub fn port(&self) -> u16 {
        self.port
    }

    pub fn sender(&self) -> RtmpBridgeSender {
        RtmpBridgeSender {
            video_slots: self.video_slots.clone(),
            video_lock: self.video_lock.clone(),
            h264_gops: self.h264_gops.clone(),
            h264_tx: self.h264_tx.clone(),
            audio_tx: self.audio_tx.clone(),
        }
    }

    pub fn stop(&mut self) {
        if let Some(tx) = self.shutdown_tx.take() {
            let _ = tx.send(());
        }
        if let Some(task) = self.task.take() {
            task.abort();
        }
        if let Ok(mut map) = self.video_lock.lock() {
            map.clear();
        }
        if let Ok(mut map) = self.h264_gops.lock() {
            map.clear();
        }
    }
}

#[derive(Clone)]
pub struct RtmpBridgeSender {
    video_slots: Arc<VideoSlotState>,
    video_lock: Arc<Mutex<HashMap<String, LatestVideoEntry>>>,
    h264_gops: Arc<Mutex<HashMap<String, CachedGop>>>,
    h264_tx: broadcast::Sender<H264Packet>,
    audio_tx: broadcast::Sender<AudioPacket>,
}

impl RtmpBridgeSender {
    /// 写入最新一帧 BGRA 视频画面（兼容按需软件画面推送）。
    #[allow(dead_code)]
    pub fn publish_video(&self, chat_id: &str, width: u32, height: u32, bgra: &[u8]) {
        if bgra.is_empty() {
            return;
        }
        let mut buf = Vec::with_capacity(14 + bgra.len());
        buf.push(0x59);
        buf.push(1);
        buf.extend_from_slice(&width.to_le_bytes());
        buf.extend_from_slice(&height.to_le_bytes());
        buf.extend_from_slice(&(bgra.len() as u32).to_le_bytes());
        buf.extend_from_slice(bgra);
        let payload = Arc::new(buf);
        if let Ok(mut map) = self.video_lock.lock() {
            let next_seq = map.get(chat_id).map_or(1, |e| e.seq.wrapping_add(1).max(1));
            map.insert(
                chat_id.to_owned(),
                LatestVideoEntry {
                    seq: next_seq,
                    payload,
                },
            );
        }
        self.video_slots.notify.notify_waiters();
    }

    /// 推送 Annex-B H.264 访问单元供平台原生硬件解码器直接解码。
    pub fn publish_h264(
        &self,
        chat_id: &str,
        width: u32,
        height: u32,
        keyframe: bool,
        annex_b: &[u8],
    ) {
        if annex_b.is_empty() {
            return;
        }
        let mut buf = Vec::with_capacity(14 + annex_b.len());
        buf.push(0x59);
        buf.push(3);
        buf.extend_from_slice(&width.to_le_bytes());
        let h_with_flag = (height & 0x7fff_ffff) | if keyframe { 0x8000_0000 } else { 0 };
        buf.extend_from_slice(&h_with_flag.to_le_bytes());
        buf.extend_from_slice(&(annex_b.len() as u32).to_le_bytes());
        buf.extend_from_slice(annex_b);
        let payload = Arc::new(buf);
        let seq = if let Ok(mut map) = self.h264_gops.lock() {
            let gop = map.entry(chat_id.to_owned()).or_default();
            gop.next_seq = gop.next_seq.wrapping_add(1).max(1);
            let s = gop.next_seq;
            if keyframe {
                gop.frames.clear();
                gop.frames.push((s, payload.clone()));
            } else if !gop.frames.is_empty() && gop.frames.len() < MAX_CACHED_GOP_FRAMES {
                gop.frames.push((s, payload.clone()));
            }
            s
        } else {
            0
        };
        let _ = self.h264_tx.send(H264Packet {
            chat_id: chat_id.to_owned(),
            seq,
            keyframe,
            payload,
        });
    }

    /// 清除指定会话缓存的视频帧（推流断开时调用）。
    pub fn clear_video(&self, chat_id: &str) {
        if let Ok(mut map) = self.video_lock.lock() {
            map.remove(chat_id);
        }
        if let Ok(mut map) = self.h264_gops.lock() {
            map.remove(chat_id);
        }
    }

    /// 推送一段 16 位小端交错 PCM 伴音。
    pub fn publish_audio(&self, chat_id: &str, sample_rate: u32, channels: u16, pcm: &[i16]) {
        if pcm.is_empty() {
            return;
        }
        let byte_len = pcm.len() * 2;
        let mut buf = Vec::with_capacity(14 + byte_len);
        buf.push(0x59);
        buf.push(2);
        buf.extend_from_slice(&sample_rate.to_le_bytes());
        buf.extend_from_slice(&(channels as u32).to_le_bytes());
        buf.extend_from_slice(&(byte_len as u32).to_le_bytes());
        for &s in pcm {
            buf.extend_from_slice(&s.to_le_bytes());
        }
        let _ = self.audio_tx.send(AudioPacket {
            chat_id: chat_id.to_owned(),
            payload: Arc::new(buf),
        });
    }
}

async fn serve_client(
    stream: TcpStream,
    video_slots: Arc<VideoSlotState>,
    video_lock: Arc<Mutex<HashMap<String, LatestVideoEntry>>>,
    h264_gops: Arc<Mutex<HashMap<String, CachedGop>>>,
    mut h264_rx: broadcast::Receiver<H264Packet>,
    mut audio_rx: broadcast::Receiver<AudioPacket>,
) -> std::io::Result<()> {
    let (read_half, mut write_half) = stream.into_split();
    let mut reader = BufReader::new(read_half);
    let mut line = String::new();
    let n = reader.read_line(&mut line).await?;
    if n == 0 {
        return Ok(());
    }
    let chat_id = line.trim().to_owned();
    if chat_id.is_empty() {
        return Ok(());
    }

    let mut last_sent_seq = 0u64;
    let mut last_h264_seq = 0u64;
    let mut got_keyframe = false;

    // 1. 回放当前 GOP 缓存（从最近关键帧到最新帧），确保晚连入的硬件解码器立即无缝出图。
    let initial_gop: Vec<(u64, Arc<Vec<u8>>)> = h264_gops
        .lock()
        .ok()
        .and_then(|map| map.get(&chat_id).map(|g| g.frames.clone()))
        .unwrap_or_default();
    if !initial_gop.is_empty() {
        for (seq, payload) in initial_gop {
            write_half.write_all(&payload).await?;
            last_h264_seq = seq;
            got_keyframe = true;
        }
        write_half.flush().await?;
    }

    // 2. 若已有缓存的 BGRA 帧，同步送出。
    let initial_bgra = video_lock.lock().ok().and_then(|map| {
        map.get(&chat_id)
            .map(|entry| (entry.seq, entry.payload.clone()))
    });
    if let Some((seq, payload)) = initial_bgra {
        write_half.write_all(&payload).await?;
        write_half.flush().await?;
        last_sent_seq = seq;
    }

    loop {
        let notified = video_slots.notify.notified();
        tokio::select! {
            _ = notified => {
                let next_video = video_lock.lock().ok().and_then(|map| {
                    map.get(&chat_id).and_then(|entry| {
                        if entry.seq != last_sent_seq {
                            Some((entry.seq, entry.payload.clone()))
                        } else {
                            None
                        }
                    })
                });
                if let Some((seq, payload)) = next_video {
                    write_half.write_all(&payload).await?;
                    write_half.flush().await?;
                    last_sent_seq = seq;
                }
            }
            h264 = h264_rx.recv() => {
                match h264 {
                    Ok(pkt) => {
                        if pkt.chat_id == chat_id {
                            if pkt.seq != 0 && pkt.seq <= last_h264_seq {
                                continue;
                            }
                            if pkt.keyframe {
                                got_keyframe = true;
                            }
                            if got_keyframe {
                                write_half.write_all(&pkt.payload).await?;
                                write_half.flush().await?;
                                last_h264_seq = pkt.seq;
                            }
                        }
                    }
                    Err(broadcast::error::RecvError::Lagged(_)) => {
                        // 拥塞丢帧时等待下一个关键帧重新同步，避免花屏。
                        got_keyframe = false;
                        continue;
                    }
                    Err(broadcast::error::RecvError::Closed) => break,
                }
            }
            audio = audio_rx.recv() => {
                match audio {
                    Ok(pkt) => {
                        if pkt.chat_id == chat_id {
                            write_half.write_all(&pkt.payload).await?;
                            write_half.flush().await?;
                        }
                    }
                    Err(broadcast::error::RecvError::Lagged(_)) => continue,
                    Err(broadcast::error::RecvError::Closed) => break,
                }
            }
        }
    }
    Ok(())
}
