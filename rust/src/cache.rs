//! 按账号隔离的列表缓存；绝不保存登录凭据。
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::{collections::BTreeMap, path::PathBuf};

#[derive(Default, Serialize, Deserialize)]
pub struct Cache {
    pub owner: String,
    pub entries: BTreeMap<String, Entry>,
    #[serde(skip)]
    pub path: PathBuf,
}
#[derive(Clone, Serialize, Deserialize)]
pub struct Entry {
    pub md5: String,
    pub data: Value,
}
impl Cache {
    pub fn open_account(directory: &str, owner: &str) -> Self {
        let directory = PathBuf::from(directory);
        let key: String = owner
            .as_bytes()
            .iter()
            .map(|byte| format!("{byte:02x}"))
            .collect();
        let path = directory.join("accounts").join(format!("{key}.json"));
        let legacy = directory.join("yhlib-cache.json");
        let read = |path: &PathBuf| {
            std::fs::read(path)
                .ok()
                .and_then(|b| serde_json::from_slice::<Self>(&b).ok())
                .filter(|cache| cache.owner == owner)
        };
        if let Some(mut cache) = read(&path) {
            cache.path = path;
            return cache;
        }
        if let Some(mut cache) = read(&legacy) {
            cache.path = path;
            if cache.save().is_ok() {
                let _ = std::fs::remove_file(legacy);
            }
            return cache;
        }
        Self {
            owner: owner.to_owned(),
            path,
            ..Self::default()
        }
    }
    pub fn hash(&self, key: &str) -> String {
        self.entries
            .get(key)
            .map(|e| e.md5.clone())
            .unwrap_or_default()
    }
    /// 仅请求了相同摘要时，空列表代表“没有变化”；否则空列表是有效结果。
    pub fn merge(&mut self, key: &str, requested: &str, md5: String, data: Value) -> Value {
        if !requested.is_empty()
            && requested == md5
            && data.as_array().is_some_and(|a| a.is_empty())
            && let Some(e) = self.entries.get(key)
        {
            return e.data.clone();
        }
        self.entries.insert(
            key.to_owned(),
            Entry {
                md5,
                data: data.clone(),
            },
        );
        data
    }
    pub fn save(&self) -> std::io::Result<()> {
        if let Some(parent) = self.path.parent() {
            std::fs::create_dir_all(parent)?;
        }
        let bytes = serde_json::to_vec(self).map_err(std::io::Error::other)?;
        let temporary = self
            .path
            .with_extension(format!("{}.tmp", std::process::id()));
        std::fs::write(&temporary, bytes)?;
        std::fs::rename(temporary, &self.path)
    }
}
#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;
    #[test]
    fn unchanged_empty_list_keeps_existing_cache() {
        let mut c = Cache::default();
        c.merge("chats", "", "a".into(), json!([{"chatId":"1"}]));
        assert_eq!(
            c.merge("chats", "a", "a".into(), json!([])),
            json!([{"chatId":"1"}])
        );
        assert_eq!(c.merge("chats", "a", "b".into(), json!([])), json!([]));
    }
    #[test]
    fn a_different_account_has_a_different_cache_path() {
        let first = Cache::open_account("unused-test-folder", "../1");
        let second = Cache::open_account("unused-test-folder", "2");
        assert_ne!(first.path, second.path);
        assert_eq!(first.path.parent(), second.path.parent());
    }
}
