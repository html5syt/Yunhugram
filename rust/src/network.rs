//! HTTP 与服务端错误处理；不记录密码或登录凭据。
use crate::protocol::{Status, StatusResponse};
use prost::Message;
use reqwest::{Client, Method};
use serde_json::{Value, json};
use std::time::Duration;

pub const API_URL: &str = "https://chat-go.jwzhd.com/";
pub const WS_URL: &str = "wss://chat-ws-go.jwzhd.com/ws";

#[derive(Debug)]
pub struct CoreError {
    pub kind: &'static str,
    pub message: String,
}
impl CoreError {
    pub fn new(kind: &'static str, message: impl Into<String>) -> Self {
        Self {
            kind,
            message: message.into(),
        }
    }
    pub fn value(&self) -> Value {
        json!({"kind":self.kind,"message":self.message})
    }
}
pub type Result<T> = std::result::Result<T, CoreError>;

/// 成功状态必须由服务端返回，缺少状态不被视为成功。
pub fn check_status(status: Option<&Status>) -> Result<()> {
    let Some(s) = status else {
        return Err(CoreError::new("protocol", "服务器响应缺少状态"));
    };
    if s.code == 1 {
        Ok(())
    } else {
        Err(CoreError::new(
            if s.code as i64 == -101 {
                "sessionExpired"
            } else {
                "api"
            },
            &s.msg,
        ))
    }
}

pub struct Network {
    client: Client,
}
impl Network {
    pub fn new() -> Result<Self> {
        let client = Client::builder()
            .timeout(Duration::from_secs(25))
            .user_agent("Yunhugram/0.1.0")
            .build()
            .map_err(|_| CoreError::new("network", "无法准备安全连接"))?;
        Ok(Self { client })
    }
    async fn bytes(
        &self,
        path: &str,
        token: &str,
        method: Method,
        body: Vec<u8>,
        content: &str,
    ) -> Result<Vec<u8>> {
        let mut request = self
            .client
            .request(method, format!("{API_URL}{path}"))
            .header("Content-Type", content);
        if !token.is_empty() {
            request = request.header("token", token);
        }
        let response = request
            .body(body)
            .send()
            .await
            .map_err(|_| CoreError::new("network", "连接失败，请检查网络后重试"))?;
        if !response.status().is_success() {
            return Err(CoreError::new(
                "network",
                format!("服务器返回 {}，请稍后重试", response.status().as_u16()),
            ));
        }
        response
            .bytes()
            .await
            .map(|b| b.to_vec())
            .map_err(|_| CoreError::new("network", "响应读取失败，请重试"))
    }
    /// 使用核心 HTTP 客户端下载远端字节（自动复用系统代理、TLS 与云湖图床 Referer，用于录制头像缓存等）。
    pub async fn download_bytes(&self, url: &str) -> Result<Vec<u8>> {
        let trimmed = url.trim();
        let target = if trimmed.starts_with("http://") || trimmed.starts_with("https://") {
            trimmed.to_owned()
        } else {
            format!(
                "https://chat-img.jwznb.com/{}",
                trimmed.trim_start_matches('/')
            )
        };
        let mut req = self
            .client
            .get(&target)
            .header("User-Agent", "Mozilla/5.0 Yunhugram");
        if target.contains("jwznb.com") || target.contains("jwzhd.com") {
            req = req.header("Referer", "http://myapp.jwznb.com");
        }
        let resp = req
            .send()
            .await
            .map_err(|e| CoreError::new("network", format!("下载资源失败：{e}")))?;
        if !resp.status().is_success() {
            return Err(CoreError::new(
                "network",
                format!("下载资源失败：HTTP {}", resp.status().as_u16()),
            ));
        }
        let bytes = resp
            .bytes()
            .await
            .map_err(|e| CoreError::new("network", format!("读取资源内容失败：{e}")))?;
        Ok(bytes.to_vec())
    }

