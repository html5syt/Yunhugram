//! 对话、通讯录、搜索和分享；保持服务端摘要的“未变化”语义。
use crate::{
    engine::{Engine, required},
    network::{CoreError, Result},
    protocol::{
        ClientsResponse, ContactResponse, ConversationListRequest, ConversationResponse,
        FriendRequestListRequest, ListRequest, RequestListResponse, RequestPagination,
    },
};
use prost::Message;
use reqwest::Method;
use serde_json::{Value, json};

impl Engine {
    pub async fn home_command(&mut self, kind: &str, args: &Value) -> Result<Value> {
        match kind {
            "getBotCommands" => self.list_bot_commands(args).await,
            "getMessages" | "getLocalMessages" | "getMessagesAround" | "searchChatMessages" | "sendMessage" | "sendChatAttachment" | "editMessage" | "recallMessage" | "recallMessagesBatch" | "deleteMessage" | "forwardMessage" | "getMessageEditHistory" | "submitA2ui" | "reportMessageButton" => self.message_command(kind, args).await,
            "exportMessageHistory" | "validateMessageHistory" | "importMessageHistory" => self.history_backup(kind, args).await,
            "countRecalledMessages" => self.count_recalled_messages().await,
            "purgeRecalledMessages" => self.purge_recalled_messages().await,
            "getChatUser" | "getGroupInfo" | "getBotInfo" | "getGroupMembers" | "getChatBoard" | "setChatMuted" | "editGroupMember" => {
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
            | "setGroupStopUpload"
            | "setGroupRecommend"
            | "setGroupShopEntry"
            | "getGroupCategories" => self.group_admin_command(kind, args).await,
            "getStickerPacks"
            | "getStickerPackDetail"
            | "addStickerPack"
            | "removeStickerPack"
            | "sortStickerPacks"
            | "createStickerPack"
            | "renameStickerPack"
            | "deleteStickerPack"
            | "addStickerToPack"
            | "renameStickerItem"
            | "removeStickerItem"
            | "getExpressions"
            | "addExpression"
            | "deleteExpression"
            | "toppingExpression"
            | "sendSticker" => self.sticker_command(kind, args).await,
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
            "syncDraft" => {
                let chat_id = required(args, "chatId")?;
                let input = args["input"].as_str().unwrap_or_default();
                let frame = json!({
                    "seq": uuid::Uuid::new_v4().simple().to_string(),
                    "cmd": "inputInfo",
                    "data": {
                        "chatId": chat_id,
                        "input": input,
                        "deviceId": self.config.device_id,
                    }
                });
                let sent = self
                    .socket
                    .as_ref()
                    .map(|conn| conn.send_text(frame.to_string()))
                    .unwrap_or(false);
                Ok(json!({"sent": sent}))
            }
            "getChatBackgrounds" => {
                let data = self
                    .net
                    .json("v1/chat-background/list", &self.token, json!({}))
                    .await?;
                let mut global_url = String::new();
                let list: Vec<Value> = data["list"]
                    .as_array()
                    .map(|arr| {
                        arr.iter()
                            .filter(|b| b["delFlag"].as_i64().unwrap_or(0) == 0)
                            .map(|b| {
                                let chat_id = b["chatId"].as_str().unwrap_or_default();
                                let img_url = b["imgUrl"].as_str().unwrap_or_default();
                                if chat_id == "all" && !img_url.is_empty() {
                                    global_url = img_url.to_owned();
                                }
                                json!({
                                    "id": b["id"].as_i64().unwrap_or(0),
                                    "userId": b["userId"].as_str().unwrap_or_default(),
                                    "chatId": chat_id,
                                    "imgUrl": img_url,
                                    "updateTime": b["updateTime"].as_i64().unwrap_or(0),
                                })
                            })
                            .collect()
                    })
                    .unwrap_or_default();
                Ok(json!({"list": list, "globalUrl": global_url}))
            }
            "setChatBackground" => {
                let chat_id = args["chatId"]
                    .as_str()
                    .filter(|s| !s.is_empty())
                    .unwrap_or("all");
                let key = if let Some(path) = args["path"].as_str().filter(|s| !s.is_empty()) {
                    let bytes = std::fs::read(path)
                        .map_err(|_| CoreError::new("request", "无法读取所选壁纸文件"))?;
                    if bytes.len() > 20 * 1024 * 1024 {
                        return Err(CoreError::new("request", "壁纸图片过大，请选择 20MB 以内的图片"));
                    }
                    let ext = if bytes.starts_with(b"\xff\xd8\xff") {
                        "jpg"
                    } else if bytes.starts_with(b"\x89PNG\r\n\x1a\n") {
                        "png"
                    } else if bytes.starts_with(b"RIFF") && bytes.get(8..12) == Some(b"WEBP") {
                        "webp"
                    } else {
                        return Err(CoreError::new("request", "请选择 JPG、PNG 或 WebP 图片"));
                    };
                    crate::uploads::upload(
                        &self.net,
                        &self.token,
                        "v1/misc/qiniu-token",
                        bytes,
                        ext,
                    )
                    .await?
                } else {
                    let raw = args["url"].as_str().unwrap_or_default().trim();
                    if raw.is_empty() {
                        String::new()
                    } else if let Some(stripped) = raw
                        .strip_prefix("https://chat-img.jwznb.com/")
                        .or_else(|| raw.strip_prefix("http://chat-img.jwznb.com/"))
                    {
                        stripped.split('?').next().unwrap_or(stripped).to_owned()
                    } else {
                        raw.to_owned()
                    }
                };
                self.net
                    .json(
                        "v1/chat-background/edit",
                        &self.token,
                        json!({
                            "userId": self.user.as_ref().map(|u| u.id.as_str()).unwrap_or_default(),
                            "chatId": chat_id,
                            "url": key,
                        }),
                    )
                    .await?;
                let full_url = if key.is_empty() {
                    String::new()
                } else if key.starts_with("http://") || key.starts_with("https://") {
                    key.clone()
                } else {
                    format!("https://chat-img.jwznb.com/{key}")
                };
                Ok(json!({"url": full_url, "key": key}))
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
            "getOnlineDevices" => {
                let response: ClientsResponse = self
                    .net
                    .protobuf("v1/user/clients", &self.token, Method::GET, Vec::new())
                    .await?;
                Ok(json!({"devices": response.devices}))
            }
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
            "getFriendRequests" => {
                let page = args["page"]
                    .as_i64()
                    .and_then(|n| i32::try_from(n).ok())
                    .filter(|&n| n > 0)
                    .unwrap_or(1);
                let size = args["size"]
                    .as_i64()
                    .and_then(|n| i32::try_from(n).ok())
                    .filter(|&n| (1..=100).contains(&n))
                    .unwrap_or(50);
                let req = FriendRequestListRequest {
                    pagination: Some(RequestPagination { size, page }),
                };
                let response: RequestListResponse = self
                    .net
                    .protobuf(
                        "v1/friend/request-list",
                        &self.token,
                        Method::POST,
                        req.encode_to_vec(),
                    )
                    .await?;
                // 依据官方协议：agree == 0 且 ignore == 1 的请求已被忽略，客户端不予展示。
                let requests: Vec<_> = response
                    .requests
                    .into_iter()
                    .filter(|item| !(item.result == 0 && item.ignore == 1))
                    .collect();
                Ok(json!({
                    "requests": requests,
                    "total": response.total,
                    "pending": response.pending,
                }))
            }
            "agreeFriendApply" => {
                let id = args["id"]
                    .as_i64()
                    .ok_or_else(|| CoreError::new("request", "申请编号无效"))?;
                let agree = args["agree"].as_i64().unwrap_or(1);
                // 官方客户端只发送 1（通过）或 2（拒绝），不发送 3/4。
                if !matches!(agree, 1 | 2) {
                    return Err(CoreError::new("request", "处理结果无效"));
                }
                self.net
                    .json(
                        "v1/friend/agree-apply",
                        &self.token,
                        json!({"id": id, "agree": agree}),
                    )
                    .await
            }
            "agreeGroupInvite" => {
                let id = args["id"]
                    .as_i64()
                    .ok_or_else(|| CoreError::new("request", "申请编号无效"))?;
                let agree = args["agree"].as_i64().unwrap_or(1);
                // 官方客户端只发送 1（通过）或 2（拒绝），不发送 3/4。
                if !matches!(agree, 1 | 2) {
                    return Err(CoreError::new("request", "处理结果无效"));
                }
                self.net
                    .json(
                        "v1/group/agree-invite",
                        &self.token,
                        json!({"id": id, "agree": agree}),
                    )
                    .await
            }
            "ignoreFriendApply" => {
                let id = args["id"]
                    .as_i64()
                    .ok_or_else(|| CoreError::new("request", "申请编号无效"))?;
                self.net
                    .json(
                        "v1/friend/ignore-apply",
                        &self.token,
                        json!({"id": id, "ignore": 1}),
                    )
                    .await
            }
            "deleteFriendRequest" => {
                let id = args["id"]
                    .as_i64()
                    .ok_or_else(|| CoreError::new("request", "请求编号无效"))?;
                self.net
                    .json(
                        "v1/friend/delete-request",
                        &self.token,
                        json!({"id": id}),
                    )
                    .await
            }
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
                let target_id = args["chatId"]
                    .as_str()
                    .filter(|s| !s.is_empty())
                    .unwrap_or(&user.id);
                let target_type = args["chatType"]
                    .as_i64()
                    .filter(|v| (1..=3).contains(v))
                    .unwrap_or(1);
                let target_name = args["chatName"]
                    .as_str()
                    .filter(|s| !s.is_empty())
                    .unwrap_or(&user.name);
                let data = self
                    .net
                    .json(
                        "v1/share/create",
                        &self.token,
                        json!({"chatId":target_id,"chatType":target_type,"chatName":target_name}),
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
    ConversationListRequest {
        pagination: None,
        hash: None,
    }
    .encode_to_vec()
}

#[cfg(test)]
mod tests {
    #[test]
    fn full_conversation_request_omits_digest() {
        assert!(super::conversation_list_body().is_empty());
    }
}
