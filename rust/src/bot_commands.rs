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
use std::collections::{HashMap, HashSet};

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
            Some(3) => self.fetch_bot_instructions(id).await?,
            Some(2) => self.list_group_bot_commands(id).await?,
            _ => return Ok(json!({"commands": []})),
        };
        commands.retain(|c| c.id > 0 && !c.name.trim().is_empty() && c.kind > 0);
        Ok(json!({"commands": commands}))
    }

    async fn fetch_bot_instructions(&self, bot_id: &str) -> Result<Vec<BotCommand>> {
        let request = BotRequest { id: bot_id.into() };
        let response: BotResponse = self
            .net
            .protobuf(
                "v1/instruction/list",
                &self.token,
                Method::POST,
                request.encode_to_vec(),
            )
            .await?;
        Ok(response.commands)
    }

    async fn resolve_group_permission(&self, group_id: &str) -> Option<i32> {
        let group = self.read_group_info(group_id).await.ok()?;
        let self_id = self
            .user
            .as_ref()
            .map(|u| u.id.as_str())
            .unwrap_or_default();
        if group.permission_level == 100 || (!self_id.is_empty() && group.owner == self_id) {
            return Some(100);
        }
        if group.permission_level == 2
            || (!self_id.is_empty() && group.admin.iter().any(|a| a == self_id))
        {
            return Some(2);
        }
        Some(group.permission_level)
    }

    async fn list_group_bot_commands(&self, id: &str) -> Result<Vec<BotCommand>> {
        let request = GroupRequest { id: id.into() };
        let bot_list_res: Result<GroupResponse> = self
            .net
            .protobuf(
                "v1/group/bot-list",
                &self.token,
                Method::POST,
                request.encode_to_vec(),
            )
            .await;

        let inst_data = self
            .net
            .json(
                "v1/group/instruction-list",
                &self.token,
                json!({"groupId": id}),
            )
            .await
            .ok();

        let primary_commands = match bot_list_res {
            Ok(resp) => resp.commands,
            Err(err) if inst_data.is_none() => return Err(err),
            Err(_) => Vec::new(),
        };

        let instructions = inst_data
            .as_ref()
            .and_then(|d| d["instructions"].as_array())
            .cloned()
            .unwrap_or_default();

        let auth: HashMap<i64, i64> = instructions
            .iter()
            .filter_map(|v| Some((v["id"].as_i64()?, v["auth"].as_i64()?)))
            .collect();

        let need_perm = auth.values().any(|a| matches!(a, 2 | 3));
        let permission = if need_perm {
            self.resolve_group_permission(id).await
        } else {
            Some(0)
        };

        if !primary_commands.is_empty() {
            // 服务端 v1/group/bot-list 已按成员权限筛选；仅在确认权限且显式受限时过滤，
            // 避免 instruction-list 或群资料临时异常导致指令菜单丢失。
            return Ok(primary_commands
                .into_iter()
                .filter(|c| match (auth.get(&c.id), permission) {
                    (Some(&a), Some(p)) => allowed(a, p),
                    (Some(&1), None) => false,
                    _ => true,
                })
                .collect());
        }

        // 若 v1/group/bot-list 未带回指令明细，按 instruction-list 中允许的指令拉取对应机器人定义。
        let perm = permission.unwrap_or(0);
        let mut allowed_ids: HashMap<i64, String> = HashMap::new();
        let mut bot_ids: Vec<String> = Vec::new();
        let mut seen_bots: HashSet<String> = HashSet::new();
        for item in &instructions {
            let Some(cid) = item["id"].as_i64() else {
                continue;
            };
            let a = item["auth"].as_i64().unwrap_or(0);
            if !allowed(a, perm) {
                continue;
            }
            let bot_name = item["botName"].as_str().unwrap_or_default().to_owned();
            allowed_ids.insert(cid, bot_name);
            if let Some(bid) = item["botId"].as_str().filter(|s| !s.is_empty())
                && seen_bots.insert(bid.to_owned())
            {
                bot_ids.push(bid.to_owned());
            }
        }
        if allowed_ids.is_empty() {
            return Ok(Vec::new());
        }

        let mut merged = Vec::new();
        for bid in bot_ids {
            if let Ok(mut list) = self.fetch_bot_instructions(&bid).await {
                for cmd in &mut list {
                    if let Some(bname) = allowed_ids.get(&cmd.id) {
                        if cmd.bot_name.trim().is_empty() && !bname.is_empty() {
                            cmd.bot_name = bname.clone();
                        }
                        merged.push(cmd.clone());
                    }
                }
            }
        }
        Ok(merged)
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
