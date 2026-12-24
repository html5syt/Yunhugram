//! 核心状态和命令调度；同一客户端的业务命令依次执行。
use crate::{
    auth, backup,
    cache::Cache,
    call_recording::CallRecordingManager,
    network::{CoreError, Network, Result},
    protocol::User,
    rtmp_server::RtmpServerManager,
    socket::{self, RetryControl, SocketSender, Updates},
};
use serde::Deserialize;
use serde_json::{Value, json};
use std::sync::{
    Arc,
    atomic::{AtomicBool, Ordering},
};

#[derive(Deserialize)]
pub struct Configuration {
    pub device_id: String,
    pub platform: String,
    pub cache_dir: String,
}
pub struct Engine {
    pub net: Network,
    pub config: Configuration,
    pub token: String,
    pub user: Option<User>,
    pub cache: Cache,
    pub updates: Updates,
    pub socket: Option<socket::Connection>,
    pub socket_sender: SocketSender,
    pub retry: RetryControl,
    pub timeouts: socket::Timeouts,
    pub rtmp: RtmpServerManager,
    pub recorder: CallRecordingManager,
    pub anti_recall: Arc<AtomicBool>,
    pub generation: u64,
}
impl Engine {
    pub fn new(
        config: Configuration,
        updates: Updates,
        retry: RetryControl,
        socket_sender: SocketSender,
    ) -> Result<Self> {
        if config.device_id.is_empty() || config.cache_dir.is_empty() {
            return Err(CoreError::new("configuration", "缺少设备或保存目录设置"));
        }
        let cache = Cache::default();
        let rtmp = RtmpServerManager::with_storage(
            updates.clone(),
            std::path::PathBuf::from(&config.cache_dir).join("rtmp_config.json"),
        );
        Ok(Self {
            net: Network::new()?,
            config,
            token: String::new(),
            user: None,
            cache,
            updates: updates.clone(),
            socket: None,
            socket_sender,
            retry,
            timeouts: socket::Timeouts::default(),
            rtmp,
            recorder: CallRecordingManager::with_updates(updates),
            anti_recall: Arc::new(AtomicBool::new(false)),
            generation: 0,
        })
    }
    pub async fn execute(&mut self, args: &Value) -> Result<Value> {
        ensure_generation(self.generation, args)?;
        let kind = args["@type"].as_str().unwrap_or_default();
        let auth_request = auth::request(kind, args, &self.config.device_id, &self.config.platform);
        if let Some((path, body)) = auth_request {
            let data = self.net.json(path, "", body).await?;
            if kind == "sendCode" {
                return Ok(data);
            }
            if let Some(token) = data["token"].as_str() {
                return self.open_session(token.to_owned(), None).await;
            }
            if kind == "registerPhone" {
                return Ok(json!({"registered":true}));
            }
            return Err(CoreError::new("protocol", "登录响应缺少账号凭据"));
        }
        match kind {
            "restoreSession" => {
                let token = required(args, "token")?.to_owned();
                if args["fast"] == true
                    && let Some(id) = args["cachedUser"]["id"].as_str().filter(|s| !s.is_empty())
                {
                    let user = User {
                        id: id.to_owned(),
                        name: args["cachedUser"]["name"]
                            .as_str()
                            .unwrap_or_default()
                            .to_owned(),
                        avatar_url: args["cachedUser"]["avatarUrl"]
                            .as_str()
                            .unwrap_or_default()
                            .to_owned(),
                        ..Default::default()
                    };
                    return Ok(self.open_fast_session(token, user));
                }
                self.open_session(token, args["accountId"].as_str()).await
            }
            "sealBackup" | "openBackup" => {
                self.require_session()?;
                let password = required(args, "password")?.to_owned();
                let data = required(args, "data")?.to_owned();
                let seal = kind == "sealBackup";
                let result = tokio::task::spawn_blocking(move || {
                    if seal {
                        backup::seal(&password, data.as_bytes())
                    } else {
                        backup::open(&password, &data)
                    }
                })
                .await
                .map_err(|_| CoreError::new("backupEncryption", "无法处理备份，请重试"))??;
                Ok(json!({"data": result}))
            }
            "setNetworkTimeouts" => {
                let connect = args["connectTimeoutSec"].as_u64().unwrap_or(20);
                let keepalive = args["keepaliveTimeoutSec"].as_u64().unwrap_or(45);
                self.timeouts.update(connect, keepalive);
                Ok(json!({
                    "connectTimeoutSec": self.timeouts.connect().as_secs(),
                    "keepaliveTimeoutSec": self.timeouts.keepalive().as_secs(),
                }))
            }
            "setAntiRecall" => {
                let enabled = args["enabled"] == true;
                self.anti_recall.store(enabled, Ordering::Relaxed);
                Ok(json!({"enabled": enabled}))
            }
            "forgetSession" => Ok(json!({"generation": self.clear_session()})),
            _ => {
                let result = self.dispatch(kind, args).await;
                if self.user.is_some()
                    && kind != "getCaptcha"
                    && result.as_ref().is_err_and(|e| e.kind == "sessionExpired")
                {
                    let previous = self.generation;
                    self.clear_session();
                    socket::publish(
                        &self.updates,
                        json!({"@type":"updateAuthorization","state":"loginRequired","generation":self.generation,"previousGeneration":previous}),
                    );
                }
                result
            }
        }
    }
    async fn dispatch(&mut self, kind: &str, args: &Value) -> Result<Value> {
        if kind == "getCaptcha" {
            return self
                .net
                .json(
                    if args["mode"] == "image" {
                        "v1/user/captcha"
                    } else {
                        "v1/captcha/get"
                    },
                    "",
                    json!({}),
                )
                .await;
        }
        match kind {
            "logout" => {
                self.require_session()?;
                let result = self
                    .net
                    .json(
                        "v1/user/logout",
                        &self.token,
                        json!({"device-id":self.config.device_id}),
                    )
                    .await;
                if let Err(error) = result
                    && error.kind != "sessionExpired"
                {
                    return Err(error);
                }
                Ok(json!({"generation": self.clear_session()}))
            }
            "getProfile" | "saveProfile" | "setProfilePhoto" | "setProfilePhone"
            | "getOwnedBots" | "editOwnedBot" => {
                self.require_session()?;
                self.profile_command(kind, args).await
            }
            "getMembership" | "getCoinStore" | "getCoinTasks" => {
                self.require_session()?;
                self.profile_activity(kind).await
            }
            k if Self::is_live_command(k) => {
                self.require_session()?;
                self.live_command(k, args).await
            }
            _ => {
                self.require_session()?;
                self.home_command(kind, args).await
            }
        }
    }
    pub fn require_session(&self) -> Result<()> {
        if self.user.is_none() {
            Err(CoreError::new("sessionExpired", "请重新登录"))
        } else {
            Ok(())
        }
    }
    fn clear_session(&mut self) -> u64 {
        self.rtmp.clear_all();
        self.retry.clear();
        self.socket_sender.clear();
        self.socket = None;
        self.token.clear();
        self.user = None;
        self.generation += 1;
        self.cache = Cache::default();
        self.generation
    }
    pub fn save_cache(&self) {
        if self.cache.save().is_err() {
            socket::publish(
                &self.updates,
                json!({"@type":"updateWarning","kind":"storage","generation":self.generation,"message":"无法保存到本地，请检查可用空间和目录权限"}),
            );
        }
    }
}

// 在出队时判断，避免账号切换之前排队的命令使用新账号的凭据。
fn ensure_generation(current: u64, args: &Value) -> Result<()> {
    if args["@generation"].as_u64() == Some(current) {
        Ok(())
    } else {
        Err(CoreError::new("accountChanged", "账号已切换，请重试"))
    }
}

pub fn required<'a>(args: &'a Value, key: &str) -> Result<&'a str> {
    args[key]
        .as_str()
        .filter(|s| !s.is_empty())
        .ok_or_else(|| CoreError::new("request", "操作参数不完整，请重试"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn queued_command_cannot_run_under_another_account() {
        assert!(ensure_generation(2, &json!({"@generation": 2})).is_ok());
        assert_eq!(
            ensure_generation(2, &json!({"@generation": 1}))
                .unwrap_err()
                .kind,
            "accountChanged"
        );
        assert!(ensure_generation(2, &json!({})).is_err());
    }
}
