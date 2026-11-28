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
            "getMessages" | "sendMessage" => self.message_command(kind, args).await,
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
            "getConversations" | "getContacts" => {
                let contacts = kind == "getContacts";
                let key = if contacts { "contacts" } else { "chats" };
                let mut hash = if args["force"] == true
                    || (!contacts && self.conversation_full_refresh)
                {
                    String::new()
                } else {
                    self.cache.hash(key)
                };
                let (data, md5) = if contacts {
                    let response: ContactResponse = self
                        .net
                        .protobuf(
                            "v1/friend/address-book-list",
                            &self.token,
                            Method::POST,
                            list_body(&hash),
                        )
                        .await?;
                    (json!(response.data), response.md5)
                } else {
                    let response = match self.fetch_conversations(&hash).await {
                        Err(e) if !hash.is_empty()
                            && e.kind == "api"
                            && e.message == "请求参数错误" =>
                        {
                            // 服务端可能拒绝自己返回的摘要；当前会话随后直接全量刷新。
                            hash.clear();
                            let response = self.fetch_conversations(&hash).await?;
                            self.conversation_full_refresh = true;
                            response
                        }
                        result => result?,
                    };
                    (json!(response.data), response.md5)
                };
                let data = self.cache.merge(key, &hash, md5, data);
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

    async fn fetch_conversations(&self, hash: &str) -> Result<ConversationResponse> {
        self.net
            .protobuf(
                "v1/conversation/list",
                &self.token,
                Method::POST,
                list_body(hash),
            )
            .await
    }
}

fn list_body(hash: &str) -> Vec<u8> {
    ListRequest {
        md5: Some(hash.to_owned()),
    }
    .encode_to_vec()
}
