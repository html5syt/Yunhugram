//! 已下载的消息按账号和会话保存，导入不会向服务端写入消息。
use crate::{
    engine::Engine,
    network::{CoreError, Result},
    protocol::MessageData,
};
use ring::digest::{SHA256, digest};
use serde::{Deserialize, Serialize};
use serde_json::{Value, json};
use std::{
    collections::{HashMap, HashSet},
    fs, io,
    path::{Path, PathBuf},
    sync::atomic::{AtomicU64, Ordering},
};

static TEMP_SEQ: AtomicU64 = AtomicU64::new(0);

const CHAT_BYTES: u64 = 2 * 1024 * 1024;
const ARCHIVE_BYTES: u64 = 14 * 1024 * 1024;
const CHAT_MESSAGES: usize = 1000;

#[derive(Deserialize, Serialize)]
#[serde(rename_all = "camelCase")]
struct ChatHistory {
    kind: i32,
    id: String,
    messages: Vec<MessageData>,
}

#[derive(Deserialize, Serialize)]
struct Snapshot {
    version: u8,
    owner: String,
    chats: Vec<ChatHistory>,
}

struct History {
    root: PathBuf,
    owner: String,
}

impl History {
    fn path(&self, kind: i32, id: &str) -> PathBuf {
        self.root.join(format!("{kind}-{}.json", hash(id)))
    }

    fn read(&self, kind: i32, id: &str) -> Result<Option<ChatHistory>> {
        let path = self.path(kind, id);
        match fs::metadata(&path) {
            Err(e) if e.kind() == io::ErrorKind::NotFound => Ok(None),
            Ok(meta) if meta.len() <= CHAT_BYTES => {
                let chat: ChatHistory =
                    serde_json::from_slice(&fs::read(path).map_err(storage)?).map_err(storage)?;
                if chat.kind != kind || chat.id != id {
                    return Err(storage("peer"));
                }
                Ok(Some(chat))
            }
            _ => Err(storage("file")),
        }
    }

    fn merge(&self, mut incoming: ChatHistory, from_server: bool, anti_recall: bool) -> Result<()> {
        if incoming.messages.is_empty() {
            return Ok(());
        }
        let existing = self.read(incoming.kind, &incoming.id)?;
        if let Some(existing) = existing {
            let mut by_id: HashMap<String, MessageData> =
                HashMap::with_capacity(existing.messages.len() + incoming.messages.len());
            if from_server {
                for message in existing.messages {
                    if anti_recall || message.recall_timestamp == 0 {
                        by_id.insert(message.msg_id.clone(), message);
                    }
                }
                for mut message in incoming.messages {
                    if message.recall_timestamp > 0 {
                        if !anti_recall {
                            by_id.remove(&message.msg_id);
                            continue;
                        }
                        if let Some(prev) = by_id.get(&message.msg_id) {
                            preserve_recalled_content(&mut message, prev);
                        }
                    }
                    by_id.insert(message.msg_id.clone(), message);
                }
            } else {
                for message in incoming.messages {
                    if anti_recall || message.recall_timestamp == 0 {
                        by_id.insert(message.msg_id.clone(), message);
                    }
                }
                for message in existing.messages {
                    if anti_recall || message.recall_timestamp == 0 {
                        by_id.insert(message.msg_id.clone(), message);
                    }
                }
            }
            incoming.messages = by_id.into_values().collect();
        } else if !anti_recall {
            incoming.messages.retain(|m| m.recall_timestamp == 0);
        }
        sort_messages(&mut incoming.messages);
        incoming.messages.truncate(CHAT_MESSAGES);
        let bytes = loop {
            let bytes = serde_json::to_vec(&incoming).map_err(storage)?;
            if bytes.len() as u64 <= CHAT_BYTES {
                break bytes;
            }
            incoming.messages.truncate(incoming.messages.len() / 2);
        };
        fs::create_dir_all(&self.root).map_err(storage)?;
        let path = self.path(incoming.kind, &incoming.id);
        let seq = TEMP_SEQ.fetch_add(1, Ordering::Relaxed);
        let temp = path.with_extension(format!("{}.{}.tmp", std::process::id(), seq));
        fs::write(&temp, bytes).map_err(storage)?;
        fs::rename(temp, path).map_err(storage)
    }


