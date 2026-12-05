//! 贴纸包与个人收藏表情接口（对应云湖 v1/sticker/* 与 v1/expression/*）。
use crate::{
    engine::{Engine, required},
    network::{CoreError, Result},
    protocol::{MessageContent, SendMessage, StatusResponse},
};
use prost::Message;
use reqwest::Method;
use serde_json::{Value, json};

const IMG_BASE: &str = "https://chat-img.jwznb.com/";

fn normalize_url(raw: &str) -> String {
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return String::new();
    }
    if trimmed.starts_with("http://") || trimmed.starts_with("https://") {
        trimmed.to_owned()
    } else {
        format!("{IMG_BASE}{}", trimmed.trim_start_matches('/'))
    }
}

impl Engine {
    pub async fn sticker_command(&mut self, kind: &str, args: &Value) -> Result<Value> {
        match kind {
            "getStickers" => {
                let data = self.net.json("v1/sticker/list", &self.token, json!({})).await?;
                let packs = data["stickerPacks"]
                    .as_array()
                    .map(|arr| {
                        arr.iter()
                            .filter(|p| p["delFlag"].as_i64().unwrap_or(0) == 0)
                            .map(|p| {
                                let items = p["stickerItems"]
                                    .as_array()
                                    .map(|its| {
                                        its.iter()
                                            .filter(|i| i["delFlag"].as_i64().unwrap_or(0) == 0)
                                            .map(|i| {
                                                let key = i["url"].as_str().unwrap_or_default();
                                                json!({
                                                    "id": i["id"].as_i64().unwrap_or(0),
                                                    "packId": i["stickerPackId"].as_i64().unwrap_or_else(|| p["id"].as_i64().unwrap_or(0)),
                                                    "name": i["name"].as_str().unwrap_or_default(),
                                                    "key": key,
                                                    "url": normalize_url(key),
                                                })
                                            })
                                            .collect::<Vec<_>>()
                                    })
                                    .unwrap_or_default();
                                json!({
                                    "id": p["id"].as_i64().unwrap_or(0),
                                    "name": p["name"].as_str().unwrap_or_default(),
                                    "items": items,
                                })
                            })
                            .collect::<Vec<_>>()
                    })
                    .unwrap_or_default();
                Ok(json!({"packs": packs}))
            }
            "getExpressions" => {
                let data = self.net.json("v1/expression/list", &self.token, json!({})).await?;
                let items = data["expression"]
                    .as_array()
                    .map(|arr| {
                        arr.iter()
                            .filter(|i| i["delFlag"].as_i64().unwrap_or(0) == 0)
                            .map(|i| {
                                let key = i["url"].as_str().unwrap_or_default();
                                json!({
                                    "id": i["id"].as_i64().unwrap_or(0),
                                    "key": key,
                                    "url": normalize_url(key),
                                })
                            })
                            .collect::<Vec<_>>()
                    })
                    .unwrap_or_default();
                Ok(json!({"expressions": items}))
            }
            "addExpression" => {
                let url = required(args, "url")?;
                self.net
                    .json("v1/expression/create", &self.token, json!({"url": url}))
                    .await
            }
            "deleteExpression" => {
                let id = args["id"]
                    .as_i64()
                    .filter(|v| *v > 0)
                    .ok_or_else(|| CoreError::new("request", "缺少表情编号"))?;
                self.net
                    .json("v1/expression/delete", &self.token, json!({"id": id}))
                    .await
            }
            "sendSticker" => {
                let chat_id = required(args, "chatId")?.to_owned();
                let chat_type = args["chatType"]
                    .as_i64()
                    .filter(|v| (1..=3).contains(v))
                    .ok_or_else(|| CoreError::new("request", "聊天对象类别无效"))?
                    as i32;
                let image = required(args, "image")?.to_owned();
                let expression_id = args["expressionId"]
                    .as_str()
                    .unwrap_or_default()
                    .to_owned();
                let sticker_item_id = args["stickerItemId"].as_i64().unwrap_or(0);
                let sticker_pack_id = args["stickerPackId"].as_i64().unwrap_or(0);
                let msg_id = uuid::Uuid::new_v4().simple().to_string();
                let request = SendMessage {
                    msg_id: msg_id.clone(),
                    chat_id,
                    chat_type,
                    content: Some(MessageContent {
                        image,
                        expression_id,
                        sticker_item_id,
                        sticker_pack_id,
                        ..Default::default()
                    }),
                    content_type: 7,
                    command_id: 0,
                    parent_id: args["parentId"].as_str().unwrap_or_default().into(),
                };
                let _: StatusResponse = self
                    .net
                    .protobuf(
                        "v1/msg/send-message",
                        &self.token,
                        Method::POST,
                        request.encode_to_vec(),
                    )
                    .await?;
                Ok(json!({"messageId": msg_id}))
            }
            _ => Err(CoreError::new("request", "未知的表情命令")),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sticker_content_encodes_verified_protobuf_tags() {
        let content = MessageContent {
            image: "sticker/abc.jpg".into(),
            expression_id: "114514".into(),
            sticker_item_id: 18951,
            sticker_pack_id: 894,
            ..Default::default()
        };
        let encoded = content.encode_to_vec();
        let decoded = MessageContent::decode(encoded.as_slice()).unwrap();
        assert_eq!(decoded.image, "sticker/abc.jpg");
        assert_eq!(decoded.expression_id, "114514");
        assert_eq!(decoded.sticker_item_id, 18951);
        assert_eq!(decoded.sticker_pack_id, 894);
        assert_eq!(
            normalize_url("sticker/abc.jpg"),
            "https://chat-img.jwznb.com/sticker/abc.jpg"
        );
        assert_eq!(
            normalize_url("https://chat-img.jwznb.com/x.png"),
            "https://chat-img.jwznb.com/x.png"
        );
    }
}
