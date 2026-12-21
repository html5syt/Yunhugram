//! 附件上传凭证只在核心中使用；上传地址由存储服务按存储区返回。
use crate::network::{CoreError, Network, Result};
use base64::{Engine as _, engine::general_purpose::URL_SAFE};
use reqwest::{Method, Url};
use serde_json::{Value, json};
use std::{io::Read, path::Path};

const MAX_PHOTO_BYTES: u64 = 10 * 1024 * 1024;

pub async fn upload_photo(net: &Network, token: &str, path: &str) -> Result<String> {
    let (photo, ext) = read_photo(path)?;
    let key = upload(net, token, "v1/misc/qiniu-token", photo, ext).await?;
    let distribution = net
        .json_with_method(
            "v1/misc/configure-distribution",
            token,
            Method::GET,
            json!({}),
        )
        .await?;
    let mut image = distribution["imageUrl"]
        .as_str()
        .and_then(|url| Url::parse(url).ok())
        .filter(|url| {
            url.scheme() == "https"
                && url.host_str().is_some()
                && url.username().is_empty()
                && url.password().is_none()
        })
        .ok_or_else(unavailable)?;
    image
        .path_segments_mut()
        .map_err(|_| unavailable())?
        .pop_if_empty()
        .extend(key.split('/'));
    Ok(image.to_string())
}

pub async fn upload(
    net: &Network,
    token: &str,
    grant_path: &str,
    bytes: Vec<u8>,
    ext: &str,
) -> Result<String> {
    upload_with_progress(net, token, grant_path, bytes, ext, None).await
}

pub async fn upload_with_progress(
    net: &Network,
    token: &str,
    grant_path: &str,
    bytes: Vec<u8>,
    ext: &str,
    on_progress: Option<Box<dyn FnMut(u64, u64) + Send>>,
) -> Result<String> {
    let config = net
        .json_with_method(grant_path, token, Method::GET, Value::Null)
        .await?;
    let grant = config["token"].as_str().ok_or_else(unavailable)?;
    let (access, scope) = upload_scope(grant).ok_or_else(unavailable)?;
    let region: Value = reqwest::Client::new()
        .get("https://api.qiniu.com/v4/query")
        .timeout(std::time::Duration::from_secs(15))
        .query(&[
            ("ak", access),
            ("bucket", scope.split(':').next().unwrap_or_default()),
        ])
        .send()
        .await
        .map_err(|_| unavailable())?
        .error_for_status()
        .map_err(|_| unavailable())?
        .json()
        .await
        .map_err(|_| unavailable())?;
    let url = region["hosts"][0]["up"]["domains"]
        .as_array()
        .into_iter()
        .flatten()
        .filter_map(Value::as_str)
        .filter_map(|host| Url::parse(&format!("https://{host}")).ok())
        .find(|url| {
            url.host_str()
                .is_some_and(|host| host.ends_with(".qiniup.com") || host.ends_with(".qbox.me"))
                && url.username().is_empty()
                && url.password().is_none()
                && url.path() == "/"
        })
        .ok_or_else(unavailable)?;
    let key = scope.split_once(':').map_or_else(
        || format!("{}.{}", uuid::Uuid::new_v4().simple(), ext),
        |(_, key)| key.to_owned(),
    );
    let boundary = uuid::Uuid::new_v4().simple();
    let head = format!(
        "--{boundary}\r\nContent-Disposition: form-data; name=\"token\"\r\n\r\n{grant}\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"key\"\r\n\r\n{key}\r\n--{boundary}\r\nContent-Disposition: form-data; name=\"file\"; filename=\"attachment.{ext}\"\r\nContent-Type: application/octet-stream\r\n\r\n"
    );
    let tail = format!("\r\n--{boundary}--\r\n");
    let mut body = Vec::with_capacity(head.len() + bytes.len() + tail.len());
    body.extend(head.as_bytes());
    body.extend(bytes);
    body.extend(tail.as_bytes());
    let uploaded = net
        .upload_form_with_progress(
            url,
            format!("multipart/form-data; boundary={boundary}"),
            body,
            on_progress,
        )
        .await?;
    Ok(uploaded["key"]
        .as_str()
        .filter(|key| !key.is_empty())
        .unwrap_or(&key)
        .to_owned())
}

fn unavailable() -> CoreError {
    CoreError::new("upload", "暂时无法上传，请稍后重试")
}

fn upload_scope(grant: &str) -> Option<(&str, String)> {
    let mut parts = grant.splitn(3, ':');
    let access = parts.next()?;
    parts.next()?;
    let encoded = parts.next()?;
    let bytes = URL_SAFE
        .decode(encoded)
        .or_else(|_| base64::engine::general_purpose::URL_SAFE_NO_PAD.decode(encoded))
        .ok()?;
    let policy: Value = serde_json::from_slice(&bytes).ok()?;
    Some((access, policy["scope"].as_str()?.to_owned()))
}

fn read_photo(path: &str) -> Result<(Vec<u8>, &'static str)> {
    let unreadable = || CoreError::new("photo", "无法读取这张照片");
    let mut bytes = Vec::new();
    std::fs::File::open(Path::new(path))
        .map_err(|_| unreadable())?
        .take(MAX_PHOTO_BYTES + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| unreadable())?;
    if bytes.len() as u64 > MAX_PHOTO_BYTES {
        return Err(CoreError::new("photo", "照片不能超过 10 MB"));
    }
    let ext = if bytes.starts_with(&[0xff, 0xd8, 0xff]) {
        "jpg"
    } else if bytes.starts_with(b"\x89PNG\r\n\x1a\n") {
        "png"
    } else if bytes.starts_with(b"RIFF") && bytes.get(8..12) == Some(b"WEBP") {
        "webp"
    } else if bytes.starts_with(b"GIF87a") || bytes.starts_with(b"GIF89a") {
        "gif"
    } else {
        return Err(CoreError::new("photo", "请选择 JPG、PNG、WebP 或 GIF 图片"));
    };
    Ok((bytes, ext))
}

pub async fn upload_sticker_image(net: &Network, token: &str, path: &str) -> Result<String> {
    let (bytes, ext) = read_photo(path)?;
    match upload(
        net,
        token,
        "v1/misc/qiniu-token-sticker",
        bytes.clone(),
        ext,
    )
    .await
    {
        Ok(key) => Ok(key),
        Err(_) => upload(net, token, "v1/misc/qiniu-token", bytes, ext).await,
    }
}
