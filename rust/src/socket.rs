//! 云湖 WebSocket 登录、检测与重连；更新通过共享队列返回 Dart。
use crate::{network::WS_URL, protocol::WsWrapper};
use futures_util::{SinkExt, StreamExt};
use prost::Message;
use serde_json::{Value, json};
use std::{
    collections::VecDeque,
    sync::{Arc, Mutex},
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use tokio::{sync::Notify, task::JoinHandle};
use tokio_tungstenite::{connect_async, tungstenite::Message as Frame};

pub type Updates = Arc<Mutex<VecDeque<Value>>>;
/// 只在互斥锁内移动结果，不执行网络或磁盘操作。
pub fn publish(queue: &Updates, value: Value) {
    if let Ok(mut q) = queue.lock() {
        q.push_back(value);
    }
}
/// 连接控制不进入 HTTP 队列，且只作用于发起请求的会话。
#[derive(Clone, Default)]
pub struct RetryControl {
    active: Arc<Mutex<Option<(u64, Arc<Notify>)>>>,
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
        if let Some((current, retry)) = &*self.active.lock().unwrap() {
            if *current == generation {
                // 不保留通知，避免已开始的连接被重复点击打断。
                retry.notify_waiters();
            }
        }
    }
}

/// 每个账号持有一个连接任务，销毁时断开。
pub struct Connection {
    task: JoinHandle<()>,
}

impl Drop for Connection {
    fn drop(&mut self) {
        self.task.abort();
    }
}

pub fn start(
    queue: Updates,
    user_id: String,
    token: String,
    device: String,
    platform: String,
    generation: u64,
    retry: Arc<Notify>,
) -> Connection {
    let task = tokio::spawn(run(
        queue, user_id, token, device, platform, generation, retry,
    ));
    Connection { task }
}

async fn run(
    queue: Updates,
    user_id: String,
    token: String,
    device: String,
    platform: String,
    generation: u64,
    retry: Arc<Notify>,
) {
    let mut delay = 1u64;
    loop {
        publish(
            &queue,
            json!({"@type":"updateConnection","state":"connecting","generation":generation}),
        );
        if let Ok(Ok((mut socket, _))) =
            tokio::time::timeout(Duration::from_secs(20), connect_async(WS_URL)).await
        {
            let auth = json!({"seq":uuid::Uuid::new_v4().simple().to_string(),"cmd":"login","data":{"userId":user_id,"token":token,"deviceId":device,"platform":platform}});
            if socket
                .send(Frame::Text(auth.to_string().into()))
                .await
                .is_ok()
            {
                let mut interval = tokio::time::interval_at(tokio::time::Instant::now() + Duration::from_millis(400), Duration::from_secs(25));
                let mut last = tokio::time::Instant::now();
                let mut online = false;
                loop {
                    tokio::select! {
                        _=interval.tick()=> {
                            if last.elapsed()>Duration::from_secs(70) {break;}
                            let frame=json!({"seq":uuid::Uuid::new_v4().simple().to_string(),"cmd":"heartbeat","data":{}});
                            if socket.send(Frame::Text(frame.to_string().into())).await.is_err() {break;}
                        }
                        message=socket.next()=> {
                            let command=match message {
                                Some(Ok(Frame::Binary(bytes)))=>WsWrapper::decode(bytes.as_ref()).ok().and_then(|w|w.info).map(|i|i.cmd),
                                Some(Ok(Frame::Text(text)))=> {
                                    if text.contains("数据不合法") {break;}
                                    serde_json::from_str::<Value>(&text).ok().and_then(|v|v["cmd"].as_str().map(str::to_owned))
                                }
                                Some(Ok(Frame::Ping(bytes)))=> {if socket.send(Frame::Pong(bytes)).await.is_err(){break;}continue;}
                                Some(Ok(Frame::Pong(_)))=>continue,
                                Some(Ok(Frame::Close(_)))|None|Some(Err(_))=>break,
                                _=>continue,
                            };
                            if let Some(cmd)=command {
                                last=tokio::time::Instant::now();
                                // 只有收到已登录账号可获得的确认／推送，才显示已连接。
                                if cmd == "bot_board_message" {
                                    publish(&queue, json!({"@type":"updateChatBoard","generation":generation}));
                                }
                                if matches!(cmd.as_str(),"login_ack"|"heartbeat_ack"|"push_message"|"invite_apply"|"edit_message"|"recall_message"|"file_send_message"|"bot_board_message") {
                                    if !online {online=true;delay=1;publish(&queue,json!({"@type":"updateConnection","state":"online","generation":generation}));}
                                    if cmd!="heartbeat_ack" && cmd!="login_ack" {publish(&queue,json!({"@type":"updateRefresh","generation":generation,"reason":cmd}));}
                                }
                            }
                        }
                    }
                }
            }
        }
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
        delay = (delay * 2).min(30);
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
}