    pub async fn json(&self, path: &str, token: &str, body: Value) -> Result<Value> {
        self.json_with_method(path, token, Method::POST, body).await
    }
    pub async fn json_with_method(
        &self,
        path: &str,
        token: &str,
        method: Method,
        body: Value,
    ) -> Result<Value> {
        let body = if method == Method::GET && body.is_null() {
            Vec::new()
        } else {
            body.to_string().into_bytes()
        };
        let bytes = self
            .bytes(path, token, method, body, "application/json")
            .await?;
        let value: Value = serde_json::from_slice(&bytes)
            .map_err(|_| CoreError::new("protocol", "服务器没有返回有效数据"))?;
        check_json(&value)?;
        Ok(value.get("data").cloned().unwrap_or_else(|| json!({})))
    }
    /// 群昵称接口的旧版响应以固定消息确认成功，不带状态码。
    pub async fn set_group_nickname(&self, token: &str, body: Value) -> Result<()> {
        let bytes = self
            .bytes(
                "v1/group/edit-my-group-nickname",
                token,
                Method::POST,
                body.to_string().into_bytes(),
                "application/json",
            )
            .await?;
        let value: Value = serde_json::from_slice(&bytes)
            .map_err(|_| CoreError::new("protocol", "服务器没有返回有效数据"))?;
        if value.get("code").is_none() && value["msg"] == "success" {
            return Ok(());
        }
        check_json(&value)
    }

    /// 上传附件时不携带云湖登录凭据，不把存储服务的响应原文交给界面。
    #[allow(dead_code)]
    pub async fn upload_form(
        &self,
        url: reqwest::Url,
        content_type: String,
        body: Vec<u8>,
    ) -> Result<Value> {
        self.upload_form_with_progress(url, content_type, body, None)
            .await
    }

    /// 按 32 KB 分块流式上传表单并在发送每块时上报已发字节数，供界面绘制圆形上传进度环。
    pub async fn upload_form_with_progress(
        &self,
        url: reqwest::Url,
        content_type: String,
        body: Vec<u8>,
        mut on_progress: Option<Box<dyn FnMut(u64, u64) + Send>>,
    ) -> Result<Value> {
        let failed = || CoreError::new("upload", "上传失败，请稍后重试");
        let total = body.len() as u64;
        if let Some(cb) = on_progress.as_mut() {
            cb(0, total);
        }
        let client = Client::builder()
            .timeout(Duration::from_secs(120))
            .redirect(reqwest::redirect::Policy::none())
            .build()
            .map_err(|_| failed())?;
        let request = client
            .post(url)
            .header("Content-Type", content_type)
            .header("Content-Length", total.to_string());
        let response = if let Some(cb) = on_progress {
            const CHUNK: usize = 32 * 1024;
            let stream = futures_util::stream::unfold(
                (body, 0usize, cb),
                move |(buf, offset, mut cb)| async move {
                    if offset >= buf.len() {
                        return None;
                    }
                    let end = (offset + CHUNK).min(buf.len());
                    let slice = buf[offset..end].to_vec();
                    cb(end as u64, total);
                    Some((
                        std::result::Result::<Vec<u8>, std::io::Error>::Ok(slice),
                        (buf, end, cb),
                    ))
                },
            );
            request
                .body(reqwest::Body::wrap_stream(stream))
                .send()
                .await
                .map_err(|_| failed())?
        } else {
            request.body(body).send().await.map_err(|_| failed())?
        };
        response
            .error_for_status()
            .map_err(|_| failed())?
            .json()
            .await
            .map_err(|_| failed())
    }
    pub async fn protobuf<T: Message + Default>(
        &self,
        path: &str,
        token: &str,
        method: Method,
        body: Vec<u8>,
    ) -> Result<T> {
        let bytes = self
            .bytes(path, token, method, body, "application/x-protobuf")
            .await?;
        // 未登录等错误有时以 JSON 返回，即使此接口正常使用 Protobuf。
        if let Ok(value) = serde_json::from_slice::<Value>(&bytes) {
            check_json(&value)?;
            return Err(CoreError::new("protocol", "服务器返回了不同的数据格式"));
        }
        let status = StatusResponse::decode(bytes.as_slice())
            .map_err(|_| CoreError::new("protocol", "无法读取服务器状态"))?;
        check_status(status.status.as_ref())?;
        T::decode(bytes.as_slice()).map_err(|_| CoreError::new("protocol", "服务器数据格式不匹配"))
    }
}
fn check_json(value: &Value) -> Result<()> {
    match value["code"].as_i64() {
        Some(1) => Ok(()),
        code => Err(CoreError::new(
            if code == Some(-101) {
                "sessionExpired"
            } else {
                "api"
            },
            value["msg"].as_str().unwrap_or("服务器没有返回状态说明"),
        )),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn no_status_is_never_success() {
        assert!(check_status(None).is_err());
    }
    #[test]
    fn session_expiry_is_distinct_from_network_failure() {
        assert_eq!(
            check_json(&json!({"code":-101,"msg":"未登录"}))
                .unwrap_err()
                .kind,
            "sessionExpired"
        );
    }
}
