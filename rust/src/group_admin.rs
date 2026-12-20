//! 群聊创建、解散、邀请成员、群机器人管理与群标签管理命令。
use crate::{
    engine::{Engine, required},
    network::{CoreError, Result},
    protocol::{Status, StatusResponse},
};
use prost::Message;
use reqwest::Method;
use serde::Serialize;
use serde_json::{Value, json};

#[derive(Clone, PartialEq, Message)]
struct CreateGroupRequest {
    #[prost(string, tag = "2")]
    name: String,
    #[prost(string, tag = "3")]
    introduction: String,
    #[prost(string, tag = "4")]
    avatar_url: String,
}

#[derive(Clone, PartialEq, Message)]
struct CreateGroupResponse {
    #[prost(message, optional, tag = "1")]
    status: Option<Status>,
    #[prost(string, tag = "2")]
    group_id: String,
}

#[derive(Clone, PartialEq, Message)]
struct GroupIdRequest {
    #[prost(string, tag = "2")]
    group_id: String,
}

#[derive(Clone, PartialEq, Message, Serialize)]
#[serde(rename_all = "camelCase")]
struct GroupBotData {
    #[prost(string, tag = "1")]
    bot_id: String,
    #[prost(string, tag = "2")]
    name: String,
    #[prost(string, tag = "4")]
    avatar_url: String,
    #[prost(string, tag = "6")]
    introduction: String,
}

#[derive(Clone, PartialEq, Message)]
struct GroupBotListResponse {
    #[prost(message, optional, tag = "1")]
    status: Option<Status>,
    #[prost(message, repeated, tag = "2")]
    bots: Vec<GroupBotData>,
}

