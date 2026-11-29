//! 附件校验、直传与消息协议转换。
use crate::{
    engine::{Engine, required},
    network::{CoreError, Result},
    protocol::MessageContent,
    uploads::upload,
};
use serde_json::Value;
use std::{io::Read, path::Path};

const MAX_BYTES: u64 = 40 * 1024 * 1024;

pub async fn prepare(engine: &Engine, args: &Value) -> Result<(i32, MessageContent)> {
    let kind = required(args, "mediaKind")?;
    let (code, grant) = match kind {
        "image" => (2, "v1/misc/qiniu-token"),
        "file" => (4, "v1/misc/qiniu-token2"),
        "video" => (10, "v1/misc/qiniu-token-video"),
        _ => return Err(CoreError::new("request", "不支持此附件类型")),
    };
    let path = required(args, "path")?;
    let (bytes, name) = read_local(path)?;
    let extension = Path::new(&name)
        .extension()
        .and_then(|v| v.to_str())
        .unwrap_or_default()
        .to_ascii_lowercase();
    let ext = match kind {
        "image" if bytes.starts_with(b"\xff\xd8\xff") => "jpg",
        "image" if bytes.starts_with(b"\x89PNG\r\n\x1a\n") => "png",
        "image" if bytes.starts_with(b"RIFF") && bytes.get(8..12) == Some(b"WEBP") => "webp",
        "image" => return Err(CoreError::new("request", "请选择 JPG、PNG 或 WebP 图片")),
        "video" if extension == "mp4" && bytes.get(4..8) == Some(b"ftyp") => "mp4",
        "video" => return Err(CoreError::new("request", "请选择 MP4 视频")),
        _ if !extension.is_empty()
            && extension.len() <= 10
            && extension.bytes().all(|v| v.is_ascii_alphanumeric()) =>
        {
            &extension
        }
        _ => "bin",
    };
    let file_size = bytes.len() as i64;
    let key = upload(&engine.net, &engine.token, grant, bytes, ext).await?;
    let mut content = MessageContent::default();
    match kind {
        "image" => content.image_url = key,
        "video" => content.video_url = key,
        _ => {
            content.file_url = key;
            content.file_name = name;
            content.file_size = file_size;
        }
    }
    Ok((code, content))
}

fn read_local(path: &str) -> Result<(Vec<u8>, String)> {
    let path = Path::new(path);
    let invalid = || CoreError::new("request", "无法读取所选文件");
    let name = path
        .file_name()
        .and_then(|v| v.to_str())
        .ok_or_else(invalid)?;
    if !path.metadata().is_ok_and(|meta| meta.is_file()) {
        return Err(invalid());
    }
    let mut bytes = Vec::new();
    std::fs::File::open(path)
        .map_err(|_| invalid())?
        .take(MAX_BYTES + 1)
        .read_to_end(&mut bytes)
        .map_err(|_| invalid())?;
    if bytes.len() as u64 > MAX_BYTES {
        return Err(CoreError::new("request", "附件不能超过 40 MB"));
    }
    if bytes.is_empty() {
        return Err(CoreError::new("request", "请选择非空文件"));
    }
    Ok((bytes, name.into()))
}
