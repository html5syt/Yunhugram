//! 本人资料与机器人列表；资料字段按接口边界更新。
use crate::{
    engine::{Engine, required},
    network::{CoreError, Result},
    profile_photo::upload_photo,
    protocol::{
        EditAvatarRequest, EditNicknameRequest, ProfileUserRequest, ProfileUserResponse,
        StatusResponse,
    },
};
use prost::Message;
use reqwest::Method;
use serde_json::{Value, json};

impl Engine {
    pub async fn profile_command(&mut self, kind: &str, args: &Value) -> Result<Value> {
        match kind {
            "getProfile" => {
                let id = self.user.as_ref().unwrap().id.clone();
                let stats = self.net.protobuf::<ProfileUserResponse>(
                    "v1/user/get-user",
                    &self.token,
                    Method::POST,
                    ProfileUserRequest { id }.encode_to_vec(),
                );
                let (details, stats) = tokio::join!(self.profile_details(), stats);
                let stats = match stats {
                    Ok(response) => response.data,
                    Err(e) if e.kind == "sessionExpired" => return Err(e),
                    Err(_) => None,
                };
                Ok(json!({"details": details?, "stats": stats}))
            }
            "saveProfile" => self.save_profile(args).await,
            "setProfilePhone" => self.set_profile_phone(args).await,
            "setProfilePhoto" => {
                let url = upload_photo(&self.net, &self.token, required(args, "path")?).await?;
                self.net
                    .protobuf::<StatusResponse>(
                        "v1/user/edit-avatar",
                        &self.token,
                        Method::POST,
                        EditAvatarRequest { url: url.clone() }.encode_to_vec(),
                    )
                    .await?;
                let user = self.user.as_mut().unwrap();
                user.avatar_url = url;
                Ok(json!({"user": user}))
            }
            "getOwnedBots" => {
                let data = self
                    .net
                    .json("v1/bot/bot-group-list", &self.token, json!({}))
                    .await?;
                // 管理凭据只存在于请求结果中，不传给界面。
                let bots: Vec<_> = data["list"]["bots"].as_array().into_iter().flatten()
                    .filter(|bot| bot["botId"].as_str().is_some_and(|id| !id.is_empty()))
                    .map(|bot| json!({
                        "id": bot["botId"], "name": bot["nickname"], "avatarUrl": bot["avatarUrl"],
                        "introduction": bot["introduction"], "private": bot["private"].as_i64().map(|value| value == 1),
                    })).collect();
                Ok(json!({"bots": bots}))
            }
            "editOwnedBot" => {
                let id = required(args, "id")?;
                let name = required(args, "name")?.trim();
                if name.is_empty() {
                    return Err(CoreError::new("request", "请输入机器人名称"));
                }
                let private = args["private"]
                    .as_bool()
                    .ok_or_else(|| CoreError::new("request", "请选择机器人使用范围"))?;
                self.net
                    .json(
                        "v1/bot/web-edit-bot",
                        &self.token,
                        json!({
                            "botId": id,
                            "nickname": name,
                            "introduction": args["introduction"].as_str().unwrap_or_default(),
                            "avatarUrl": args["avatarUrl"].as_str().unwrap_or_default(),
                            "private": u8::from(private),
                        }),
                    )
                    .await?;
                Ok(json!({}))
            }
            _ => unreachable!(),
        }
    }

    async fn set_profile_phone(&mut self, args: &Value) -> Result<Value> {
        let phone = required(args, "phone")?;
        let captcha = required(args, "captcha")?;
        let user = self.user.as_mut().unwrap();
        let path = if user.phone.is_empty() {
            "v1/user/bing-phone"
        } else {
            "v1/user/change-phone-check"
        };
        self.net
            .json(
                path,
                &self.token,
                json!({"phone": phone, "captcha": captcha}),
            )
            .await?;
        user.phone = phone.to_owned();
        Ok(json!({"user": user}))
    }

    async fn profile_details(&self) -> Result<Value> {
        let result = self
            .net
            .json("v1/user/get-user-data", &self.token, json!({}))
            .await?;
        match &result["data"] {
            Value::Object(_) => Ok(result["data"].clone()),
            Value::Null => Ok(json!({})),
            _ => Err(CoreError::new("protocol", "无法读取个人资料")),
        }
    }

    async fn save_profile(&mut self, args: &Value) -> Result<Value> {
        if let Some(name) = args.get("name") {
            let name = name
                .as_str()
                .map(str::trim)
                .filter(|s| !s.is_empty())
                .ok_or_else(|| CoreError::new("request", "请输入昵称"))?;
            self.net
                .protobuf::<StatusResponse>(
                    "v1/user/edit-nickname",
                    &self.token,
                    Method::POST,
                    EditNicknameRequest {
                        name: name.to_owned(),
                    }
                    .encode_to_vec(),
                )
                .await?;
            let user = self.user.as_mut().unwrap();
            user.name = name.to_owned();
            return Ok(json!({"user": user}));
        }
        // 服务端使用整份资料，先读取现值，避免清空地区、性别等未编辑字段。
        let current = self.profile_details().await?;
        let body = profile_patch(&current, args);
        self.net
            .json("v1/user/save-user-data", &self.token, body.clone())
            .await?;
        Ok(json!({"details": body}))
    }
}

fn profile_patch(current: &Value, args: &Value) -> Value {
    json!({
        "introduction": args["introduction"].as_str().or(current["introduction"].as_str()).unwrap_or_default(),
        "gender": current["gender"].as_i64().unwrap_or_default(),
        "birthday": args["birthday"].as_i64().or(current["birthday"].as_i64()).unwrap_or_default(),
        "province": current["province"].as_str().unwrap_or_default(),
        "city": current["city"].as_str().unwrap_or_default(),
        "district": current["district"].as_str().unwrap_or_default(),
        "locationCode": current["locationCode"].as_str().unwrap_or_default(),
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn birthday_edit_keeps_other_values() {
        let current =
            json!({"gender": 3, "province": "北京市", "introduction": "你好", "birthday": 1000});
        let edited = profile_patch(&current, &json!({"birthday": 0}));
        assert_eq!(edited["birthday"], 0);
        for key in ["gender", "province", "introduction"] {
            assert_eq!(edited[key], current[key]);
        }
    }
}