    fn enrich_recalled(&self, kind: i32, id: &str, messages: &mut [MessageData]) -> Result<()> {
        let Some(existing) = self.read(kind, id)? else {
            return Ok(());
        };
        let known: HashMap<&str, &MessageData> = existing
            .messages
            .iter()
            .map(|m| (m.msg_id.as_str(), m))
            .collect();
        for message in messages.iter_mut() {
            if message.recall_timestamp > 0 {
                if let Some(prev) = known.get(message.msg_id.as_str()) {
                    preserve_recalled_content(message, prev);
                }
            }
        }
        Ok(())
    }

    fn purge_recalled(&self) -> Result<u64> {
        let entries = match fs::read_dir(&self.root) {
            Ok(entries) => entries,
            Err(e) if e.kind() == io::ErrorKind::NotFound => return Ok(0),
            Err(e) => return Err(storage(e)),
        };
        let mut removed = 0u64;
        for entry in entries {
            let entry = entry.map_err(storage)?;
            let path = entry.path();
            if !is_archive(&path) {
                continue;
            }
            let Ok(bytes) = fs::read(&path) else {
                continue;
            };
            let Ok(mut chat) = serde_json::from_slice::<ChatHistory>(&bytes) else {
                continue;
            };
            let before = chat.messages.len();
            chat.messages.retain(|m| m.recall_timestamp == 0);
            let diff = before.saturating_sub(chat.messages.len());
            if diff > 0 {
                removed += diff as u64;
                let out = serde_json::to_vec(&chat).map_err(storage)?;
                let temp = path.with_extension("tmp");
                fs::write(&temp, out).map_err(storage)?;
                fs::rename(temp, &path).map_err(storage)?;
            }
        }
        Ok(removed)
    }

    fn export(&self) -> Result<Value> {
        let mut chats = Vec::new();
        let mut size = 0;
        let entries = match fs::read_dir(&self.root) {
            Ok(entries) => Some(entries),
            Err(e) if e.kind() == io::ErrorKind::NotFound => None,
            Err(e) => return Err(storage(e)),
        };
        for entry in entries.into_iter().flatten() {
            let entry = entry.map_err(storage)?;
            let path = entry.path();
            if !is_archive(&path) {
                continue;
            }
            size += entry.metadata().map_err(storage)?.len();
            if size > ARCHIVE_BYTES {
                return Err(CoreError::new(
                    "backupSize",
                    "本机聊天记录过多，无法导出到单个备份",
                ));
            }
            chats.push(serde_json::from_slice(&fs::read(path).map_err(storage)?).map_err(storage)?);
        }
        Ok(json!({"history": Snapshot { version: 1, owner: self.owner.clone(), chats }}))
    }

    fn validate(&self, value: Value) -> Result<Snapshot> {
        let invalid = || CoreError::new("backupInvalid", "备份中的聊天记录格式不受支持");
        let snapshot: Snapshot = serde_json::from_value(value).map_err(|_| invalid())?;
        if snapshot.owner != self.owner {
            return Err(CoreError::new(
                "backupOwner",
                "请切换到备份中的聊天账号后再导入",
            ));
        }
        let mut chats = HashSet::new();
        if snapshot.version != 1
            || snapshot.chats.iter().any(|chat| {
                !(1..=3).contains(&chat.kind)
                    || chat.id.is_empty()
                    || chat.id.len() > 256
                    || !chats.insert((chat.kind, &chat.id))
                    || chat.messages.len() > CHAT_MESSAGES
                    || chat
                        .messages
                        .iter()
                        .any(|m| m.msg_id.is_empty() || m.send_timestamp_ms > 8_640_000_000_000_000)
            })
        {
            return Err(invalid());
        }
        Ok(snapshot)
    }
}

fn sort_messages(messages: &mut [MessageData]) {
    messages.sort_unstable_by(|a, b| {
        (b.msg_seq, b.send_timestamp_ms, &b.msg_id).cmp(&(
            a.msg_seq,
            a.send_timestamp_ms,
            &a.msg_id,
        ))
    });
}

fn hash(id: &str) -> String {
    digest(&SHA256, id.as_bytes())
        .as_ref()
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect()
}


fn has_visible_content(content: &crate::protocol::MessageContent) -> bool {
    !content.text.is_empty()
        || !content.image_url.is_empty()
        || !content.image.is_empty()
        || !content.file_url.is_empty()
        || !content.video_url.is_empty()
        || !content.audio_url.is_empty()
        || !content.form.is_empty()
        || !content.post_content.is_empty()
        || !content.post_title.is_empty()
}

