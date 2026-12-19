//! RTMP 解码画面与伴音的本机回环传输通道，供桌面端离屏画布窗口低延迟取帧并发布到通话房间。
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

#[derive(Clone)]
struct AudioPacket {
    chat_id: String,
    payload: Arc<Vec<u8>>,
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

/// 本机回环分发中心：视频只保留最新一帧避免积压延迟，伴音使用低延迟广播通道连续送达。
pub struct RtmpBridgeHub {
    port: u16,
    video_slots: Arc<VideoSlotState>,
    video_lock: Arc<Mutex<HashMap<String, LatestVideoEntry>>>,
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
        let (audio_tx, _) = broadcast::channel::<AudioPacket>(48);
        let (shutdown_tx, mut shutdown_rx) = oneshot::channel::<()>();

        let slots_bg = video_slots.clone();
        let lock_bg = video_lock.clone();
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
                                let arx = audio_bg.subscribe();
                                tokio::spawn(async move {
                                    let _ = serve_client(stream, slots, vlock, arx).await;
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
    }
}

#[derive(Clone)]
pub struct RtmpBridgeSender {
    video_slots: Arc<VideoSlotState>,
    video_lock: Arc<Mutex<HashMap<String, LatestVideoEntry>>>,
    audio_tx: broadcast::Sender<AudioPacket>,
}

impl RtmpBridgeSender {
    /// 写入最新一帧 BGRA 视频画面：[0x59][1][width:u32][height:u32][len:u32][bgra...]
    /// 直接覆盖旧帧并唤醒读取端，确保零排队延迟，且新连接的画布窗口能立即拿到首帧。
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

    /// 清除指定房间的缓存视频帧（推流断开时调用）。
    pub fn clear_video(&self, chat_id: &str) {
        if let Ok(mut map) = self.video_lock.lock() {
            map.remove(chat_id);
        }
    }

    /// 发送一段交错 16 位 PCM 伴音：[0x59][2][sample_rate:u32][channels:u32][len:u32][pcm...]
    pub fn publish_audio(&self, chat_id: &str, sample_rate: u32, channels: u8, pcm: &[i16]) {
        if self.audio_tx.receiver_count() == 0 || pcm.is_empty() {
            return;
        }
        let byte_len = pcm.len() * 2;
        let mut buf = Vec::with_capacity(14 + byte_len);
        buf.push(0x59);
        buf.push(2);
        buf.extend_from_slice(&sample_rate.to_le_bytes());
        buf.extend_from_slice(&(channels as u32).to_le_bytes());
        buf.extend_from_slice(&(byte_len as u32).to_le_bytes());
        for &sample in pcm {
            buf.extend_from_slice(&sample.to_le_bytes());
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

    let mut last_video_seq = 0u64;

    // 连接建立后立即补发当前最新帧，避免画布黑屏等待下一个关键帧。
    if let Some(entry) = video_lock
        .lock()
        .ok()
        .and_then(|m| m.get(&chat_id).cloned())
    {
        last_video_seq = entry.seq;
        write_half.write_all(&entry.payload).await?;
    }

    loop {
        let notified = video_slots.notify.notified();
        // 先检查是否已有比上次更新的视频帧，避免 notify 发生在检查之前导致漏发。
        let pending_video = video_lock
            .lock()
            .ok()
            .and_then(|m| m.get(&chat_id).cloned())
            .filter(|e| e.seq != last_video_seq);
        if let Some(entry) = pending_video {
            last_video_seq = entry.seq;
            write_half.write_all(&entry.payload).await?;
            continue;
        }

        tokio::select! {
            biased;
            audio_res = audio_rx.recv() => {
                match audio_res {
                    Ok(pkt) => {
                        if pkt.chat_id == chat_id {
                            write_half.write_all(&pkt.payload).await?;
                        }
                    }
                    Err(broadcast::error::RecvError::Lagged(_)) => continue,
                    Err(broadcast::error::RecvError::Closed) => break,
                }
            }
            _ = notified => {
                if let Some(entry) = video_lock
                    .lock()
                    .ok()
                    .and_then(|m| m.get(&chat_id).cloned())
                    .filter(|e| e.seq != last_video_seq)
                {
                    last_video_seq = entry.seq;
                    write_half.write_all(&entry.payload).await?;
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
    async fn bridge_delivers_latest_video_and_audio_packets() {
        let mut hub = RtmpBridgeHub::start().await.unwrap();
        let sender = hub.sender();
        // 连接前写入的视频帧应在新客户端接入后立即送达，且连续两帧只保留最新一帧
        sender.publish_video("g1", 2, 1, &[1, 2, 3, 255, 4, 5, 6, 255]);
        sender.publish_video("g1", 2, 1, &[10, 20, 30, 255, 40, 50, 60, 255]);

        let mut client =
            TcpStream::connect(SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), hub.port()))
                .await
                .unwrap();
        client.write_all(b"g1\n").await.unwrap();
        client.flush().await.unwrap();

        let mut hdr = [0u8; 14];
        client.read_exact(&mut hdr).await.unwrap();
        assert_eq!(hdr[0], 0x59);
        assert_eq!(hdr[1], 1);
        assert_eq!(u32::from_le_bytes(hdr[2..6].try_into().unwrap()), 2);
        assert_eq!(u32::from_le_bytes(hdr[6..10].try_into().unwrap()), 1);
        assert_eq!(u32::from_le_bytes(hdr[10..14].try_into().unwrap()), 8);
        let mut vbody = vec![0u8; 8];
        client.read_exact(&mut vbody).await.unwrap();
        assert_eq!(vbody, vec![10, 20, 30, 255, 40, 50, 60, 255]);

        sender.publish_audio("g1", 48000, 2, &[120, -120]);
        client.read_exact(&mut hdr).await.unwrap();
        assert_eq!(hdr[0], 0x59);
        assert_eq!(hdr[1], 2);
        assert_eq!(u32::from_le_bytes(hdr[2..6].try_into().unwrap()), 48000);
        assert_eq!(u32::from_le_bytes(hdr[6..10].try_into().unwrap()), 2);
        assert_eq!(u32::from_le_bytes(hdr[10..14].try_into().unwrap()), 4);
        let mut abody = vec![0u8; 4];
        client.read_exact(&mut abody).await.unwrap();
        assert_eq!(i16::from_le_bytes([abody[0], abody[1]]), 120);
        assert_eq!(i16::from_le_bytes([abody[2], abody[3]]), -120);

        hub.stop();
    }
}
