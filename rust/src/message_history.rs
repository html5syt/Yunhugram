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
};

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

    fn merge(&self, mut incoming: ChatHistory, from_server: bool) -> Result<()> {
        if incoming.messages.is_empty() {
            return Ok(());
        }
        if let Some(existing) = self.read(incoming.kind, &incoming.id)? {
            let matches = {
                let known: HashMap<_, _> = existing
                    .messages
                    .iter()
                    .map(|m| (m.msg_id.as_str(), m))
                    .collect();
                incoming.messages.iter().all(|m| {
                    known
                        .get(m.msg_id.as_str())
                        .is_some_and(|old| !from_server || *old == m)
                })
            };
            if matches {
                return Ok(());
            }
            let (old, new) = if from_server {
                (existing.messages, incoming.messages)
            } else {
                (incoming.messages, existing.messages)
            };
            let mut by_id = HashMap::with_capacity(old.len() + new.len());
            for message in old.into_iter().chain(new) {
                by_id.insert(message.msg_id.clone(), message);
            }
            incoming.messages = by_id.into_values().collect();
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
        let temp = path.with_extension("tmp");
        fs::write(&temp, bytes).map_err(storage)?;
        fs::rename(temp, path).map_err(storage)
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

    pub async fn remember_messages(&self, kind: i32, id: String, messages: Vec<MessageData>) {
        let history = self.history();
        if spawn(move || history.merge(ChatHistory { kind, id, messages }, true))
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
                    history.merge(chat, false)?;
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
        history.merge(chat(123, false), true).unwrap();
        let snapshot = history.export().unwrap();
        let different = History {
            root: root.clone(),
            owner: "account-b".into(),
        };
        assert!(
            matches!(different.validate(snapshot["history"].clone()), Err(e) if e.kind == "backupOwner")
        );
        history.merge(chat(0, true), false).unwrap();
        let saved = history.read(2, "../same-id").unwrap().unwrap();
        assert_eq!(saved.messages.len(), 2);
        assert_eq!(saved.messages[1].recall_timestamp, 123);
        fs::remove_file(history.path(2, "../same-id")).unwrap();
        fs::remove_dir(root).unwrap();
    }
}
