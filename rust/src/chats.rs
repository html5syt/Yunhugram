//! 会话资料、群成员分页和通知开关。
use crate::{
    engine::{Engine, required},
    network::{CoreError, Result},
    protocol::{
        BoardRequest, BoardResponse, ChatUser, ChatUserRequest, ChatUserResponse, GroupInfo,
        GroupInfoRequest, GroupInfoResponse, GroupMembersRequest, GroupMembersResponse,
        MemberPaging,
    },
};
use prost::Message;
use reqwest::Method;
use serde_json::{Value, json};

impl Engine {
    pub async fn read_chat_user(&self, chat_id: &str) -> Result<ChatUser> {
        let request = ChatUserRequest { id: chat_id.into() };
        let response: ChatUserResponse = self
            .net
            .protobuf(
                "v1/user/get-user",
                &self.token,
                Method::POST,
                request.encode_to_vec(),
            )
            .await?;
        response
            .data
            .ok_or_else(|| CoreError::new("protocol", "没有收到用户资料，请重试"))
    }

    pub async fn read_group_info(&self, chat_id: &str) -> Result<GroupInfo> {
        let request = GroupInfoRequest {
            group_id: chat_id.into(),
        };
        let response: GroupInfoResponse = self
            .net
            .protobuf(
                "v1/group/info",
                &self.token,
                Method::POST,
                request.encode_to_vec(),
            )
            .await?;
        response
            .data
            .ok_or_else(|| CoreError::new("protocol", "没有收到群资料，请重试"))
    }

    pub async fn read_bot_info(&self, bot_id: &str) -> Result<Value> {
        #[derive(Clone, PartialEq, Message)]
        struct BotInfoReq {
            #[prost(string, tag = "2")]
            id: String,
        }
        #[derive(Clone, PartialEq, Message)]
        struct BotRecord {
            #[prost(string, tag = "1")]
            bot_id: String,
            #[prost(string, tag = "2")]
            bot_name: String,
            #[prost(string, tag = "4")]
            bot_avatar: String,
            #[prost(string, tag = "6")]
            bot_description: String,
            #[prost(string, tag = "7")]
            create_by: String,
            #[prost(int64, tag = "8")]
            create_time: i64,
            #[prost(int64, tag = "9")]
            headcount: i64,
            #[prost(int32, tag = "10")]
            private: i32,
            #[prost(int64, tag = "11")]
            is_stop: i64,
            #[prost(int32, tag = "15")]
            no_notify: i32,
            #[prost(int64, tag = "18")]
            is_sticky: i64,
        }
        #[derive(Clone, PartialEq, Message)]
        struct BotInfoResp {
            #[prost(message, optional, tag = "1")]
            status: Option<crate::protocol::Status>,
            #[prost(message, optional, tag = "2")]
            data: Option<BotRecord>,
        }
        let req = BotInfoReq { id: bot_id.into() };
        let resp: BotInfoResp = self
            .net
            .protobuf(
                "v1/bot/bot-info",
                &self.token,
                Method::POST,
                req.encode_to_vec(),
            )
            .await?;
        let bot = resp
            .data
            .ok_or_else(|| CoreError::new("protocol", "没有收到机器人资料，请重试"))?;
        Ok(json!({
            "id": bot.bot_id,
            "name": bot.bot_name,
            "avatarUrl": bot.bot_avatar,
            "introduction": bot.bot_description,
            "createBy": bot.create_by,
            "createTime": bot.create_time,
            "headcount": bot.headcount,
            "private": bot.private != 0,
            "isStop": bot.is_stop != 0,
            "doNotDisturb": bot.no_notify != 0,
            "isSticky": bot.is_sticky != 0,
        }))
    }

