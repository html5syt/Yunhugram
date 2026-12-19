//! RTMP 解码画面与伴音的本机回环传输通道，供桌面端外部画布窗口直接取帧发布到通话服务。
use std::{
    net::{IpAddr, Ipv4Addr, SocketAddr},
    sync::Arc,
};
use tokio::{
    io::{AsyncBufReadExt, AsyncWriteExt, BufReader},
    net::{TcpListener, TcpStream},
    sync::{broadcast, oneshot},
    task::JoinHandle,
};

#[derive(Clone)]
struct BridgePacket {
    chat_id: String,
    payload: Arc<Vec<u8>>,
}

/// ???????????????????????? BGRA ???? 16 ? PCM ???
pub struct RtmpBridgeHub {
    port: u16,
    tx: broadcast::Sender<BridgePacket>,
    shutdown_tx: Option<oneshot::Sender<()>>,
    task: Option<JoinHandle<()>>,
}

impl RtmpBridgeHub {
    pub async fn start() -> std::io::Result<Self> {
        let listener = TcpListener::bind(SocketAddr::new(IpAddr::V4(Ipv4Addr::LOCALHOST), 0)).await?;
        let port = listener.local_addr()?.port();
        let (tx, _) = broadcast::channel::<BridgePacket>(24);
        let (shutdown_tx, mut shutdown_rx) = oneshot::channel::<()>();
        let hub_tx = tx.clone();

        let task = tokio::spawn(async move {
            loop {
                tokio::select! {
                    _ = &mut shutdown_rx => break,
                    accepted = listener.accept() => {
                        match accepted {
                            Ok((stream, _)) => {
                                let rx = hub_tx.subscribe();
                                tokio::spawn(async move {
                                    let _ = serve_client(stream, rx).await;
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
            tx,
            shutdown_tx: Some(shutdown_tx),
            task: Some(task),
        })
    }

    pub fn port(&self) -> u16 {
        self.port
    }

    pub fn sender(&self) -> RtmpBridgeSender {
        RtmpBridgeSender { tx: self.tx.clone() }
    }

    pub fn stop(&mut self) {
        if let Some(tx) = self.shutdown_tx.take() {
            let _ = tx.send(());
        }
        if let Some(task) = self.task.take() {
            task.abort();
        }
    }
}

#[derive(Clone)]
pub struct RtmpBridgeSender {
    tx: broadcast::Sender<BridgePacket>,
}

impl RtmpBridgeSender {
    /// ???????? BGRA ???[0x59][1][width:u32][height:u32][len:u32][bgra...]
    pub fn publish_video(&self, chat_id: &str, width: u32, height: u32, bgra: &[u8]) {
        if self.tx.receiver_count() == 0 || bgra.is_empty() {
            return;
        }
        let mut buf = Vec::with_capacity(14 + bgra.len());
        buf.push(0x59);
        buf.push(1);
        buf.extend_from_slice(&width.to_le_bytes());
        buf.extend_from_slice(&height.to_le_bytes());
        buf.extend_from_slice(&(bgra.len() as u32).to_le_bytes());
        buf.extend_from_slice(bgra);
        let _ = self.tx.send(BridgePacket {
            chat_id: chat_id.to_owned(),
            payload: Arc::new(buf),
        });
    }

    /// ?????????? 16 ? PCM?[0x59][2][sample_rate:u32][channels:u32][len:u32][pcm...]
    pub fn publish_audio(&self, chat_id: &str, sample_rate: u32, channels: u8, pcm: &[i16]) {
        if self.tx.receiver_count() == 0 || pcm.is_empty() {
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
        let _ = self.tx.send(BridgePacket {
            chat_id: chat_id.to_owned(),
            payload: Arc::new(buf),
        });
    }
}

async fn serve_client(
    stream: TcpStream,
    mut rx: broadcast::Receiver<BridgePacket>,
) -> std::io::Result<()> {
    let _ = stream.set_nodelay(true);
    let (read_half, mut write_half) = stream.into_split();
    let mut reader = BufReader::new(read_half);
    let mut filter_chat = String::new();
    let _ = tokio::time::timeout(
        std::time::Duration::from_millis(800),
        reader.read_line(&mut filter_chat),
    )
    .await;
    let filter_chat = filter_chat.trim().to_owned();

    loop {
        match rx.recv().await {
            Ok(pkt) => {
                if !filter_chat.is_empty() && filter_chat != "*" && pkt.chat_id != filter_chat {
                    continue;
                }
                if write_half.write_all(&pkt.payload).await.is_err() {
                    break;
                }
            }
            Err(broadcast::error::RecvError::Lagged(_)) => continue,
            Err(broadcast::error::RecvError::Closed) => break,
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use tokio::io::AsyncReadExt;

    #[tokio::test]
    async fn bridge_hub_broadcasts_video_and_audio_packets() {
        let mut hub = RtmpBridgeHub::start().await.expect("start hub");
        let port = hub.port();
        let sender = hub.sender();

        let mut client = TcpStream::connect(("127.0.0.1", port))
            .await
            .expect("connect");
        client.write_all(b"chat_42\n").await.unwrap();
        tokio::time::sleep(std::time::Duration::from_millis(30)).await;

        sender.publish_video("chat_42", 2, 2, &[1u8; 16]);
        sender.publish_audio("chat_42", 48000, 2, &[120i16, -120i16]);

        let mut hdr = [0u8; 14];
        client.read_exact(&mut hdr).await.unwrap();
        assert_eq!(&hdr[0..2], &[0x59, 1]);
        assert_eq!(u32::from_le_bytes(hdr[2..6].try_into().unwrap()), 2);
        assert_eq!(u32::from_le_bytes(hdr[6..10].try_into().unwrap()), 2);
        assert_eq!(u32::from_le_bytes(hdr[10..14].try_into().unwrap()), 16);
        let mut body = vec![0u8; 16];
        client.read_exact(&mut body).await.unwrap();
        assert_eq!(body, vec![1u8; 16]);

        client.read_exact(&mut hdr).await.unwrap();
        assert_eq!(&hdr[0..2], &[0x59, 2]);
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
