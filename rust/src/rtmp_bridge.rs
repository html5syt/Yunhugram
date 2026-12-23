//! RTMP 音视频本机回环传输通道，供全平台（Windows/Android/iOS/macOS/Linux）硬件解码器低延迟取流并注入通话房间。
//! 握手首行支持通道隔离，彻底消除高帧率视频解码阻塞音频导致的卡顿：
//! - `<chat_id> audio\n`：仅接收伴音（Type 2）
//! - `<chat_id> video\n`：仅接收视频（Type 1 / 3 / 4）
//! - `<chat_id>\n`：兼容模式，同时接收音视频
//!
//! 统一 14 字节小端帧头 `[0x59][kind:u8][a:u32][b:u32][len:u32][payload...]`：
//! - Type 1: `a=width, b=height`, payload 为原始 BGRA 画面
//! - Type 2: `a=sample_rate, b=channels`, payload 为 48kHz 小端 16 位交错 PCM 伴音
//! - Type 3: `a=width, b=(height & 0x7fffffff) | (keyframe ? 0x80000000 : 0)`, payload 为 Annex-B H.264 访问单元
//! - Type 4: `a=width, b=(height & 0x7fffffff) | (keyframe ? 0x80000000 : 0)`, payload 为 Annex-B HEVC(H.265) 访问单元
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

const MAX_CACHED_GOP_FRAMES: usize = 180;

#[derive(Clone, Copy, PartialEq, Eq)]
enum ClientChannelMode {
    Both,
    AudioOnly,
    VideoOnly,
}

#[derive(Clone)]
struct AudioPacket {
    chat_id: String,
    payload: Arc<Vec<u8>>,
}

#[derive(Clone)]
struct EncodedVideoPacket {
    chat_id: String,
    codec_kind: u8,
    seq: u64,
    keyframe: bool,
    payload: Arc<Vec<u8>>,
}

#[derive(Default)]
struct CachedGop {
    codec_kind: u8,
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
/// - H.264 / HEVC 码流缓存当前完整 GOP（关键帧及后续参考帧）并实时广播，新连接解码器可连续无花屏立即出图；
/// - 伴音经独立大容量低延迟广播频道连续送达，与视频通道彻底解耦。
pub struct RtmpBridgeHub {
    port: u16,
    video_slots: Arc<VideoSlotState>,
    video_lock: Arc<Mutex<HashMap<String, LatestVideoEntry>>>,
    encoded_gops: Arc<Mutex<HashMap<String, CachedGop>>>,
    video_tx: broadcast::Sender<EncodedVideoPacket>,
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
        let encoded_gops: Arc<Mutex<HashMap<String, CachedGop>>> =
            Arc::new(Mutex::new(HashMap::new()));
        let (video_tx, _) = broadcast::channel::<EncodedVideoPacket>(512);
        let (audio_tx, _) = broadcast::channel::<AudioPacket>(512);
        let (shutdown_tx, mut shutdown_rx) = oneshot::channel::<()>();

        let slots_bg = video_slots.clone();
        let lock_bg = video_lock.clone();
        let gop_bg = encoded_gops.clone();
        let video_bg = video_tx.clone();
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
                                let vrx = video_bg.subscribe();
                                let arx = audio_bg.subscribe();
                                tokio::spawn(async move {
                                    let _ = serve_client(stream, slots, vlock, glock, vrx, arx).await;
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
            encoded_gops,
            video_tx,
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
            encoded_gops: self.encoded_gops.clone(),
            video_tx: self.video_tx.clone(),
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
        if let Ok(mut map) = self.encoded_gops.lock() {
            map.clear();
        }
    }
}

#[derive(Clone)]
pub struct RtmpBridgeSender {
    video_slots: Arc<VideoSlotState>,
    video_lock: Arc<Mutex<HashMap<String, LatestVideoEntry>>>,
    encoded_gops: Arc<Mutex<HashMap<String, CachedGop>>>,
    video_tx: broadcast::Sender<EncodedVideoPacket>,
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

