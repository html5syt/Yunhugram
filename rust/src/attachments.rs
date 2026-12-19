//! 附件校验、直传与消息协议转换。
use crate::{
    engine::{Engine, required},
    network::{CoreError, Result},
    protocol::MessageContent,
    socket,
    uploads::upload_with_progress,
};
use serde_json::{Value, json};
use std::{io::Read, path::Path};

const MAX_BYTES: u64 = 40 * 1024 * 1024;

pub async fn prepare(engine: &Engine, args: &Value) -> Result<(i32, MessageContent)> {
    let kind = required(args, "mediaKind")?;
    let (code, grant) = match kind {
        "image" => (2, "v1/misc/qiniu-token"),
        "file" => (4, "v1/misc/qiniu-token2"),
        "video" => (10, "v1/misc/qiniu-token-video"),
        "audio" => (11, "v1/misc/qiniu-token-audio"),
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
        "audio" => detect_audio_ext(&bytes, &extension)
            .ok_or_else(|| CoreError::new("request", "无法识别这段语音"))?,
        _ if !extension.is_empty()
            && extension.len() <= 10
            && extension.bytes().all(|v| v.is_ascii_alphanumeric()) =>
        {
            &extension
        }
        _ => "bin",
    };
    let audio_time = if kind == "audio" {
        args["duration"]
            .as_i64()
            .filter(|s| (1..=3600).contains(s))
            .ok_or_else(|| CoreError::new("request", "语音时长无效"))? as i32
    } else {
        0
    };
    let file_size = bytes.len() as i64;
    let progress_cb: Option<Box<dyn FnMut(u64, u64) + Send>> = args["uploadId"]
        .as_str()
        .filter(|id| !id.is_empty())
        .map(|id| {
            let upload_id = id.to_owned();
            let updates = engine.updates.clone();
            let generation = engine.generation;
            let mut last_percent = u64::MAX;
            let mut last_sent = 0u64;
            Box::new(move |sent: u64, total: u64| {
                let percent = sent
                    .saturating_mul(100)
                    .checked_div(total)
                    .map_or(100, |v| v.min(100));
                if sent == 0
                    || sent >= total
                    || percent != last_percent
                    || sent.saturating_sub(last_sent) >= 64 * 1024
                {
                    last_percent = percent;
                    last_sent = sent;
                    socket::publish(
                        &updates,
                        json!({
                            "@type": "updateUploadProgress",
                            "generation": generation,
                            "uploadId": upload_id,
                            "sent": sent,
                            "total": total,
                        }),
                    );
                }
            }) as Box<dyn FnMut(u64, u64) + Send>
        });
    let key =
        upload_with_progress(&engine.net, &engine.token, grant, bytes, ext, progress_cb).await?;
    let mut content = MessageContent::default();
    match kind {
        "image" => content.image_url = key,
        "video" => {
            content.video_url = key;
            content.video_time = args["duration"]
                .as_i64()
                .and_then(|seconds| i32::try_from(seconds).ok())
                .unwrap_or_default()
                .max(0);
        }
        "audio" => {
            content.audio_url = key;
            content.audio_time = audio_time;
        }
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

fn detect_audio_ext<'a>(bytes: &[u8], extension: &'a str) -> Option<&'a str> {
    if bytes.get(4..8) == Some(b"ftyp") {
        return Some("m4a");
    }
    if bytes.starts_with(b"RIFF") && bytes.get(8..12) == Some(b"WAVE") {
        return Some("wav");
    }
    if bytes.starts_with(b"OggS") {
        return Some("ogg");
    }
    if bytes.starts_with(b"ID3")
        || (bytes.len() >= 2 && bytes[0] == 0xff && (bytes[1] & 0xe0) == 0xe0)
    {
        return Some(if extension == "aac" { "aac" } else { "mp3" });
    }
    match extension {
        "m4a" | "wav" | "mp3" | "ogg" | "aac" if !bytes.is_empty() => Some(extension),
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::detect_audio_ext;

    #[test]
    fn recognizes_common_recorded_audio_formats() {
        assert_eq!(
            detect_audio_ext(b"\x00\x00\x00\x18ftypM4A ", "m4a"),
            Some("m4a")
        );
        assert_eq!(
            detect_audio_ext(b"RIFF\x24\x00\x00\x00WAVEfmt ", "wav"),
            Some("wav")
        );
        assert_eq!(detect_audio_ext(b"OggS\x00\x02", "ogg"), Some("ogg"));
        assert_eq!(detect_audio_ext(b"ID3\x04\x00", "mp3"), Some("mp3"));
        assert_eq!(detect_audio_ext(b"nope", "txt"), None);
    }
}