impl Engine {
    pub async fn group_admin_command(&self, kind: &str, args: &Value) -> Result<Value> {
        match kind {
            "createGroup" => {
                let avatar_url = if let Some(path) = args["avatarPath"]
                    .as_str()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                {
                    crate::uploads::upload_photo(&self.net, &self.token, path).await?
                } else {
                    let raw = args["avatarUrl"]
                        .as_str()
                        .map(str::trim)
                        .unwrap_or_default();
                    if raw.is_empty() {
                        "https://chat-img.jwznb.com/defalut-avatars/Nellie%20Bly.png".to_owned()
                    } else {
                        raw.to_owned()
                    }
                };
                let request = CreateGroupRequest {
                    name: required(args, "name")?.into(),
                    introduction: args["introduction"].as_str().unwrap_or_default().into(),
                    avatar_url,
                };
                let response: CreateGroupResponse = self
                    .net
                    .protobuf(
                        "v1/group/create-group",
                        &self.token,
                        Method::POST,
                        request.encode_to_vec(),
                    )
                    .await?;
                Ok(json!({"groupId": response.group_id}))
            }
            "dismissGroup" => {
                let request = GroupIdRequest {
                    group_id: required(args, "groupId")?.into(),
                };
                let _: StatusResponse = self
                    .net
                    .protobuf(
                        "v1/group/dismiss-group",
                        &self.token,
                        Method::POST,
                        request.encode_to_vec(),
                    )
                    .await?;
                Ok(json!({}))
            }
            "inviteToGroup" => {
                let group_id = required(args, "groupId")?;
                let chat_id = required(args, "chatId")?;
                let chat_type = args["chatType"]
                    .as_i64()
                    .filter(|v| matches!(v, 1 | 3))
                    .ok_or_else(|| CoreError::new("request", "邀请对象类别无效"))?;
                self.net
                    .json(
                        "v1/group/invite",
                        &self.token,
                        json!({"groupId": group_id, "chatId": chat_id, "chatType": chat_type}),
                    )
                    .await
            }
            "getGroupBots" => {
                let request = GroupIdRequest {
                    group_id: required(args, "groupId")?.into(),
                };
                let response: GroupBotListResponse = self
                    .net
                    .protobuf(
                        "v1/group/bot-list",
                        &self.token,
                        Method::POST,
                        request.encode_to_vec(),
                    )
                    .await?;
                Ok(json!({"bots": response.bots}))
            }
            "removeGroupBot" => {
                self.net
                    .json(
                        "v1/group/remove-bot",
                        &self.token,
                        json!({
                            "groupId": required(args, "groupId")?,
                            "botId": required(args, "botId")?,
                        }),
                    )
                    .await
            }
            "getGroupTags" => {
                self.net
                    .json(
                        "v1/group-tag/list",
                        &self.token,
                        json!({
                            "groupId": required(args, "groupId")?,
                            "page": args["page"].as_u64().unwrap_or(1).max(1),
                            "size": args["size"].as_u64().unwrap_or(50).clamp(1, 100),
                            "tag": args["query"].as_str().unwrap_or_default(),
                        }),
                    )
                    .await
            }
            "createGroupTag" => {
                self.net
                    .json(
                        "v1/group-tag/create",
                        &self.token,
                        json!({
                            "groupId": required(args, "groupId")?,
                            "tag": required(args, "tag")?,
                            "color": args["color"].as_str().unwrap_or("#2196F3"),
                            "desc": args["desc"].as_str().unwrap_or_default(),
                            "sort": args["sort"].as_i64().unwrap_or(0),
                        }),
                    )
                    .await
            }
            "editGroupTag" => {
                let id = args["id"]
                    .as_i64()
                    .filter(|v| *v > 0)
                    .ok_or_else(|| CoreError::new("request", "标签编号无效"))?;
                self.net
                    .json(
                        "v1/group-tag/edit",
                        &self.token,
                        json!({
                            "id": id,
                            "groupId": required(args, "groupId")?,
                            "tag": required(args, "tag")?,
                            "color": args["color"].as_str().unwrap_or("#2196F3"),
                            "desc": args["desc"].as_str().unwrap_or_default(),
                            "sort": args["sort"].as_i64().unwrap_or(0),
                        }),
                    )
                    .await
            }
            "deleteGroupTag" => {
                let id = args["id"]
                    .as_i64()
                    .filter(|v| *v > 0)
                    .ok_or_else(|| CoreError::new("request", "标签编号无效"))?;
                self.net
                    .json("v1/group-tag/delete", &self.token, json!({"id": id}))
                    .await
            }
            "relateGroupTag" | "unrelateGroupTag" => {
                let tag_id = args["tagGroupId"]
                    .as_i64()
                    .filter(|v| *v > 0)
                    .ok_or_else(|| CoreError::new("request", "标签编号无效"))?;
                let path = if kind == "relateGroupTag" {
                    "v1/group-tag/relate"
                } else {
                    "v1/group-tag/relate-cancel"
                };
                self.net
                    .json(
                        path,
                        &self.token,
                        json!({
                            "userId": required(args, "userId")?,
                            "tagGroupId": tag_id,
                        }),
                    )
                    .await
            }
            "setGroupAutoDelete" => {
                let days = args["autoDeleteMessage"].as_i64().unwrap_or(0);
                if !matches!(days, 0 | 90 | 365 | 730) {
                    return Err(CoreError::new("request", "不支持的自动清理时长"));
                }
                self.net
                    .json(
                        "v1/group/edit-auto-delete-message",
                        &self.token,
                        json!({
                            "groupId": required(args, "groupId")?,
                            "autoDeleteMessage": days,
                        }),
                    )
                    .await
            }
            "setGroupKeyword" => {
                self.net
                    .json(
                        "v1/group/edit-group-keyword",
                        &self.token,
                        json!({
                            "groupId": required(args, "groupId")?,
                            "keyword": args["keyword"].as_str().unwrap_or_default(),
                        }),
                    )
                    .await
            }
            "setGroupStopUpload" => {
                let stop = if args["stop"] == true { 1 } else { 0 };
                self.net
                    .json(
                        "v1/group/edit-stop-member-upload-group-file",
                        &self.token,
                        json!({
                            "groupId": required(args, "groupId")?,
                            "stopMemberUploadGroupFile": stop,
                        }),
                    )
                    .await
            }
            "setGroupRecommend" => {
                let hide = if args["recommend"] == true { 0 } else { 1 };
                self.net
                    .json(
                        "v1/group/switch",
                        &self.token,
                        json!({
                            "groupId": required(args, "groupId")?,
                            "hide": hide,
                        }),
                    )
                    .await
            }
            "setGroupShopEntry" => {
                let entry_position = args["entryPosition"].as_i64().unwrap_or(0);
                if !matches!(entry_position, 0..=2) {
                    return Err(CoreError::new("request", "商城入口位置无效"));
                }
                self.net
                    .json(
                        "v1/group/edit-shop-entry",
                        &self.token,
                        json!({
                            "groupId": required(args, "groupId")?,
                            "entryPosition": entry_position,
                        }),
                    )
                    .await
            }
            "getGroupCategories" => {
                self.net
                    .json_with_method("v1/group/category", &self.token, Method::GET, Value::Null)
                    .await
            }
            _ => Err(CoreError::new("request", "未知的群管理操作")),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn group_admin_protobuf_tags_match_protocol() {
        let create = CreateGroupRequest {
            name: "测试群".into(),
            introduction: "简介".into(),
            avatar_url: String::new(),
        };
        let bytes = create.encode_to_vec();
        let decoded = CreateGroupRequest::decode(bytes.as_slice()).unwrap();
        assert_eq!(decoded.name, "测试群");
        assert_eq!(decoded.introduction, "简介");

        let bot = GroupBotData {
            bot_id: "b1".into(),
            name: "助手".into(),
            avatar_url: "https://example.com/a.png".into(),
            introduction: "说明".into(),
        };
        let resp = GroupBotListResponse {
            status: None,
            bots: vec![bot],
        };
        let decoded_resp = GroupBotListResponse::decode(resp.encode_to_vec().as_slice()).unwrap();
        assert_eq!(decoded_resp.bots.len(), 1);
        assert_eq!(decoded_resp.bots[0].bot_id, "b1");
    }
}
