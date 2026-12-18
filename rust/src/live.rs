//! 云湖音视频通话（LiveKit）接口与本地 RTMP 推流服务命令路由。
use crate::{
    engine::{Engine, required},
    network::{CoreError, Result},
};
use serde_json::{Value, json};

pub const LIVEKIT_WSS_URL: &str = "wss://livekit.jwznb.com";

impl Engine {
    pub fn is_live_command(kind: &str) -> bool {
        matches!(
            kind,
            "getGroupLiveRooms"
                | "joinLiveRoom"
                | "createOrInviteLiveRoom"
                | "getLiveRoomInfo"
                | "editLiveRoomTitle"
                | "hangUpLiveRoom"
                | "closeLiveRoom"
                | "cancelLiveCall"
                | "refuseLiveCall"
                | "getCallingLive"
                | "getLiveStreamInfo"
                | "rtmpRegisterRoom"
                | "rtmpUnregisterRoom"
                | "rtmpConfigure"
                | "rtmpStartServer"
                | "rtmpStopServer"
                | "rtmpGetStatus"
                | "rtmpReadLatestFrame"
        )
    }

    pub async fn live_command(&mut self, kind: &str, args: &Value) -> Result<Value> {
        self.rtmp.set_generation(self.generation);
        match kind {
            "getGroupLiveRooms" => {
                let group_id = required(args, "chatId")?;
                self.net
                    .json("v1/group/live-room", &self.token, json!({"groupId": group_id}))
                    .await
            }
            "joinLiveRoom" => {
                let room_id = required(args, "roomId")?;
                let chat_id = required(args, "chatId")?;
                let data = self
                    .net
                    .json(
                        "v1/live/add",
                        &self.token,
                        json!({"roomId": room_id, "chatId": chat_id}),
                    )
                    .await?;
                Ok(json!({
                    "roomId": room_id,
                    "chatId": chat_id,
                    "joinToken": data["joinToken"].as_str().unwrap_or_default(),
                    "serverUrl": LIVEKIT_WSS_URL,
                }))
            }
            "createOrInviteLiveRoom" => {
                let chat_id = required(args, "chatId")?;
                let chat_type = args["chatType"].as_i64().unwrap_or(2);
                let title = args["title"].as_str().unwrap_or("").trim();
                let room_id = args["roomId"].as_str().unwrap_or("").trim();
                let user_ids: Vec<String> = args["userIds"]
                    .as_array()
                    .map(|arr| {
                        arr.iter()
                            .filter_map(|v| v.as_str().map(str::to_owned))
                            .collect()
                    })
                    .unwrap_or_default();

                let mut body = json!({
                    "chatId": chat_id,
                    "chatType": chat_type,
                    "userIds": user_ids,
                });
                if !title.is_empty() {
                    body["title"] = json!(title);
                }
                if !room_id.is_empty() {
                    body["roomId"] = json!(room_id);
                }

                let res = match self.net.json("v1/live/invite", &self.token, body).await {
                    Ok(v) => v,
                    Err(_) if !room_id.is_empty() => json!({"roomId": room_id}),
                    Err(e) => {
                        if user_ids.is_empty() {
                            self.net
                                .json(
                                    "v1/live/add",
                                    &self.token,
                                    json!({"roomId": room_id, "chatId": chat_id, "title": title}),
                                )
                                .await
                                .map_err(|_| e)?
                        } else {
                            return Err(e);
                        }
                    }
                };
                let resolved_room = res["roomId"]
                    .as_str()
                    .filter(|s| !s.is_empty())
                    .or_else(|| res["room"]["roomId"].as_str().filter(|s| !s.is_empty()))
                    .unwrap_or(room_id)
                    .to_owned();
                let mut token = res["joinToken"].as_str().unwrap_or_default().to_owned();
                if token.is_empty() && !resolved_room.is_empty() {
                    if let Ok(add) = self
                        .net
                        .json(
                            "v1/live/add",
                            &self.token,
                            json!({"roomId": resolved_room, "chatId": chat_id}),
                        )
                        .await
                    {
                        token = add["joinToken"].as_str().unwrap_or_default().to_owned();
                    }
                }
                Ok(json!({
                    "roomId": resolved_room,
                    "chatId": chat_id,
                    "joinToken": token,
                    "serverUrl": LIVEKIT_WSS_URL,
                }))
            }
            "getLiveRoomInfo" => {
                let room_id = required(args, "roomId")?;
                self.net
                    .json("v1/live/room-info", &self.token, json!({"roomId": room_id}))
                    .await
            }
            "editLiveRoomTitle" => {
                let room_id = required(args, "roomId")?;
                let title = required(args, "title")?;
                self.net
                    .json(
                        "v1/live/title-edit",
                        &self.token,
                        json!({"roomId": room_id, "title": title}),
                    )
                    .await
            }
            "hangUpLiveRoom" => {
                let room_id = required(args, "roomId")?;
                self.net
                    .json("v1/live/hang_up", &self.token, json!({"roomId": room_id}))
                    .await
            }
            "closeLiveRoom" => {
                let room_id = required(args, "roomId")?;
                self.net
                    .json("v1/live/close", &self.token, json!({"roomId": room_id}))
                    .await
            }
            "cancelLiveCall" => {
                let room_id = required(args, "roomId")?;
                self.net
                    .json("v1/live/cancel", &self.token, json!({"roomId": room_id}))
                    .await
            }
            "refuseLiveCall" => {
                let room_id = required(args, "roomId")?;
                self.net
                    .json("v1/live/refuse", &self.token, json!({"roomId": room_id}))
                    .await
            }
            "getCallingLive" => {
                self.net
                    .json("v1/live/get-calling", &self.token, json!({}))
                    .await
            }
            "getLiveStreamInfo" => {
                let room_id = required(args, "roomId")?;
                self.net
                    .json("v1/live/stream-info", &self.token, json!({"roomId": room_id}))
                    .await
            }
            "rtmpRegisterRoom" => {
                let chat_id = required(args, "chatId")?;
                let room_id = args["roomId"].as_str().unwrap_or("");
                let key = args["streamKey"].as_str();
                Ok(self.rtmp.register_room(chat_id, room_id, key))
            }
            "rtmpUnregisterRoom" => {
                let chat_id = required(args, "chatId")?;
                Ok(self.rtmp.unregister_room(chat_id))
            }
            "rtmpConfigure" => {
                let bind_ip = args["bindIp"].as_str();
                let port = args["port"].as_u64().map(|p| p.min(65535) as u16);
                let bitrate = args["bitrateKbps"].as_u64().map(|b| b as u32);
                let chat_id = args["chatId"].as_str();
                let stream_key = args["streamKey"].as_str();
                let regen = args["regenerateKey"].as_bool().unwrap_or(false);
                self.rtmp
                    .configure(bind_ip, port, bitrate, chat_id, stream_key, regen)
                    .await
                    .map_err(|msg| CoreError::new("rtmp", msg))
            }
            "rtmpStartServer" => self
                .rtmp
                .start()
                .await
                .map_err(|msg| CoreError::new("rtmp", msg)),
            "rtmpStopServer" => Ok(self.rtmp.stop()),
            "rtmpGetStatus" => Ok(self.rtmp.status(args["chatId"].as_str())),
            "rtmpReadLatestFrame" => {
                let chat_id = required(args, "chatId")?;
                Ok(self.rtmp.read_latest_frame(chat_id))
            }
            _ => Err(CoreError::new("request", "未知的通话命令")),
        }
    }
}
