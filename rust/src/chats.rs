//! 会话资料、群成员分页和通知开关。
use crate::{
    engine::{Engine, required},
    network::{CoreError, Result},
    protocol::{
        BoardRequest, BoardResponse, ChatUserRequest, ChatUserResponse, GroupInfoRequest,
        GroupInfoResponse, GroupMembersRequest, GroupMembersResponse, MemberPaging,
    },
};
use prost::Message;
use reqwest::Method;
use serde_json::{Value, json};

impl Engine {
    pub async fn chat_command(&self, kind: &str, args: &Value) -> Result<Value> {
        let chat_id = required(args, "chatId")?;
        match kind {
            "getChatUser" => {
                let request = ChatUserRequest { id: chat_id.into() };
                let result: ChatUserResponse = self
                    .net
                    .protobuf(
                        "v1/user/get-user",
                        &self.token,
                        Method::POST,
                        request.encode_to_vec(),
                    )
                    .await?;
                Ok(json!({"user": result.data.ok_or_else(|| CoreError::new(
                    "protocol", "没有收到用户资料，请重试"
                ))?}))
            }
            "getGroupInfo" => {
                let request = GroupInfoRequest {
                    group_id: chat_id.into(),
                };
                let result: GroupInfoResponse = self
                    .net
                    .protobuf(
                        "v1/group/info",
                        &self.token,
                        Method::POST,
                        request.encode_to_vec(),
                    )
                    .await?;
                Ok(json!({"group": result.data.ok_or_else(|| CoreError::new(
                    "protocol", "没有收到群资料，请重试"
                ))?}))
            }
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
                    "hasMore": count == size && (result.total <= 0 || page.saturating_mul(size) < result.total)
                }))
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
                Ok(json!({"board": result.data.filter(|board| !board.content.trim().is_empty())}))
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