fn preserve_recalled_content(incoming: &mut MessageData, previous: &MessageData) {
    let incoming_empty = incoming
        .content
        .as_ref()
        .is_none_or(|c| !has_visible_content(c));
    let previous_has = previous.content.as_ref().is_some_and(has_visible_content);
    if incoming_empty && previous_has {
        incoming.content = previous.content.clone();
        if previous.content_type != 0 {
            incoming.content_type = previous.content_type;
        }
    }
    if incoming.sender.is_none() && previous.sender.is_some() {
        incoming.sender = previous.sender.clone();
    }
}

fn is_archive(path: &Path) -> bool {
    path.extension().is_some_and(|ext| ext == "json")
}

fn storage(_: impl std::fmt::Debug) -> CoreError {
    CoreError::new(
        "storage",
        "无法读取或保存本机聊天记录，请检查磁盘空间和目录权限",
    )
}

impl Engine {
    fn history(&self) -> History {
        let owner = self.cache.owner.clone();
        let root = PathBuf::from(&self.config.cache_dir)
            .join("message-history")
            .join(hash(&owner));
        History { root, owner }
    }

    pub async fn remember_messages(
        &self,
        kind: i32,
        id: String,
        messages: Vec<MessageData>,
        anti_recall: bool,
    ) {
        let history = self.history();
        if spawn(move || history.merge(ChatHistory { kind, id, messages }, true, anti_recall))
            .await
            .is_err()
        {
            crate::socket::publish(
                &self.updates,
                json!({
                    "@type":"updateWarning", "kind":"storage", "generation":self.generation,
                    "message":"无法保存本机聊天记录，请检查磁盘空间和目录权限",
                }),
            );
        }
    }

    pub async fn local_messages(&self, kind: i32, id: String) -> Result<Vec<MessageData>> {
        let history = self.history();
        spawn(move || {
            Ok(history
                .read(kind, &id)?
                .map(|chat| chat.messages)
                .unwrap_or_default())
        })
        .await
    }


    pub async fn enrich_recalled_messages(
        &self,
        kind: i32,
        id: String,
        mut messages: Vec<MessageData>,
    ) -> Vec<MessageData> {
        let history = self.history();
        spawn(move || {
            let _ = history.enrich_recalled(kind, &id, &mut messages);
            Ok(messages)
        })
        .await
        .unwrap_or_default()
    }

    pub async fn purge_recalled_messages(&self) -> Result<Value> {
        let history = self.history();
        let removed = spawn(move || history.purge_recalled()).await?;
        Ok(json!({"removed": removed}))
    }

    pub async fn history_backup(&self, kind: &str, args: &Value) -> Result<Value> {
        let history = self.history();
        if kind == "exportMessageHistory" {
            return spawn(move || history.export()).await;
        }
        let value = args["history"].clone();
        let apply = kind == "importMessageHistory";
        spawn(move || {
            let snapshot = history.validate(value)?;
            if apply {
                for chat in snapshot.chats {
                    history.merge(chat, false, true)?;
                }
            }
            Ok(json!({}))
        })
        .await
    }
}

async fn spawn<T: Send + 'static>(
    operation: impl FnOnce() -> Result<T> + Send + 'static,
) -> Result<T> {
    tokio::task::spawn_blocking(operation)
        .await
        .map_err(storage)?
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn backup_history_checks_owner_and_preserves_existing_server_records() {
        let root = std::env::temp_dir().join(format!("yunhugram-test-{}", uuid::Uuid::new_v4()));
        let history = History {
            root: root.clone(),
            owner: "account-a".into(),
        };
        let chat = |recall_timestamp, additional: bool| ChatHistory {
            kind: 2,
            id: "../same-id".into(),
            messages: [
                Some(MessageData {
                    msg_id: "one".into(),
                    msg_seq: 1,
                    recall_timestamp,
                    ..Default::default()
                }),
                additional.then(|| MessageData {
                    msg_id: "two".into(),
                    msg_seq: 2,
                    ..Default::default()
                }),
            ]
            .into_iter()
            .flatten()
            .collect(),
        };
        history.merge(chat(123, false), true, true).unwrap();
        let snapshot = history.export().unwrap();
        let different = History {
            root: root.clone(),
            owner: "account-b".into(),
        };
        assert!(
            matches!(different.validate(snapshot["history"].clone()), Err(e) if e.kind == "backupOwner")
        );
        history.merge(chat(0, true), false, true).unwrap();
        let saved = history.read(2, "../same-id").unwrap().unwrap();
        assert_eq!(saved.messages.len(), 2);
        assert_eq!(saved.messages[1].recall_timestamp, 123);
        fs::remove_file(history.path(2, "../same-id")).unwrap();
        fs::remove_dir(root).unwrap();
    }
}
