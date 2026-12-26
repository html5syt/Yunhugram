//! 云湖音视频通话（LiveKit）接口与本地 RTMP 推流服务命令路由。
use crate::{
    engine::{Engine, required},
    media::rtmp_pipeline::media_capabilities_json,
    network::{CoreError, Result},
    protocol::{MessageContent, SendMessage, StatusResponse},
    rtmp_server::RtmpConfigureArgs,
};
use prost::Message;
use reqwest::Method;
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
                | "callRecordStart"
                | "callRecordSyncRoom"
                | "callRecordSaveAvatar"
                | "callRecordEvent"
                | "callRecordPushAudio"
                | "callRecordPushVideo"
                | "callRecordCloseTrack"
                | "callRecordStop"
                | "callRecordFetchAvatar"
                | "callRecordInspect"
                | "callRecordMerge"
                | "callRecordMergeStart"
                | "callRecordMergeStatus"
                | "callRecordMergePause"
                | "callRecordMergeResume"
                | "callRecordMergeCancel"
                | "getMediaCapabilities"
        )
    }

    pub async fn live_command(&mut self, kind: &str, args: &Value) -> Result<Value> {
        self.rtmp.set_generation(self.generation);
        match kind {
            "getGroupLiveRooms" => {
                let group_id = required(args, "chatId")?;
                self.net
                    .json(
                        "v1/group/live-room",
                        &self.token,
                        json!({"groupId": group_id}),
                    )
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
                let chat_id = required(args, "chatId")?.to_owned();
                let chat_type = args["chatType"].as_i64().unwrap_or(2) as i32;
                let title = args["title"].as_str().unwrap_or("").trim().to_owned();
                let existing_room = args["roomId"].as_str().unwrap_or("").trim().to_owned();
                let user_ids: Vec<String> = args["userIds"]
                    .as_array()
                    .map(|arr| {
                        arr.iter()
                            .filter_map(|v| v.as_str().map(str::trim))
                            .filter(|s| !s.is_empty())
                            .map(str::to_owned)
                            .collect()
                    })
                    .unwrap_or_default();

                // 云湖协议规则：新建音视频房间通过发送 content_type = 13 的通话消息创建，msg_id 即为 roomId；
                // 对已有房间邀请成员使用 v1/live/invite（userIds 为逗号分隔字符串）。
                let resolved_room = if !existing_room.is_empty() {
                    existing_room
                } else {
                    let msg_id = uuid::Uuid::new_v4().simple().to_string();
                    let room_label = if title.is_empty() {
                        "语音通话".to_owned()
                    } else {
                        title.clone()
                    };
                    let request = SendMessage {
                        msg_id: msg_id.clone(),
                        chat_id: chat_id.clone(),
                        chat_type,
                        content: Some(MessageContent {
                            room_name: room_label,
                            call_status_text: "等待接通".to_owned(),
                            ..Default::default()
                        }),
                        content_type: 13,
                        command_id: 0,
                        parent_id: String::new(),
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
                    if !title.is_empty() {
                        let _ = self
                            .net
                            .json(
                                "v1/live/title-edit",
                                &self.token,
                                json!({"roomId": msg_id, "title": title}),
                            )
                            .await;
                    }
                    msg_id
                };

                if !user_ids.is_empty() && !resolved_room.is_empty() {
                    let _ = self
                        .net
                        .json(
                            "v1/live/invite",
                            &self.token,
                            json!({
                                "roomId": resolved_room,
                                "userIds": user_ids.join(","),
                            }),
                        )
                        .await;
                }

                let add = self
                    .net
                    .json(
                        "v1/live/add",
                        &self.token,
                        json!({"roomId": resolved_room, "chatId": chat_id}),
                    )
                    .await?;
                let token = add["joinToken"].as_str().unwrap_or_default().to_owned();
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
                    .json(
                        "v1/live/stream-info",
                        &self.token,
                        json!({"roomId": room_id}),
                    )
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
                let opts = RtmpConfigureArgs {
                    bind_ip: args["bindIp"].as_str(),
                    port: args["port"].as_u64().map(|p| p.min(65535) as u16),
                    bitrate_kbps: args["bitrateKbps"].as_u64().map(|b| b as u32),
                    chat_id: args["chatId"].as_str(),
                    stream_key: args["streamKey"].as_str(),
                    regenerate_key: args["regenerateKey"].as_bool().unwrap_or(false),
                    hwaccel: args["hwaccel"].as_str(),
                    threads: args["decodeThreads"].as_u64().map(|v| v.min(16) as u8),
                    low_latency: args["lowLatency"].as_bool(),
                    buffer_ms: args["bufferMs"].as_u64().map(|v| v.min(1000) as u32),
                    max_fps: args["maxFps"].as_u64().map(|v| v.min(60) as u8),
                    scale_preset: args["scalePreset"].as_str(),
                    local_audio_mute: args["localAudioMute"].as_bool(),
                };
                self.rtmp
                    .configure(opts)
                    .await
                    .map_err(|msg| CoreError::new("rtmp", msg))
            }
            "getMediaCapabilities" => Ok(media_capabilities_json()),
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
            "callRecordStart" => {
                let path = required(args, "path")?;
                let title = args["title"].as_str().unwrap_or("");
                let record_video = args["recordVideo"] == true;
                let landscape = args["landscape"].as_bool().unwrap_or(true);
                self.recorder
                    .start_session(path, title, record_video, landscape)
                    .map_err(|msg| CoreError::new("recording", msg))
            }
            "callRecordSyncRoom" => self
                .recorder
                .sync_room(args)
                .map_err(|msg| CoreError::new("recording", msg)),
            "callRecordSaveAvatar" => self
                .recorder
                .save_avatar(args)
                .map_err(|msg| CoreError::new("recording", msg)),
            "callRecordEvent" => self
                .recorder
                .record_event(args)
                .map_err(|msg| CoreError::new("recording", msg)),
            "callRecordPushAudio" => self
                .recorder
                .push_track_audio(args)
                .map_err(|msg| CoreError::new("recording", msg)),
            "callRecordPushVideo" => self
                .recorder
                .push_track_video(args)
                .map_err(|msg| CoreError::new("recording", msg)),
            "callRecordOpenNativeVideoTrack" => self
                .recorder
                .open_native_video_track(args)
                .map_err(|msg| CoreError::new("recording", msg)),
            "callRecordCloseNativeVideoTrack" => self
                .recorder
                .close_native_video_track(args)
                .map_err(|msg| CoreError::new("recording", msg)),
            "callRecordCloseTrack" => {
                let tid = required(args, "trackId")?;
                let kind = args["kind"].as_str().unwrap_or("");
                self.recorder
                    .close_track(tid, kind)
                    .map_err(|msg| CoreError::new("recording", msg))
            }
            "callRecordStop" => self
                .recorder
                .stop_session()
                .map_err(|msg| CoreError::new("recording", msg)),
            "callRecordFetchAvatar" => {
                let uid = required(args, "userId")?;
                let url = required(args, "avatarUrl")?;
                let name = args["name"].as_str().unwrap_or("");
                if self.recorder.has_cached_jpeg_avatar(uid) {
                    return Ok(json!({
                        "ok": true,
                        "alreadyCached": true,
                        "isJpeg": true,
                        "isSupported": true,
                    }));
                }
                let bytes = self.net.download_bytes(url).await?;
                let mut saved = self
                    .recorder
                    .save_avatar_bytes(uid, name, url, &bytes)
                    .map_err(|msg| CoreError::new("recording", msg))?;
                if saved["isSupported"] != true {
                    use base64::{Engine, engine::general_purpose::STANDARD as B64};
                    saved["rawBase64"] = json!(B64.encode(&bytes));
                }
                Ok(saved)
            }
            "callRecordInspect" => {
                let path = required(args, "manifestPath")?;
                self.recorder
                    .inspect_manifest(path)
                    .map_err(|msg| CoreError::new("recording", msg))
            }
            "callRecordMerge" => self
                .recorder
                .merge_recording(args)
                .map_err(|msg| CoreError::new("recording", msg)),
            "callRecordMergeStart" => self
                .recorder
                .start_merge_job(args, self.generation)
                .map_err(|msg| CoreError::new("recording", msg)),
            "callRecordMergeStatus" => Ok(self.recorder.merge_job_status()),
            "callRecordMergePause" => self
                .recorder
                .pause_merge_job()
                .map_err(|msg| CoreError::new("recording", msg)),
            "callRecordMergeResume" => self
                .recorder
                .resume_merge_job()
                .map_err(|msg| CoreError::new("recording", msg)),
            "callRecordMergeCancel" => self
                .recorder
                .cancel_merge_job()
                .map_err(|msg| CoreError::new("recording", msg)),
            _ => Err(CoreError::new("request", "未知的通话命令")),
        }
    }
}
