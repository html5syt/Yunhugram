//! 云湖 WebSocket 登录、连接保活与自动重连；更新通过共享队列返回 Dart。
use crate::{
    message_history,
    network::WS_URL,
    protocol::{MsgInput, WsPushMessage, WsWrapper},
};
use futures_util::{SinkExt, StreamExt};
use prost::Message;
use serde_json::{Value, json};
use std::{
    collections::VecDeque,
    sync::{
        Arc, Mutex,
        atomic::{AtomicBool, AtomicU64, Ordering},
    },
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use tokio::{
    sync::{Notify, mpsc},
    task::JoinHandle,
};
use tokio_tungstenite::{connect_async, tungstenite::Message as Frame};

pub type Updates = Arc<Mutex<VecDeque<Value>>>;
/// 只在互斥锁内移动结果，不执行网络或磁盘操作。
pub fn publish(queue: &Updates, value: Value) {
    if let Ok(mut q) = queue.lock() {
        q.push_back(value);
    }
}

/// 可在设置中动态调整的连接与保活超时（秒）。
#[derive(Clone)]
pub struct Timeouts {
    connect_secs: Arc<AtomicU64>,
    keepalive_secs: Arc<AtomicU64>,
}

impl Default for Timeouts {
    fn default() -> Self {
        Self {
            connect_secs: Arc::new(AtomicU64::new(20)),
            keepalive_secs: Arc::new(AtomicU64::new(45)),
        }
    }
}

impl Timeouts {
    pub fn update(&self, connect_secs: u64, keepalive_secs: u64) {
        self.connect_secs
            .store(connect_secs.clamp(5, 60), Ordering::Relaxed);
        self.keepalive_secs
            .store(keepalive_secs.clamp(25, 300), Ordering::Relaxed);
    }

    pub fn connect(&self) -> Duration {
        Duration::from_secs(self.connect_secs.load(Ordering::Relaxed).clamp(5, 60))
    }

    pub fn keepalive(&self) -> Duration {
        Duration::from_secs(self.keepalive_secs.load(Ordering::Relaxed).clamp(25, 300))
    }
}

type ActiveRetry = Arc<Mutex<Option<(u64, Arc<Notify>)>>>;
type ActiveOutgoing = Arc<Mutex<Option<(u64, String, mpsc::UnboundedSender<String>)>>>;

/// 连接控制不进入 HTTP 队列，且只作用于发起请求的会话。
#[derive(Clone, Default)]
pub struct RetryControl {
    active: ActiveRetry,
}

impl RetryControl {
    pub fn register(&self, generation: u64) -> Arc<Notify> {
        let retry = Arc::new(Notify::new());
        *self.active.lock().unwrap() = Some((generation, retry.clone()));
        retry
    }

    pub fn clear(&self) {
        *self.active.lock().unwrap() = None;
    }

    pub fn retry_now(&self, generation: u64) {
        if let Some((current, retry)) = &*self.active.lock().unwrap()
            && *current == generation
        {
            // 不保留通知，避免已开始的连接被重复点击打断。
            retry.notify_waiters();
        }
    }
}

/// 供实时草稿等低延迟控制消息直接写入 WebSocket 发送队列，避免被 HTTP 请求排队阻塞。
#[derive(Clone, Default)]
pub struct SocketSender {
    active: ActiveOutgoing,
}

impl SocketSender {
    pub fn register(
        &self,
        generation: u64,
        device_id: String,
        outgoing: mpsc::UnboundedSender<String>,
    ) {
        *self.active.lock().unwrap() = Some((generation, device_id, outgoing));
    }

    pub fn clear(&self) {
        *self.active.lock().unwrap() = None;
    }

    /// 立即向当前活跃会话发送草稿同步帧；会话不匹配或尚未连接时返回 false。
    pub fn send_draft(&self, generation: u64, chat_id: &str, input: &str) -> bool {
        let guard = self.active.lock().unwrap();
        let Some((current, device_id, outgoing)) = &*guard else {
            return false;
        };
        if *current != generation {
            return false;
        }
        let frame = json!({
            "seq": uuid::Uuid::new_v4().simple().to_string(),
            "cmd": "inputInfo",
            "data": {
                "chatId": chat_id,
                "input": input,
                "deviceId": device_id,
            }
        });
        outgoing.send(frame.to_string()).is_ok()
    }
}

/// 每个账号持有一个连接任务与上行发送通道，销毁时断开。
pub struct Connection {
    task: JoinHandle<()>,
    outgoing: mpsc::UnboundedSender<String>,
}

impl Connection {
    pub fn send_text(&self, payload: String) -> bool {
        self.outgoing.send(payload).is_ok()
    }

    pub fn sender(&self) -> mpsc::UnboundedSender<String> {
        self.outgoing.clone()
    }
}

impl Drop for Connection {
    fn drop(&mut self) {
        self.task.abort();
    }
}

#[allow(clippy::too_many_arguments)]
pub fn start(
    queue: Updates,
    user_id: String,
    token: String,
    device: String,
    platform: String,
    cache_dir: String,
    anti_recall: Arc<AtomicBool>,
    generation: u64,
    retry: Arc<Notify>,
    timeouts: Timeouts,
) -> Connection {
    let (outgoing, rx) = mpsc::unbounded_channel();
    let task = tokio::spawn(run(
        queue,
        user_id,
        token,
        device,
        platform,
        cache_dir,
        anti_recall,
        generation,
        retry,
        timeouts,
        rx,
    ));
    Connection { task, outgoing }
}

#[allow(clippy::too_many_arguments)]
async fn run(
    queue: Updates,
    user_id: String,
    token: String,
    device: String,
    platform: String,
    cache_dir: String,
    anti_recall: Arc<AtomicBool>,
    generation: u64,
    retry: Arc<Notify>,
    timeouts: Timeouts,
    mut outgoing_rx: mpsc::UnboundedReceiver<String>,
) {
    let mut delay = 1u64;
    let mut silent_reconnecting = false;
    loop {
        if !silent_reconnecting {
            publish(
                &queue,
                json!({"@type":"updateConnection","state":"connecting","generation":generation}),
            );
        }
        let mut was_online = false;
        let connect_timeout = timeouts.connect();
        if let Ok(Ok((mut socket, _))) =
            tokio::time::timeout(connect_timeout, connect_async(WS_URL)).await
        {
            let auth = json!({"seq":uuid::Uuid::new_v4().simple().to_string(),"cmd":"login","data":{"userId":user_id,"token":token,"deviceId":device,"platform":platform}});
            if socket
                .send(Frame::Text(auth.to_string().into()))
                .await
                .is_ok()
            {
                let mut interval = tokio::time::interval_at(
                    tokio::time::Instant::now() + Duration::from_millis(400),
                    Duration::from_secs(15),
                );
                let mut last = tokio::time::Instant::now();
                let mut online = false;
                loop {
                    tokio::select! {
                        Some(payload) = outgoing_rx.recv() => {
                            if socket.send(Frame::Text(payload.into())).await.is_err() {
                                break;
                            }
                        }
                        _=interval.tick()=> {
                            if last.elapsed() > timeouts.keepalive() {
                                break;
                            }
                            let frame=json!({"seq":uuid::Uuid::new_v4().simple().to_string(),"cmd":"heartbeat","data":{}});
                            if socket.send(Frame::Text(frame.to_string().into())).await.is_err() {break;}
                        }
                        message=socket.next()=> {
                            let command=match message {
                                Some(Ok(Frame::Binary(bytes)))=> {
                                    last = tokio::time::Instant::now();
                                    if let Ok(wrapper) = WsWrapper::decode(bytes.as_ref()) {
                                        let cmd = wrapper.info.map(|i| i.cmd);
                                        if let (Some(cmd_str), Some(any)) = (cmd.as_deref(), wrapper.data) {
                                            if cmd_str == "draft_input" {
                                                if let Ok(draft) = MsgInput::decode(any.value.as_slice()) {
                                                    publish(
                                                        &queue,
                                                        json!({
                                                            "@type": "updateDraft",
                                                            "chatId": draft.chat_id,
                                                            "input": draft.input,
                                                            "generation": generation,
                                                        }),
                                                    );
                                                }
                                            } else if matches!(
                                                cmd_str,
                                                "push_message"
                                                    | "edit_message"
                                                    | "recall_message"
                                                    | "blocked_message"
                                            ) && let Ok(push) =
                                                WsPushMessage::decode(any.value.as_slice())
                                            {
                                                if cmd_str == "push_message"
                                                    && matches!(push.content_type, 12 | 13)
                                                {
                                                    publish(
                                                        &queue,
                                                        json!({
                                                            "@type": "updateLive",
                                                            "cmd": "push_message_call",
                                                            "chatId": push.chat_id,
                                                            "chatType": push.chat_type,
                                                            "msgId": push.msg_id,
                                                            "generation": generation,
                                                        }),
                                                    );
                                                }
                                                let dir = cache_dir.clone();
                                                let uid = user_id.clone();
                                                let cmd_owned = cmd_str.to_owned();
                                                let keep = anti_recall.load(Ordering::Relaxed);
                                                let _ = tokio::task::spawn_blocking(move || {
                                                    let _ = message_history::record_ws_push_message(
                                                        &dir,
                                                        &uid,
                                                        &cmd_owned,
                                                        &push,
                                                        keep,
                                                    );
                                                })
                                                .await;
                                            }
                                        }
                                        cmd
                                    } else {
                                        None
                                    }
                                }
                                Some(Ok(Frame::Text(text)))=> {
                                    if text.contains("数据不合法") {break;}
                                    last = tokio::time::Instant::now();
                                    if let Ok(v) = serde_json::from_str::<Value>(&text) {
                                        let cmd = v["cmd"].as_str().map(str::to_owned);
                                        if cmd.as_deref() == Some("draft_input")
                                            && let Some(chat_id) = v["data"]["chatId"].as_str()
                                        {
                                            let input = v["data"]["input"].as_str().unwrap_or_default();
                                            publish(
                                                &queue,
                                                json!({
                                                    "@type": "updateDraft",
                                                    "chatId": chat_id,
                                                    "input": input,
                                                    "generation": generation,
                                                }),
                                            );
                                        }
                                        cmd
                                    } else {
                                        None
                                    }
                                }
                                Some(Ok(Frame::Ping(bytes)))=> {
                                    last = tokio::time::Instant::now();
                                    if socket.send(Frame::Pong(bytes)).await.is_err(){break;}
                                    continue;
                                }
                                Some(Ok(Frame::Pong(_)))=> {
                                    last = tokio::time::Instant::now();
                                    continue;
                                }
                                Some(Ok(Frame::Close(_)))|None|Some(Err(_))=>break,
                                _=>continue,
                            };
                            if let Some(cmd)=command {
                                // 只有收到已登录账号可获得的确认或推送，才显示已连接。
                                if matches!(cmd.as_str(), "bot_board_message" | "bot_board_message_dismiss") {
                                    publish(&queue, json!({"@type":"updateChatBoard","generation":generation}));
                                }
                                if cmd.starts_with("live_") || cmd.starts_with("call_") || cmd == "group_live_invite_add" || cmd == "offer" {
                                    publish(&queue, json!({"@type":"updateLive","cmd":cmd,"generation":generation}));
                                }
                                if matches!(
                                    cmd.as_str(),
                                    "login_ack"
                                        | "heartbeat_ack"
                                        | "push_message"
                                        | "stream_message"
                                        | "blocked_message"
                                        | "invite_apply"
                                        | "edit_message"
                                        | "recall_message"
                                        | "file_send_message"
                                        | "bot_board_message"
                                        | "bot_board_message_dismiss"
                                        | "group_live_invite_add"
                                        | "updateChatName"
                                        | "updateChatAvatar"
                                        | "draft_input"
                                ) {
                                    if !online {
                                        online = true;
                                        was_online = true;
                                        silent_reconnecting = false;
                                        delay = 1;
                                        publish(&queue,json!({"@type":"updateConnection","state":"online","generation":generation}));
                                    }
                                    if cmd!="heartbeat_ack" && cmd!="login_ack" && cmd!="draft_input" {
                                        publish(&queue,json!({"@type":"updateRefresh","generation":generation,"reason":cmd}));
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        // 在线期间偶发闪断时先静默快速重连一次，避免界面频繁闪现“连接中”。
        if was_online && !silent_reconnecting {
            silent_reconnecting = true;
            tokio::time::sleep(Duration::from_millis(350)).await;
            continue;
        }
        silent_reconnecting = false;
        wait_for_retry(&retry, Duration::from_secs(delay), || {
            let now = SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default();
            let retry_at_ms = (now + Duration::from_secs(delay)).as_millis() as u64;
            publish(
                &queue,
                json!({"@type":"updateConnection","state":"waiting","retryAtMs":retry_at_ms,"generation":generation}),
            );
            // 断开后让 HTTP 接口核验会话，不把“数据不合法”直接当作失效凭据。
            publish(
                &queue,
                json!({"@type":"updateRefresh","generation":generation,"reason":"connectionClosed"}),
            );
        }).await;
        delay = (delay * 2).min(15);
    }
}

/// 先监听重试，再报告等待状态，避免丢掉收到状态后立刻发来的重试。
async fn wait_for_retry(retry: &Notify, duration: Duration, waiting: impl FnOnce()) {
    let notified = retry.notified();
    let sleep = tokio::time::sleep(duration);
    waiting();
    tokio::select! { _ = notified => {}, _ = sleep => {} }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn only_current_session_can_skip_the_backoff() {
        let control = RetryControl::default();
        let retry = control.register(2);
        assert!(
            tokio::time::timeout(
                Duration::from_millis(10),
                wait_for_retry(&retry, Duration::from_secs(30), || control.retry_now(1)),
            )
            .await
            .is_err()
        );
        tokio::time::timeout(
            Duration::from_secs(1),
            wait_for_retry(&retry, Duration::from_secs(30), || control.retry_now(2)),
        )
        .await
        .unwrap();
    }

    #[test]
    fn timeouts_clamp_to_safe_bounds() {
        let timeouts = Timeouts::default();
        assert_eq!(timeouts.connect(), Duration::from_secs(20));
        assert_eq!(timeouts.keepalive(), Duration::from_secs(45));
        timeouts.update(2, 10);
        assert_eq!(timeouts.connect(), Duration::from_secs(5));
        assert_eq!(timeouts.keepalive(), Duration::from_secs(25));
        timeouts.update(120, 600);
        assert_eq!(timeouts.connect(), Duration::from_secs(60));
        assert_eq!(timeouts.keepalive(), Duration::from_secs(300));
    }
}