    pub async fn chat_command(&self, kind: &str, args: &Value) -> Result<Value> {
        let chat_id = required(args, "chatId")?;
        match kind {
            "getChatUser" => Ok(json!({"user": self.read_chat_user(chat_id).await?})),
            "getGroupInfo" => Ok(json!({"group": self.read_group_info(chat_id).await?})),
            "getBotInfo" => Ok(json!({"bot": self.read_bot_info(chat_id).await?})),
            "getGroupMembers" => {
                let page = args["page"]
                    .as_i64()
                    .and_then(|n| i32::try_from(n).ok())
                    .filter(|&n| n > 0)
                    .ok_or_else(|| CoreError::new("request", "页码无效"))?;
                let size = 50;
                let request = GroupMembersRequest {
                    paging: Some(MemberPaging { page, size }),
                    group_id: chat_id.into(),
                    keywords: args["query"].as_str().unwrap_or_default().into(),
                };
                let result: GroupMembersResponse = self
                    .net
                    .protobuf(
                        "v1/group/list-member",
                        &self.token,
                        Method::POST,
                        request.encode_to_vec(),
                    )
                    .await?;
                let count = result.members.len() as i32;
                Ok(json!({"members": result.members,
                    "hasMore": count == size && (result.total <= 0 || i64::from(page.saturating_mul(size)) < result.total)
                }))
            }
            "editGroupMember" => {
                let user_id = required(args, "userId")?;
                if self.user.as_ref().is_some_and(|user| user.id == user_id) {
                    return Err(CoreError::new(
                        "request",
                        "不能对自己的群成员身份执行此操作",
                    ));
                }
                let mut body = json!({"groupId": chat_id, "userId": user_id});
                let path = match args["action"].as_str() {
                    Some("remove") => "v1/group/remove-member",
                    Some("mute") => {
                        let seconds = args["seconds"]
                            .as_i64()
                            .filter(|time| matches!(time, -1 | 0 | 600 | 3600 | 21600 | 43200))
                            .ok_or_else(|| CoreError::new("request", "不支持的禁言时长"))?;
                        body["gag"] = json!(seconds);
                        "v1/group/gag-member"
                    }
                    _ => return Err(CoreError::new("request", "不支持的群成员操作")),
                };
                self.net.json(path, &self.token, body).await?;
                Ok(json!({}))
            }
            "getChatBoard" => {
                let chat_type = args["chatType"]
                    .as_i64()
                    .filter(|n| (1..=3).contains(n))
                    .ok_or_else(|| CoreError::new("request", "聊天对象类别无效"))?
                    as i32;
                let request = BoardRequest {
                    id: chat_id.into(),
                    chat_type,
                };
                let result: BoardResponse = self
                    .net
                    .protobuf(
                        "v1/bot/board",
                        &self.token,
                        Method::POST,
                        request.encode_to_vec(),
                    )
                    .await?;
                let boards: Vec<_> = result
                    .data
                    .into_iter()
                    .filter(|board| !board.content.trim().is_empty())
                    .collect();
                let first = boards.first().cloned();
                Ok(json!({"boards": boards, "board": first}))
            }
            "setChatMuted" => {
                self.net
                    .json(
                        "v1/friend/no-notify",
                        &self.token,
                        json!({
                            "chatId": chat_id, "noNotify": i32::from(args["muted"] == true),
                        }),
                    )
                    .await
            }
            _ => Err(CoreError::new("request", "未知的会话操作")),
        }
    }
}

#[cfg(test)]
mod tests {
    use crate::protocol::{Board, BoardResponse};
    use prost::Message;

    #[test]
    fn board_response_decodes_multiple_group_boards() {
        let resp = BoardResponse {
            status: None,
            data: vec![
                Board {
                    bot_id: "b1".into(),
                    content: "公告一".into(),
                    content_type: 1,
                    last_update_timestamp: 100,
                    bot_name: "机器人甲".into(),
                },
                Board {
                    bot_id: "b2".into(),
                    content: "公告二".into(),
                    content_type: 2,
                    last_update_timestamp: 200,
                    bot_name: "机器人乙".into(),
                },
            ],
        };
        let decoded = BoardResponse::decode(resp.encode_to_vec().as_slice()).unwrap();
        assert_eq!(decoded.data.len(), 2);
        assert_eq!(decoded.data[0].bot_name, "机器人甲");
        assert_eq!(decoded.data[1].bot_name, "机器人乙");
    }
}
