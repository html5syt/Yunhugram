//! 群资料与好友备注；覆盖类接口保留本次未修改的现有字段。
use crate::{
    engine::{Engine, required},
    network::{CoreError, Result},
    protocol::{EditGroupRequest, GroupInfo, StatusResponse},
};
use prost::Message;
use reqwest::Method;
use serde_json::{Value, json};

impl Engine {
    pub async fn chat_settings_command(&self, kind: &str, args: &Value) -> Result<Value> {
        let id = required(args, "chatId")?;
        let changes = &args["changes"];
        match kind {
            "editGroupSettings" => {
                let group = self.read_group_info(id).await?;
                if group.group_id != id || group.name.is_empty() {
                    return Err(CoreError::new(
                        "protocol",
                        "未读取到完整的群资料，暂不能保存",
                    ));
                }
                if !matches!(group.permission_level, 2 | 100) {
                    return Err(CoreError::new(
                        "permission",
                        "只有群主和管理员可以编辑群资料",
                    ));
                }
                let uploaded_avatar = if let Some(path) = changes["avatarPath"]
                    .as_str()
                    .map(str::trim)
                    .filter(|s| !s.is_empty())
                {
                    Some(crate::uploads::upload_photo(&self.net, &self.token, path).await?)
                } else {
                    None
                };
                let mut merged_changes = changes.clone();
                if let (Some(url), Some(obj)) = (uploaded_avatar, merged_changes.as_object_mut()) {
                    obj.insert("avatarUrl".into(), json!(url));
                }
                let request = group_edit(group, &merged_changes)?;
                self.net
                    .protobuf::<StatusResponse>(
                        "v1/group/edit-group",
                        &self.token,
                        Method::POST,
                        request.encode_to_vec(),
                    )
                    .await?;
            }
            "setGroupPermission" => {
                let (path, body, owner_only) = group_permission(id, args)?;
                let group = self.read_group_info(id).await?;
                if group.group_id != id
                    || !(group.permission_level == 100
                        || (!owner_only && group.permission_level == 2))
                {
                    return Err(CoreError::new("request", "你没有权限更改此设置"));
                }
                self.net.json(path, &self.token, body).await?;
            }
            "editGroupNickname" => {
                let nickname = args["nickname"].as_str().ok_or_else(invalid_change)?;
                self.net
                    .set_group_nickname(&self.token, json!({"groupId": id, "nickname": nickname}))
                    .await?;
            }
            "editChatRemark" => {
                if self.user.as_ref().is_some_and(|user| user.id == id) {
                    return Err(CoreError::new("request", "不能为自己设置好友备注"));
                }
                let remark = self
                    .read_chat_user(id)
                    .await?
                    .remark_info
                    .unwrap_or_default();
                let body = json!({
                    "friendId": id,
                    "name": changed_text(changes, "name", remark.remark_name)?,
                    "phone": changed_text(changes, "phone", remark.phone)?,
                    "others": if remark.extra_remark.is_empty() { "[]" } else { &remark.extra_remark },
                });
                self.net
                    .json("v1/user/save-user-remarks", &self.token, body)
                    .await?;
            }
            _ => return Err(invalid_change()),
        }
        Ok(json!({}))
    }
}

fn group_permission(id: &str, args: &Value) -> Result<(&'static str, Value, bool)> {
    let value = &args["value"];
    match args["setting"].as_str() {
        Some("limitedMsgType") => {
            let mut types = std::collections::BTreeSet::new();
            for kind in value.as_array().ok_or_else(invalid_change)? {
                let kind = kind.as_i64().filter(|kind| (1..=255).contains(kind));
                types.insert(kind.ok_or_else(invalid_change)?);
            }
            let types = types
                .into_iter()
                .map(|kind| kind.to_string())
                .collect::<Vec<_>>()
                .join(",");
            Ok((
                "v1/group/msg-type-limit",
                json!({"groupId": id, "type": types}),
                false,
            ))
        }
        Some("denyMembersUploadToGroupDisk") => {
            let deny = value.as_bool().ok_or_else(invalid_change)?;
            Ok((
                "v1/group/edit-stop-member-upload-group-file",
                json!({
                    "groupId": id, "stopMemberUploadGroupFile": i32::from(deny),
                }),
                true,
            ))
        }
        Some("autoDeleteMessage") => {
            let days = value
                .as_i64()
                .filter(|days| matches!(days, 0 | 90 | 365 | 730));
            Ok((
                "v1/group/edit-auto-delete-message",
                json!({
                    "groupId": id, "autoDeleteMessage": days.ok_or_else(invalid_change)?,
                }),
                true,
            ))
        }
        _ => Err(invalid_change()),
    }
}

fn invalid_change() -> CoreError {
    CoreError::new("request", "会话设置内容无效")
}

fn changed_text(changes: &Value, key: &str, current: String) -> Result<String> {
    match changes.get(key) {
        None => Ok(current),
        Some(value) => value.as_str().map(str::to_owned).ok_or_else(invalid_change),
    }
}

fn changed_flag(changes: &Value, key: &str, current: bool) -> Result<bool> {
    match changes.get(key) {
        None => Ok(current),
        Some(value) => value.as_bool().ok_or_else(invalid_change),
    }
}

fn group_edit(group: GroupInfo, changes: &Value) -> Result<EditGroupRequest> {
    let name = changed_text(changes, "name", group.name)?;
    if name.trim().is_empty() {
        return Err(invalid_change());
    }
    Ok(EditGroupRequest {
        group_id: group.group_id,
        name,
        introduction: changed_text(changes, "introduction", group.introduction)?,
        avatar_url: changed_text(changes, "avatarUrl", group.avatar_url)?,
        direct_join: changed_flag(changes, "directJoin", group.direct_join)?,
        history_msg: changed_flag(changes, "historyMsg", group.history_msg)?,
        category_name: changed_text(changes, "categoryName", group.category_name)?,
        category_id: match changes.get("categoryId") {
            None => group.category_id,
            Some(v) => v.as_u64().ok_or_else(invalid_change)?,
        },
        private: changed_flag(changes, "private", group.private)?,
        hide_group_members: changed_flag(changes, "hideGroupMembers", group.hide_group_members)?,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn group_permissions_match_server_values() {
        let (_, body, owner_only) = group_permission(
            "123",
            &json!({
                "setting": "limitedMsgType", "value": [11, 2, 11],
            }),
        )
        .unwrap();
        assert!(!owner_only);
        assert_eq!(body["type"], "2,11");
        assert!(
            group_permission(
                "123",
                &json!({
                    "setting": "autoDeleteMessage", "value": 1,
                })
            )
            .is_err()
        );
    }

    #[test]
    fn group_overwrite_preserves_unedited_settings() {
        let original = GroupInfo {
            group_id: "123".into(),
            name: "群组".into(),
            introduction: "简介".into(),
            avatar_url: "avatar".into(),
            category_name: "分类".into(),
            category_id: 42,
            private: true,
            direct_join: true,
            history_msg: true,
            hide_group_members: true,
            ..Default::default()
        };
        let edited = group_edit(original, &json!({"name": "新名称", "private": false})).unwrap();
        assert_eq!(edited.name, "新名称");
        assert!(!edited.private);
        assert_eq!(
            (edited.avatar_url.as_str(), edited.category_id),
            ("avatar", 42)
        );
        assert_eq!(edited.introduction, "简介");
        assert!(edited.direct_join && edited.history_msg && edited.hide_group_members);
    }
}
