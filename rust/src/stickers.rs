//! 贴纸包与个人收藏表情接口（对应云湖 v1/sticker/* 与 v1/expression/*）。
use crate::{
    engine::{Engine, required},
    network::{CoreError, Result},
    protocol::{MessageContent, SendMessage, StatusResponse},
    uploads::upload_sticker_image,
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

fn normalize_sticker_item(item: &Value) -> Value {
    let key = item["url"].as_str().unwrap_or_default();
    json!({
        "id": item["id"].as_i64().unwrap_or(0),
        "name": item["name"].as_str().unwrap_or_default(),
        "key": key,
        "url": normalize_url(key),
        "packId": item["stickerPackId"].as_i64().unwrap_or(0),
        "createBy": item["createBy"].as_str().unwrap_or_default(),
    })
}

fn normalize_sticker_pack(pack: &Value) -> Value {
    let items = pack["stickerItems"]
        .as_array()
        .map(|arr| {
            arr.iter()
                .filter(|item| item["delFlag"].as_i64().unwrap_or(0) == 0)
                .map(normalize_sticker_item)
                .collect::<Vec<_>>()
        })
        .unwrap_or_default();
    json!({
        "id": pack["id"].as_i64().unwrap_or(0),
        "name": pack["name"].as_str().unwrap_or_default(),
        "createBy": pack["createBy"].as_str().unwrap_or_default(),
        "userCount": pack["userCount"].as_i64().unwrap_or(0),
        "sort": pack["sort"].as_i64().unwrap_or(0),
        "items": items,
    })
}

fn encode_sort_payload(ids: &[i64]) -> String {
    let total = ids.len();
    let entries: Vec<Value> = ids
        .iter()
        .enumerate()
        .map(|(index, id)| {
            json!({
                "id": id.to_string(),
                "sort": (total - index).to_string(),
            })
        })
        .collect();
    Value::Array(entries).to_string()
}

fn positive_id(args: &Value, key: &str, message: &str) -> Result<i64> {
    args[key]
        .as_i64()
        .filter(|v| *v > 0)
        .ok_or_else(|| CoreError::new("request", message))
}

impl Engine {
    pub async fn sticker_command(&mut self, kind: &str, args: &Value) -> Result<Value> {
        match kind {
            "getStickerPacks" => {
                let data = self
                    .net
                    .json("v1/sticker/list", &self.token, json!({}))
                    .await?;
                let packs = data["stickerPacks"]
                    .as_array()
                    .map(|arr| {
                        arr.iter()
                            .filter(|p| p["delFlag"].as_i64().unwrap_or(0) == 0)
                            .map(normalize_sticker_pack)
                            .collect::<Vec<_>>()
                    })
                    .unwrap_or_default();
                Ok(json!({"packs": packs}))
            }
            "getStickerPackDetail" => {
                let id = positive_id(args, "id", "缺少贴纸包编号")?;
                let data = self
                    .net
                    .json("v1/sticker/detail", &self.token, json!({"id": id}))
                    .await?;
                let pack = normalize_sticker_pack(&data["stickerPack"]);
                let user = &data["user"];
                let author = if user.is_object() {
                    json!({
                        "userId": user["user_id"].as_str().unwrap_or_default(),
                        "nickname": user["nickname"].as_str().unwrap_or_default(),
                        "avatarUrl": normalize_url(user["avatar_url"].as_str().unwrap_or_default()),
                    })
                } else {
                    Value::Null
                };
                Ok(json!({"pack": pack, "author": author}))
            }
            "addStickerPack" => {
                let id = positive_id(args, "id", "缺少贴纸包编号")?;
                self.net
                    .json("v1/sticker/add", &self.token, json!({"id": id}))
                    .await
            }
            "removeStickerPack" => {
                let id = positive_id(args, "id", "缺少贴纸包编号")?;
                self.net
                    .json(
                        "v1/sticker/remove-sticker-pack",
                        &self.token,
                        json!({"id": id}),
                    )
                    .await
            }
            "sortStickerPacks" => {
                let ids: Vec<i64> = args["ids"]
                    .as_array()
                    .map(|arr| {
                        arr.iter()
                            .filter_map(Value::as_i64)
                            .filter(|v| *v > 0)
                            .collect()
                    })
                    .unwrap_or_default();
                if ids.is_empty() {
                    return Err(CoreError::new("request", "缺少贴纸包排序列表"));
                }
                let sort = encode_sort_payload(&ids);
                self.net
                    .json("v1/sticker/sort", &self.token, json!({"sort": sort}))
                    .await
            }
            "createStickerPack" => {
                let name = required(args, "name")?.trim().to_owned();
                let data = self
                    .net
                    .json("v1/sticker/create-pack", &self.token, json!({"name": name}))
                    .await?;
                Ok(json!({"id": data["id"].as_i64().unwrap_or(0)}))
            }
            "renameStickerPack" => {
                let id = positive_id(args, "id", "缺少贴纸包编号")?;
                let name = required(args, "name")?.trim().to_owned();
                self.net
                    .json(
                        "v1/sticker/rename-pack",
                        &self.token,
                        json!({"id": id, "name": name}),
                    )
                    .await
            }
            "deleteStickerPack" => {
                let id = positive_id(args, "id", "缺少贴纸包编号")?;
                self.net
                    .json("v1/sticker/delete-pack", &self.token, json!({"id": id}))
                    .await
            }
            "addStickerToPack" => {
                let pack_id = positive_id(args, "stickerPackId", "缺少贴纸包编号")?;
                let name = args["name"].as_str().unwrap_or_default().trim().to_owned();
                let key = if let Some(path) = args["path"].as_str().filter(|p| !p.trim().is_empty())
                {
                    upload_sticker_image(&self.net, &self.token, path.trim()).await?
                } else {
                    required(args, "url")?.trim().to_owned()
                };
                let label = if name.is_empty() {
                    chrono_stamp()
                } else {
                    name
                };
                self.net
                    .json(
                        "v1/sticker/add-sticker",
                        &self.token,
                        json!({
                            "name": label,
                            "url": key,
                            "stickerPackId": pack_id,
                        }),
                    )
                    .await
            }
            "renameStickerItem" => {
                let id = positive_id(args, "id", "缺少贴纸编号")?;
                let name = required(args, "name")?.trim().to_owned();
                self.net
                    .json(
                        "v1/sticker/rename-sticker",
                        &self.token,
                        json!({"id": id, "name": name}),
                    )
                    .await
            }
            "removeStickerItem" => {
                let id = positive_id(args, "id", "缺少贴纸编号")?;
                self.net
                    .json("v1/sticker/remove-sticker", &self.token, json!({"id": id}))
                    .await
            }
            "getExpressions" => {
                let data = self
                    .net
                    .json("v1/expression/list", &self.token, json!({}))
                    .await?;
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
                let url = normalize_url(required(args, "url")?);
                self.net
                    .json("v1/expression/create", &self.token, json!({"url": url}))
                    .await
            }
            "deleteExpression" => {
                let id = positive_id(args, "id", "缺少表情编号")?;
                self.net
                    .json("v1/expression/delete", &self.token, json!({"id": id}))
                    .await
            }
            "toppingExpression" => {
                let id = positive_id(args, "id", "缺少表情编号")?;
                self.net
                    .json("v1/expression/topping", &self.token, json!({"id": id}))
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
                let expression_id = args["expressionId"].as_str().unwrap_or_default().to_owned();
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

fn chrono_stamp() -> String {
    std::time::SystemTime::now()
        .duration_since(std::time::UNIX_EPOCH)
        .map(|d| d.as_secs().to_string())
        .unwrap_or_else(|_| "sticker".to_owned())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn expression_content_encodes_verified_protobuf_tags() {
        let content = MessageContent {
            image: "sticker/abc.jpg".into(),
            expression_id: String::new(),
            sticker_item_id: 18951,
            sticker_pack_id: 894,
            ..Default::default()
        };
        let encoded = content.encode_to_vec();
        let decoded = MessageContent::decode(encoded.as_slice()).unwrap();
        assert_eq!(decoded.image, "sticker/abc.jpg");
        assert_eq!(decoded.sticker_item_id, 18951);
        assert_eq!(decoded.sticker_pack_id, 894);
        assert_eq!(
            normalize_url("sticker/abc.jpg"),
            "https://chat-img.jwznb.com/sticker/abc.jpg"
        );
        let sort_json: Value = serde_json::from_str(&encode_sort_payload(&[10, 20])).unwrap();
        assert_eq!(sort_json[0]["id"], "10");
        assert_eq!(sort_json[0]["sort"], "2");
        assert_eq!(sort_json[1]["id"], "20");
        assert_eq!(sort_json[1]["sort"], "1");
    }
}
