//! 云湖私聊和群聊的机器人指令，以及群指令的可见权限。
use crate::{
    engine::{Engine, required},
    network::{CoreError, Result},
    protocol::Status,
};
use prost::Message;
use reqwest::Method;
use serde::Serialize;
use serde_json::{Value, json};
use std::collections::HashMap;

#[derive(Clone, PartialEq, Message)]
struct GroupRequest {
    #[prost(string, tag = "2")]
    id: String,
}
#[derive(Clone, PartialEq, Message)]
struct BotRequest {
    #[prost(string, tag = "3")]
    id: String,
}
#[derive(Clone, PartialEq, Message)]
struct GroupResponse {
    #[prost(message, optional, tag = "1")]
    status: Option<Status>,
    #[prost(message, repeated, tag = "3")]
    commands: Vec<BotCommand>,
}
#[derive(Clone, PartialEq, Message)]
struct BotResponse {
    #[prost(message, optional, tag = "1")]
    status: Option<Status>,
    #[prost(message, repeated, tag = "2")]
    commands: Vec<BotCommand>,
}
#[derive(Clone, PartialEq, Message, Serialize)]
#[serde(rename_all = "camelCase")]
struct BotCommand {
    #[prost(int64, tag = "1")]
    id: i64,
    #[prost(string, tag = "3")]
    name: String,
    #[prost(string, tag = "4")]
    description: String,
    #[prost(int32, tag = "5")]
    kind: i32,
    #[prost(string, tag = "6")]
    hint: String,
    #[prost(string, tag = "7")]
    default_text: String,
    #[prost(string, tag = "10")]
    form: String,
    #[prost(string, tag = "11")]
    bot_name: String,
}

fn allowed(auth: i64, permission: i32) -> bool {
    match auth {
        0 => true,
        2 => permission == 100,
        3 => matches!(permission, 2 | 100),
        _ => false,
    }
}

impl Engine {
    pub async fn list_bot_commands(&self, args: &Value) -> Result<Value> {
        let id = required(args, "chatId")?;
        let mut commands = match args["chatType"].as_i64() {
            Some(3) => {
                let request = BotRequest { id: id.into() };
                let response: BotResponse = self
                    .net
                    .protobuf(
                        "v1/instruction/list",
                        &self.token,
                        Method::POST,
                        request.encode_to_vec(),
                    )
                    .await?;
                response.commands
            }
            Some(2) => self.list_group_bot_commands(id).await?,
            _ => return Ok(json!({"commands": []})),
        };
        commands.retain(|c| c.id > 0 && !c.name.trim().is_empty() && matches!(c.kind, 1 | 2 | 5));
        Ok(json!({"commands": commands}))
    }

    async fn list_group_bot_commands(&self, id: &str) -> Result<Vec<BotCommand>> {
        let request = GroupRequest { id: id.into() };
        let response: GroupResponse = self
            .net
            .protobuf(
                "v1/group/bot-list",
                &self.token,
                Method::POST,
                request.encode_to_vec(),
            )
            .await?;
        if response.commands.is_empty() {
            return Ok(Vec::new());
        }
        let data = self
            .net
            .json(
                "v1/group/instruction-list",
                &self.token,
                json!({"groupId": id}),
            )
            .await?;
        let auth: HashMap<_, _> = data["instructions"]
            .as_array()
            .into_iter()
            .flatten()
            .filter_map(|v| Some((v["id"].as_i64()?, v["auth"].as_i64()?)))
            .collect();
        let permission = if auth.values().any(|a| matches!(a, 2 | 3)) {
            self.read_group_info(id).await?.permission_level
        } else {
            0
        };
        Ok(response
            .commands
            .into_iter()
            .filter(|c| auth.get(&c.id).is_some_and(|&a| allowed(a, permission)))
            .collect())
    }
}

/// 旧式指令表单使用消息类型 5，不走 A2UI 交互上报接口。
pub fn form_payload(args: &Value) -> Result<String> {
    let form = args["commandForm"]
        .as_object()
        .filter(|v| !v.is_empty() && v.len() <= 32)
        .map(|v| Value::Object(v.clone()).to_string())
        .filter(|v| v.len() <= 65536)
        .ok_or_else(|| CoreError::new("request", "无法发送这些表单内容"))?;
    Ok(form)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn group_instruction_visibility() {
        assert!(allowed(0, 0));
        assert!(!allowed(1, 100));
        assert!(!allowed(2, 2));
        assert!(allowed(2, 100));
        assert!(allowed(3, 2));
        assert!(!allowed(3, 0));
    }
}
