//! 文本发送与历史记录，成功状态由服务端确认。
use crate::{
    engine::{Engine, required},
    network::{CoreError, Result},
    protocol::{
        ButtonReportRequest, MessageContent, MessageList, MessageListRequest, MsgListBySeqRequest,
        RecallMessage, SendMessage, StatusResponse,
    },
};
use prost::Message;
use reqwest::Method;
use serde_json::{Value, json};
impl Engine {
    pub async fn message_command(&mut self, kind: &str, args: &Value) -> Result<Value> {
        let chat_id = required(args, "chatId")?.to_owned();
        let chat_type = args["chatType"]
            .as_i64()
            .filter(|v| (1..=3).contains(v))
            .ok_or_else(|| CoreError::new("request", "聊天对象类别无效"))?
            as i32;
        if matches!(
            kind,
            "submitA2ui"
                | "reportMessageButton"
                | "sendChatAttachment"
                | "editMessage"
                | "recallMessage"
                | "recallMessagesBatch"
                | "deleteMessage"
                | "forwardMessage"
                | "getMessageEditHistory"
        ) && args["generation"].as_u64() != Some(self.generation)
        {
            return Err(CoreError::new("request", "请在当前账号中重新打开这条消息"));
        }
        match kind {
            "getLocalMessages" => {
                let rows = self
                    .local_messages(chat_type, chat_id)
                    .await
                    .unwrap_or_default();
                Ok(json!({"list": rows}))
            }
            "getMessages" => {
                let request = MessageListRequest {
                    msg_count: 30,
                    msg_id: args["before"].as_str().unwrap_or_default().into(),
                    chat_id: chat_id.clone(),
                    chat_type,
                };
                let response: Result<MessageList> = self
                    .net
                    .protobuf(
                        "v1/msg/list-message",
                        &self.token,
                        Method::POST,
                        request.encode_to_vec(),
                    )
                    .await;
                let response = match response {
                    Ok(response) => response,
                    Err(error) if error.kind == "network" && args["includeOffline"] == true => {
                        let rows = self
                            .local_messages(chat_type, chat_id)
                            .await
                            .unwrap_or_default();
                        if rows.is_empty() {
                            return Err(error);
                        }
                        return Ok(json!({"list":[], "archive":rows, "offline":error.message}));
                    }
                    Err(error) => return Err(error),
                };
                let anti_recall = args["antiRecall"] == true;
                let has_more = response.data.len() >= 30;
                let data = if anti_recall {
                    self.enrich_recalled_messages(chat_type, chat_id.clone(), response.data)
                        .await
                } else {
                    response.data
                };
                let mut result = json!({"list":data,"hasMore":has_more});
                self.remember_messages(chat_type, chat_id.clone(), data, anti_recall)
                    .await;
                if !has_more && args["includeArchive"] == true {
                    result["archive"] = json!(
                        self.local_messages(chat_type, chat_id)
                            .await
                            .unwrap_or_default()
                    );
                }
                Ok(result)
            }
            "reportMessageButton" => {
                let user_id = self
                    .user
                    .as_ref()
                    .ok_or_else(|| CoreError::new("request", "请先登录"))?
                    .id
                    .clone();
                let request = ButtonReportRequest {
                    msg_id: required(args, "msgId")?.into(),
                    chat_type,
                    chat_id,
                    user_id,
                    button_value: args["buttonValue"]
                        .as_str()
                        .ok_or_else(|| CoreError::new("request", "缺少按钮值"))?
                        .into(),
                };
                let _: StatusResponse = self
                    .net
                    .protobuf(
                        "v1/msg/button-report",
                        &self.token,
                        Method::POST,
                        request.encode_to_vec(),
                    )
                    .await?;
                Ok(json!({}))
            }
            "submitA2ui" => {
                let values = args["formContext"]
                    .as_object()
                    .filter(|v| {
                        v.len() <= 32
                            && v.values().all(|item| !item.is_array() && !item.is_object())
                    })
                    .ok_or_else(|| CoreError::new("request", "无法发送这些表单内容"))?;
                let interaction = required(args, "interactionJson")?;
                if interaction.len() > 65536 {
                    return Err(CoreError::new("request", "填写的内容过多"));
                }
                self.net
                    .json(
                        "v1/msg/a2ui-form-report",
                        &self.token,
                        json!({
                            "chatId": chat_id, "chatType": chat_type,
                            "msgId": required(args, "msgId")?,
                            "senderId": required(args, "senderId")?,
                            "actionName": required(args, "actionName")?,
                            "sourceComponentId": required(args, "sourceComponentId")?,
                            "formContext": values, "interactionJson": interaction,
                        }),
                    )
                    .await?;
                Ok(json!({}))
            }
            "sendMessage" | "sendChatAttachment" => {
                let command_id = match args.get("commandId") {
                    None => 0,
                    Some(v) if kind == "sendMessage" && chat_type != 1 => v
                        .as_i64()
                        .filter(|id| *id > 0)
                        .ok_or_else(|| CoreError::new("request", "机器人指令无效"))?,
                    _ => return Err(CoreError::new("request", "机器人指令无效")),
                };
                let (content_type, content) = if kind == "sendChatAttachment" {
                    crate::attachments::prepare(self, args).await?
                } else if args.get("commandForm").is_some() {
                    if command_id == 0 {
                        return Err(CoreError::new("request", "请先选择机器人指令"));
                    }
                    (
                        5,
                        MessageContent {
                            form: crate::bot_commands::form_payload(args)?,
                            ..Default::default()
                        },
                    )
                } else {
                    let text_kind =
                        if args["contentType"].as_i64() == Some(3) || args["markdown"] == true {
                            3
                        } else {
                            1
                        };
                    (
                        text_kind,
                        MessageContent {
                            text: required(args, "text")?.into(),
                            parent: args["parentText"].as_str().unwrap_or_default().into(),
                            parent_img_url: args["parentImgUrl"]
                                .as_str()
                                .unwrap_or_default()
                                .into(),
                            parent_img_name: args["parentImgName"]
                                .as_str()
                                .unwrap_or_default()
                                .into(),
                            at: args["atIds"]
                                .as_array()
                                .map(|items| {
                                    items
                                        .iter()
                                        .filter_map(|v| v.as_str().map(str::to_owned))
                                        .filter(|id| !id.is_empty())
                                        .collect()
                                })
                                .unwrap_or_default(),
                            ..Default::default()
                        },
                    )
                };
                let msg_id = uuid::Uuid::new_v4().simple().to_string();
                let parent_id = args["parentId"].as_str().unwrap_or_default().into();
                let request = SendMessage {
                    msg_id: msg_id.clone(),
                    chat_id,
                    chat_type,
                    content: Some(content),
                    content_type,
                    command_id,
                    parent_id,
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
                Ok(json!({"messageId":msg_id}))
            }
            "editMessage" => {
                let msg_id = required(args, "msgId")?.to_owned();
                let text = required(args, "text")?.to_owned();
                let request = SendMessage {
                    msg_id: msg_id.clone(),
                    chat_id,
                    chat_type,
                    content: Some(MessageContent {
                        text,
                        parent: args["parentText"].as_str().unwrap_or_default().into(),
                        parent_img_url: args["parentImgUrl"].as_str().unwrap_or_default().into(),
                        parent_img_name: args["parentImgName"].as_str().unwrap_or_default().into(),
                        ..Default::default()
                    }),
                    content_type: if args["contentType"].as_i64() == Some(3)
                        || args["markdown"] == true
                    {
                        3
                    } else {
                        1
                    },
                    command_id: 0,
                    parent_id: args["parentId"].as_str().unwrap_or_default().into(),
                };
                let _: StatusResponse = self
                    .net
                    .protobuf(
                        "v1/msg/edit-message",
                        &self.token,
                        Method::POST,
                        request.encode_to_vec(),
                    )
                    .await?;
                Ok(json!({"messageId": msg_id}))
            }
            "recallMessage" => {
                let msg_id = required(args, "msgId")?.to_owned();
                let request = RecallMessage {
                    msg_id: vec![msg_id],
                    chat_id,
                    chat_type,
                };
                let _: StatusResponse = self
                    .net
                    .protobuf(
                        "v1/msg/recall-msg",
                        &self.token,
                        Method::POST,
                        request.encode_to_vec(),
                    )
                    .await?;
                Ok(json!({}))
            }
            "recallMessagesBatch" => {
                let ids: Vec<String> = args["msgIds"]
                    .as_array()
                    .map(|list| {
                        list.iter()
                            .filter_map(|v| v.as_str().map(str::to_owned))
                            .filter(|s| !s.is_empty())
                            .collect()
                    })
                    .unwrap_or_default();
                if ids.is_empty() {
                    return Err(CoreError::new("request", "请选择要撤回的消息"));
                }
                let request = RecallMessage {
                    msg_id: ids,
                    chat_id,
                    chat_type,
                };
                let _: StatusResponse = self
                    .net
                    .protobuf(
                        "v1/msg/recall-msg-batch",
                        &self.token,
                        Method::POST,
                        request.encode_to_vec(),
                    )
                    .await?;
                Ok(json!({}))
            }
            "deleteMessage" => {
                let msg_id = required(args, "msgId")?;
                self.net
                    .json(
                        "v1/msg/delete",
                        &self.token,
                        json!({"chatId": chat_id, "msgId": msg_id, "chatType": chat_type}),
                    )
                    .await?;
                Ok(json!({}))
            }
            "forwardMessage" => {
                let msg_id = required(args, "msgId")?;
                let targets = args["receive"]
                    .as_array()
                    .filter(|list| !list.is_empty())
                    .ok_or_else(|| CoreError::new("request", "请选择要转发的目标聊天"))?;
                let mut receive = Vec::with_capacity(targets.len());
                for item in targets {
                    let target_id = item["chatId"]
                        .as_str()
                        .filter(|s| !s.is_empty())
                        .ok_or_else(|| CoreError::new("request", "目标聊天编号无效"))?;
                    let target_type = item["chatType"]
                        .as_i64()
                        .filter(|v| (1..=3).contains(v))
                        .ok_or_else(|| CoreError::new("request", "目标聊天类别无效"))?;
                    receive.push(json!({"chatId": target_id, "chatType": target_type}));
                }
                self.net
                    .json(
                        "v1/msg/msg-forward",
                        &self.token,
                        json!({
                            "msgId": msg_id,
                            "chatType": chat_type,
                            "receive": receive,
                        }),
                    )
                    .await?;
                Ok(json!({}))
            }
            "getMessageEditHistory" => {
                let msg_id = required(args, "msgId")?;
                let page = args["page"].as_u64().unwrap_or(1).max(1);
                let size = args["size"].as_u64().unwrap_or(20).clamp(1, 50);
                self.net
                    .json(
                        "v1/msg/list-message-edit-record",
                        &self.token,
                        json!({"msgId": msg_id, "page": page, "size": size}),
                    )
                    .await
            }
            "searchChatMessages" => {
                let word = args["word"].as_str().unwrap_or_default().trim();
                let kind_filter = args["type"]
                    .as_str()
                    .filter(|s| !s.is_empty())
                    .unwrap_or("all");
                if word.is_empty() && kind_filter == "all" {
                    return Ok(json!({"list": [], "hasMore": false, "nextTime": 0}));
                }
                let size = args["size"].as_i64().unwrap_or(30).clamp(1, 50);
                let time = args["time"]
                    .as_i64()
                    .filter(|&t| t > 0)
                    .unwrap_or(9_999_999_999_999);
                let direction = args["direction"].as_i64().unwrap_or(1);
                let data = self
                    .net
                    .json(
                        "v1/search/chat-search",
                        &self.token,
                        json!({
                            "word": word,
                            "chatId": chat_id,
                            "chatType": chat_type,
                            "type": kind_filter,
                            "size": size,
                            "time": time,
                            "direction": direction,
                        }),
                    )
                    .await?;
                let list = data["list"].as_array().cloned().unwrap_or_default();
                let mut min_time: Option<i64> = None;
                for item in &list {
                    if let Some(ts) = item["time"].as_i64()
                        && ts > 0
                    {
                        min_time = Some(match min_time {
                            Some(cur) => cur.min(ts),
                            None => ts,
                        });
                    }
                }
                let has_more = (list.len() as i64) >= size && min_time.is_some();
                let next_time = min_time.map(|t| t.saturating_sub(1)).unwrap_or(0);
                Ok(json!({
                    "list": list,
                    "hasMore": has_more,
                    "nextTime": next_time,
                }))
            }
            "getMessagesAround" => {
                let msg_id = required(args, "msgId")?;
                let sequence = args["sequence"]
                    .as_i64()
                    .and_then(|v| i32::try_from(v).ok())
                    .unwrap_or(0);
                let before_size = args["beforeSize"].as_i64().unwrap_or(15).clamp(0, 30) as i32;
                let after_size = args["afterSize"].as_i64().unwrap_or(15).clamp(0, 30) as i32;
                let request = MsgListBySeqRequest {
                    size: 0,
                    sequence,
                    chat_type,
                    chat_id: chat_id.clone(),
                    before_size,
                    after_size,
                    msg_id: msg_id.into(),
                };
                let response: MessageList = self
                    .net
                    .protobuf(
                        "v1/msg/list-message-by-mid-seq",
                        &self.token,
                        Method::POST,
                        request.encode_to_vec(),
                    )
                    .await?;
                Ok(json!({"list": response.data}))
            }
            _ => Err(CoreError::new("request", "未知的消息操作")),
        }
    }
}
