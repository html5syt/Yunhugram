//! 只解析云湖分享链接，不访问二维码中的地址。
use crate::{
    engine::Engine,
    network::{CoreError, Result},
};
use reqwest::Url;
use serde_json::{Value, json};

impl Engine {
    pub async fn resolve_share(&self, text: &str) -> Result<Value> {
        let (key, ts) = parse_share(text)
            .ok_or_else(|| CoreError::new("invalidShare", "这不是云湖分享二维码"))?;
        let data = self
            .net
            .json("v1/share/info", &self.token, json!({"key": key, "ts": ts}))
            .await?;
        let share = &data["share"];
        let id = share["chat_id"].as_str().filter(|id| !id.is_empty());
        let kind = share["chat_type"].as_u64().filter(|t| (1..=3).contains(t));
        let (Some(id), Some(kind)) = (id, kind) else {
            return Err(CoreError::new("protocol", "无法读取这个云湖联系人"));
        };
        if kind == 1 && self.user.as_ref().is_some_and(|user| user.id == id) {
            return Err(CoreError::new("ownShare", "这是你自己的二维码"));
        }
        let name = share["chat_name"]
            .as_str()
            .filter(|s| !s.is_empty())
            .unwrap_or(id);
        Ok(json!({"id": id, "type": kind, "name": name}))
    }
}

fn parse_share(text: &str) -> Option<(String, String)> {
    if text.len() > 1024 {
        return None;
    }
    let url = Url::parse(text.trim()).ok()?;
    if url.scheme() != "https"
        || url.host_str() != Some("yhfx.jwznb.com")
        || url.port().is_some()
        || !url.username().is_empty()
        || url.password().is_some()
        || url.path() != "/share"
        || url.fragment().is_some()
    {
        return None;
    }
    let (mut key, mut ts) = (None, None);
    for (name, value) in url.query_pairs() {
        match name.as_ref() {
            "key"
                if key.is_none()
                    && !value.is_empty()
                    && value.len() <= 64
                    && value
                        .bytes()
                        .all(|b| b.is_ascii_alphanumeric() || b == b'-' || b == b'_') =>
            {
                key = Some(value.into_owned());
            }
            "ts" if ts.is_none()
                && value.bytes().all(|b| b.is_ascii_digit())
                && value.parse::<u64>().is_ok_and(|t| t > 0) =>
            {
                ts = Some(value.into_owned());
            }
            "key" | "ts" => return None,
            _ => (),
        }
    }
    Some((key?, ts?))
}

#[cfg(test)]
mod tests {
    use super::parse_share;

    #[test]
    fn accepts_only_unambiguous_yunhu_share() {
        let valid = "https://yhfx.jwznb.com/share?key=Ab_30&ts=1754730310";
        assert_eq!(
            parse_share(valid),
            Some(("Ab_30".into(), "1754730310".into()))
        );
        for rejected in [
            valid.replace("https://", "http://"),
            valid.replace(".com/", ".com.example.test/"),
            valid.replace("yhfx.", "other@yhfx."),
            format!("{valid}&key=other"),
            valid.replace("1754730310", "0"),
        ] {
            assert!(parse_share(&rejected).is_none());
        }
    }
}
