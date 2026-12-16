//! 对话、通讯录、搜索和分享；保持服务端摘要的“未变化”语义。
use crate::{
    engine::{Engine, required},
    network::{CoreError, Result},
    protocol::{ContactResponse, ConversationResponse, ListRequest},
};
use prost::Message;
use reqwest::Method;
use serde_json::{Value, json};

impl Engine {
    pub async fn home_command(&mut self, kind: &str, args: &Value) -> Result<Value> {
        match kind {
            "getBotCommands" => self.list_bot_commands(args).await,
            "getMessages" | "sendMessage" | "sendChatAttachment" | "editMessage" | "recallMessage" | "recallMessagesBatch" | "deleteMessage" | "forwardMessage" | "getMessageEditHistory" | "submitA2ui" | "reportMessageButton" => self.message_command(kind, args).await,
            "exportMessageHistory" | "validateMessageHistory" | "importMessageHistory" => self.history_backup(kind, args).await,
            "purgeRecalledMessages" => self.purge_recalled_messages().await,
            "getChatUser" | "getGroupInfo" | "getGroupMembers" | "getChatBoard" | "setChatMuted" | "editGroupMember" => {
                self.chat_command(kind, args).await
            }
            "editGroupSettings" | "setGroupPermission" | "editGroupNickname" | "editChatRemark" => {
                self.chat_settings_command(kind, args).await
            }
            "createGroup"
            | "dismissGroup"
            | "inviteToGroup"
            | "getGroupBots"
            | "removeGroupBot"
            | "getGroupTags"
            | "createGroupTag"
            | "editGroupTag"
            | "deleteGroupTag"
            | "relateGroupTag"
            | "unrelateGroupTag"
            | "setGroupAutoDelete"
            | "setGroupKeyword"
            | "setGroupStopUpload" => self.group_admin_command(kind, args).await,
            "getExpressions" | "addExpression" | "deleteExpression" | "toppingExpression" | "sendSticker" => {
                self.sticker_command(kind, args).await
            }
            "getStickyChats" => {
                let data = self.net.json("v1/sticky/list", &self.token, json!({})).await?;
                let mut rows: Vec<Value> = data["sticky"]
                    .as_array()
                    .map(|arr| {
                        arr.iter()
                            .filter(|s| s["delFlag"].as_i64().unwrap_or(0) == 0)
                            .map(|s| {
                                json!({
                                    "id": s["id"].as_i64().unwrap_or(0),
                                    "chatId": s["chatId"].as_str().unwrap_or_default(),
                                    "chatType": s["chatType"].as_i64().unwrap_or(0),
                                    "sort": s["sort"].as_i64().unwrap_or(0),
                                })
                            })
                            .collect()
                    })
                    .unwrap_or_default();
                rows.sort_by_key(|s| std::cmp::Reverse(s["sort"].as_i64().unwrap_or(0)));
                Ok(json!({"sticky": rows}))
            }
            "addStickyChat" => {
                let chat_id = required(args, "chatId")?;
                let chat_type = args["chatType"]
                    .as_i64()
                    .filter(|v| (1..=3).contains(v))
                    .ok_or_else(|| CoreError::new("request", "聊天对象类别无效"))?;
                self.net
                    .json(
                        "v1/sticky/add",
                        &self.token,
                        json!({"chatId": chat_id, "chatType": chat_type}),
                    )
                    .await
            }
            "deleteStickyChat" => {
                let chat_id = required(args, "chatId")?;
                let chat_type = args["chatType"]
                    .as_i64()
                    .filter(|v| (1..=3).contains(v))
                    .ok_or_else(|| CoreError::new("request", "聊天对象类别无效"))?;
                self.net
                    .json(
                        "v1/sticky/delete",
                        &self.token,
                        json!({"chatId": chat_id, "chatType": chat_type}),
                    )
                    .await
            }
            "createBot" => {
                let request = crate::protocol::CreateBot {
                    name: required(args, "name")?.into(),
                    introduction: args["introduction"].as_str().unwrap_or_default().into(),
                    avatar_url: args["avatarUrl"].as_str().unwrap_or_default().into(),
                    private: args["private"] == true,
                };
                let response: crate::protocol::StatusResponse = self
                    .net
                    .protobuf(
                        "v1/bot/create-bot",
                        &self.token,
                        Method::POST,
                        request.encode_to_vec(),
                    )
                    .await?;
                Ok(json!({"created":response.status.is_some()}))
            }
            "getSelf" => Ok(json!(self.user)),
            "getConversations" => {
                let response: ConversationResponse = self
                    .net
                    .protobuf(
                        "v1/conversation/list",
                        &self.token,
                        Method::POST,
                        conversation_list_body(),
                    )
                    .await?;
                Ok(json!({"list":response.data}))
            }
            "getContacts" => {
                let hash = if args["force"] == true {
                    String::new()
                } else {
                    self.cache.hash("contacts")
                };
                let response: ContactResponse = self
                    .net
                    .protobuf(
                        "v1/friend/address-book-list",
                        &self.token,
                        Method::POST,
                        ListRequest { md5: Some(hash.clone()) }.encode_to_vec(),
                    )
                    .await?;
                let data = self.cache.merge("contacts", &hash, response.md5, json!(response.data));
                self.save_cache();
                Ok(json!({"list":data}))
            }
            "addContact" => self.net.json("v1/friend/apply",&self.token,json!({"chatId":required(args,"chatId")?,"chatType":args["chatType"],"remark":args["remark"].as_str().unwrap_or_default()})).await,
            "search" => {
                self.net
                    .json(
                        "v1/search/home-search",
                        &self.token,
                        json!({"word":required(args,"word")?}),
                    )
                    .await
            }
            "markRead" => {
                self.net
                    .json(
                        "v1/conversation/dismiss-notification",
                        &self.token,
                        json!({"chatId":required(args,"chatId")?}),
                    )
                    .await
            }
            "removeConversation" => {
                self.net
                    .json(
                        "v1/conversation/remove",
                        &self.token,
                        json!({"chatId":required(args,"chatId")?}),
                    )
                    .await
            }
            "resolveShare" => self.resolve_share(required(args, "url")?).await,
            "createShare" => {
                let user = self
                    .user
                    .as_ref()
                    .ok_or_else(|| CoreError::new("sessionExpired", "请重新登录"))?;
                let data = self
                    .net
                    .json(
                        "v1/share/create",
                        &self.token,
                        json!({"chatId":user.id,"chatType":1,"chatName":user.name}),
                    )
                    .await?;
                let base = data["shareUrl"]
                    .as_str()
                    .ok_or_else(|| CoreError::new("protocol", "服务器没有返回分享地址"))?;
                let key = required(&data, "key")?;
                let mut url = reqwest::Url::parse(base)
                    .map_err(|_| CoreError::new("protocol", "服务器返回了无效分享地址"))?;
                url.set_path("/share");
                url.query_pairs_mut()
                    .append_pair("key", key)
                    .append_pair("ts", &data["ts"].to_string());
                Ok(json!({"url":url.as_str()}))
            }
            _ => Err(CoreError::new("request", "未知的核心命令")),
        }
    }
}

/// 会话接口的全量请求必须省略摘要；发送空字符串会成功但返回空列表。
fn conversation_list_body() -> Vec<u8> {
    ListRequest { md5: None }.encode_to_vec()
}

#[cfg(test)]
mod tests {
    #[test]
    fn full_conversation_request_omits_digest() {
        assert!(super::conversation_list_body().is_empty());
    }
}
