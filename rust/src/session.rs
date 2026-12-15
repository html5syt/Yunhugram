//! 登录状态创建与当前账号资料读取。
use crate::{
    cache::Cache,
    engine::Engine,
    network::{CoreError, Result},
    protocol::UserResponse,
    socket,
};
use reqwest::Method;
use serde_json::{Value, json};

impl Engine {
    pub async fn open_session(&mut self, token: String, account_id: Option<&str>) -> Result<Value> {
        let response: UserResponse = self
            .net
            .protobuf("v1/user/info", &token, Method::GET, vec![])
            .await?;
        let user = response
            .data
            .filter(|u| !u.id.is_empty())
            .ok_or_else(|| CoreError::new("protocol", "账号资料响应不完整"))?;
        if account_id.is_some_and(|expected| expected != user.id) {
            return Err(CoreError::new(
                "sessionExpired",
                "登录信息与账号不匹配，请重新登录",
            ));
        }
        self.retry.clear();
        self.socket = None;
        self.generation += 1;
        self.token = token;
        self.user = Some(user.clone());
        self.cache = Cache::open_account(&self.config.cache_dir, &user.id);
        self.socket = Some(socket::start(
            self.updates.clone(),
            user.id.clone(),
            self.token.clone(),
            self.config.device_id.clone(),
            self.config.platform.clone(),
            self.generation,
            self.retry.register(self.generation),
            self.timeouts.clone(),
        ));
        Ok(json!({"user":user,"token":self.token,"generation":self.generation}))
    }
}