    /// 推送 Annex-B H.264 访问单元（Type 3）供平台原生硬件解码器直接解码。
    pub fn publish_h264(
        &self,
        chat_id: &str,
        width: u32,
        height: u32,
        keyframe: bool,
        annex_b: &[u8],
    ) {
        self.publish_encoded_video(3, chat_id, width, height, keyframe, annex_b);
    }

    /// 推送 Annex-B HEVC(H.265) 访问单元（Type 4）供平台原生硬件解码器直接解码。
    pub fn publish_hevc(
        &self,
        chat_id: &str,
        width: u32,
        height: u32,
        keyframe: bool,
        annex_b: &[u8],
    ) {
        self.publish_encoded_video(4, chat_id, width, height, keyframe, annex_b);
    }

    fn publish_encoded_video(
        &self,
        codec_kind: u8,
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
        buf.push(codec_kind);
        buf.extend_from_slice(&width.to_le_bytes());
        let h_with_flag = (height & 0x7fff_ffff) | if keyframe { 0x8000_0000 } else { 0 };
        buf.extend_from_slice(&h_with_flag.to_le_bytes());
        buf.extend_from_slice(&(annex_b.len() as u32).to_le_bytes());
        buf.extend_from_slice(annex_b);
        let payload = Arc::new(buf);
        let seq = if let Ok(mut map) = self.encoded_gops.lock() {
            let gop = map.entry(chat_id.to_owned()).or_default();
            if gop.codec_kind != codec_kind {
                gop.codec_kind = codec_kind;
                gop.frames.clear();
            }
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
        let _ = self.video_tx.send(EncodedVideoPacket {
            chat_id: chat_id.to_owned(),
            codec_kind,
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
        if let Ok(mut map) = self.encoded_gops.lock() {
            map.remove(chat_id);
        }
    }

    /// 推送一段 16 位小端交错 PCM 伴音（Type 2）。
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

fn parse_handshake(line: &str) -> Option<(String, ClientChannelMode)> {
    let trimmed = line.trim();
    if trimmed.is_empty() {
        return None;
    }
    let mut parts = trimmed.split_whitespace();
    let chat_id = parts.next()?.to_owned();
    let mode = match parts.next() {
        Some("audio") => ClientChannelMode::AudioOnly,
        Some("video") => ClientChannelMode::VideoOnly,
        _ => ClientChannelMode::Both,
    };
    Some((chat_id, mode))
}

async fn serve_client(
    stream: TcpStream,
    video_slots: Arc<VideoSlotState>,
    video_lock: Arc<Mutex<HashMap<String, LatestVideoEntry>>>,
    encoded_gops: Arc<Mutex<HashMap<String, CachedGop>>>,
    mut video_rx: broadcast::Receiver<EncodedVideoPacket>,
    mut audio_rx: broadcast::Receiver<AudioPacket>,
) -> std::io::Result<()> {
    let (read_half, mut write_half) = stream.into_split();
    let mut reader = BufReader::new(read_half);
    let mut line = String::new();
    let n = reader.read_line(&mut line).await?;
    if n == 0 {
        return Ok(());
    }
    let Some((chat_id, mode)) = parse_handshake(&line) else {
        return Ok(());
    };

    // 纯音频通道：绝不等待或写入任何视频包，彻底杜绝高帧率画面解码拖慢伴音。
    if mode == ClientChannelMode::AudioOnly {
        loop {
            match audio_rx.recv().await {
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
        return Ok(());
    }

    let mut last_sent_seq = 0u64;
    let mut last_video_seq = 0u64;
    let mut active_codec_kind = 0u8;
    let mut got_keyframe = false;

    // 1. 回放当前 GOP 缓存（从最近关键帧到最新帧），确保晚连入的硬件解码器立即无缝出图。
    let (initial_codec, initial_gop) = encoded_gops
        .lock()
        .ok()
        .and_then(|map| map.get(&chat_id).map(|g| (g.codec_kind, g.frames.clone())))
        .unwrap_or_default();
    if !initial_gop.is_empty() {
        active_codec_kind = initial_codec;
        for (seq, payload) in initial_gop {
            write_half.write_all(&payload).await?;
            last_video_seq = seq;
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

    if mode == ClientChannelMode::VideoOnly {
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
                pkt_res = video_rx.recv() => {
                    match pkt_res {
                        Ok(pkt) => {
                            if pkt.chat_id == chat_id {
                                if pkt.codec_kind != active_codec_kind {
                                    active_codec_kind = pkt.codec_kind;
                                    got_keyframe = false;
                                }
                                if pkt.seq != 0 && pkt.seq <= last_video_seq {
                                    continue;
                                }
                                if pkt.keyframe {
                                    got_keyframe = true;
                                }
                                if got_keyframe {
                                    write_half.write_all(&pkt.payload).await?;
                                    write_half.flush().await?;
                                    last_video_seq = pkt.seq;
                                }
                            }
                        }
                        Err(broadcast::error::RecvError::Lagged(_)) => {
                            got_keyframe = false;
                            continue;
                        }
                        Err(broadcast::error::RecvError::Closed) => break,
                    }
                }
            }
        }
        return Ok(());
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
            pkt_res = video_rx.recv() => {
                match pkt_res {
                    Ok(pkt) => {
                        if pkt.chat_id == chat_id {
                            if pkt.codec_kind != active_codec_kind {
                                active_codec_kind = pkt.codec_kind;
                                got_keyframe = false;
                            }
                            if pkt.seq != 0 && pkt.seq <= last_video_seq {
                                continue;
                            }
                            if pkt.keyframe {
                                got_keyframe = true;
                            }
                            if got_keyframe {
                                write_half.write_all(&pkt.payload).await?;
                                write_half.flush().await?;
                                last_video_seq = pkt.seq;
                            }
                        }
                    }
                    Err(broadcast::error::RecvError::Lagged(_)) => {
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

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::io::AsyncReadExt;

    #[tokio::test]
    async fn split_audio_and_video_channels_isolate_hevc_and_pcm() {
        let mut hub = RtmpBridgeHub::start().await.expect("bridge start");
        let port = hub.port();
        let sender = hub.sender();

        let mut audio_sock = TcpStream::connect(("127.0.0.1", port)).await.unwrap();
        audio_sock
            .write_all(
                b"room_split audio
",
            )
            .await
            .unwrap();
        audio_sock.flush().await.unwrap();

        let mut video_sock = TcpStream::connect(("127.0.0.1", port)).await.unwrap();
        video_sock
            .write_all(
                b"room_split video
",
            )
            .await
            .unwrap();
        video_sock.flush().await.unwrap();

        tokio::time::sleep(std::time::Duration::from_millis(30)).await;

        sender.publish_hevc("room_split", 1920, 1080, true, &[0, 0, 0, 1, 0x40, 0x01]);
        sender.publish_audio("room_split", 48000, 2, &[1000, -1000, 2000, -2000]);

        let mut a_hdr = [0u8; 14];
        audio_sock.read_exact(&mut a_hdr).await.unwrap();
        assert_eq!(a_hdr[0], 0x59);
        assert_eq!(a_hdr[1], 2);

        let mut v_hdr = [0u8; 14];
        video_sock.read_exact(&mut v_hdr).await.unwrap();
        assert_eq!(v_hdr[0], 0x59);
        assert_eq!(v_hdr[1], 4);
        assert_eq!(u32::from_le_bytes(v_hdr[2..6].try_into().unwrap()), 1920);
        assert_eq!(
            u32::from_le_bytes(v_hdr[6..10].try_into().unwrap()) & 0x7fff_ffff,
            1080
        );

        hub.stop();
    }
}
