//! 文本消息与历史记录协议；非文本内容保留类别，不伪装成文本。
use super::Status;
use prost::Message;
use serde::{Deserialize, Serialize};

fn is_zero(n: &i32) -> bool {
    *n == 0
}

fn is_zero_i64(n: &i64) -> bool {
    *n == 0
}

#[derive(Clone, PartialEq, Message, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MessageContent {
    #[prost(string, tag = "1")]
    pub text: String,
    #[prost(string, tag = "2")]
    pub buttons: String,
    #[prost(string, tag = "3")]
    pub image_url: String,
    #[prost(string, tag = "9")]
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub image: String,
    #[prost(int32, tag = "33")]
    #[serde(default, skip_serializing_if = "is_zero")]
    pub width: i32,
    #[prost(int32, tag = "34")]
    #[serde(default, skip_serializing_if = "is_zero")]
    pub height: i32,
    #[prost(string, tag = "4")]
    pub file_name: String,
    #[prost(string, tag = "5")]
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub file_url: String,
    #[prost(string, repeated, tag = "6")]
    #[serde(default, skip_serializing_if = "Vec::is_empty")]
    pub at: Vec<String>,
    #[prost(int64, tag = "18")]
    #[serde(default)]
    pub file_size: i64,
    #[prost(string, tag = "19")]
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub video_url: String,
    #[prost(int32, tag = "20")]
    #[serde(default, skip_serializing_if = "is_zero")]
    pub video_time: i32,
    #[prost(string, tag = "21")]
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub audio_url: String,
    #[prost(int32, tag = "22")]
    #[serde(default)]
    pub audio_time: i32,
    #[prost(string, tag = "7")]
    pub form: String,
    #[prost(string, tag = "8")]
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub parent: String,
    #[prost(string, tag = "10")]
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub post_id: String,
    #[prost(string, tag = "11")]
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub post_title: String,
    #[prost(string, tag = "12")]
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub post_content: String,
    #[prost(string, tag = "13")]
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub post_content_type: String,
    #[prost(string, tag = "15")]
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub expression_id: String,
    #[prost(string, tag = "16")]
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub parent_img_url: String,
    #[prost(string, tag = "17")]
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub parent_img_name: String,
    #[prost(int64, tag = "25")]
    #[serde(default, skip_serializing_if = "is_zero_i64")]
    pub sticker_item_id: i64,
    #[prost(int64, tag = "26")]
    #[serde(default, skip_serializing_if = "is_zero_i64")]
    pub sticker_pack_id: i64,
    #[prost(string, tag = "29")]
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub room_name: String,
    #[prost(string, tag = "32")]
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub call_status_text: String,
    #[prost(string, tag = "37")]
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub tip: String,
}
#[derive(Clone, PartialEq, Message, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Sender {
    #[prost(string, tag = "1")]
    pub chat_id: String,
    #[prost(int32, tag = "2")]
    pub chat_type: i32,
    #[prost(string, tag = "3")]
    pub name: String,
    #[prost(string, tag = "4")]
    pub avatar_url: String,
    #[prost(string, repeated, tag = "6")]
    pub tag_old: Vec<String>,
    #[prost(message, repeated, tag = "7")]
    pub tag: Vec<SenderTag>,
}
#[derive(Clone, PartialEq, Message, Serialize, Deserialize)]
pub struct SenderTag {
    #[prost(string, tag = "3")]
    pub text: String,
    #[prost(string, tag = "4")]
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub color: String,
}
#[derive(Clone, PartialEq, Message, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MessageData {
    #[prost(string, tag = "1")]
    pub msg_id: String,
    #[prost(message, optional, tag = "2")]
    pub sender: Option<Sender>,
    #[prost(string, tag = "3")]
    pub direction: String,
    #[prost(int32, tag = "4")]
    pub content_type: i32,
    #[prost(message, optional, tag = "5")]
    pub content: Option<MessageContent>,
    #[prost(uint64, tag = "6")]
    pub send_timestamp_ms: u64,
    #[prost(uint64, tag = "8")]
    pub recall_timestamp: u64,
    #[prost(string, tag = "9")]
    #[serde(default, skip_serializing_if = "String::is_empty")]
    pub quote_msg_id: String,
    #[prost(uint64, tag = "10")]
    pub msg_seq: u64,
    #[prost(uint64, tag = "12")]
    #[serde(default)]
    pub edit_timestamp: u64,
}
#[derive(Clone, PartialEq, Message)]
pub struct MessageList {
    #[prost(message, optional, tag = "1")]
    pub status: Option<Status>,
    #[prost(message, repeated, tag = "2")]
    pub data: Vec<MessageData>,
    #[prost(int32, tag = "3")]
    pub total: i32,
}
#[derive(Clone, PartialEq, Message)]
pub struct MessageListRequest {
    #[prost(int32, tag = "2")]
    pub msg_count: i32,
    #[prost(string, tag = "3")]
    pub msg_id: String,
    #[prost(int32, tag = "4")]
    pub chat_type: i32,
    #[prost(string, tag = "5")]
    pub chat_id: String,
}

#[derive(Clone, PartialEq, Message)]
pub struct MsgListBySeqRequest {
    #[prost(int32, tag = "2")]
    pub size: i32,
    #[prost(int32, tag = "3")]
    pub sequence: i32,
    #[prost(int32, tag = "4")]
    pub chat_type: i32,
    #[prost(string, tag = "5")]
    pub chat_id: String,
    #[prost(int32, tag = "6")]
    pub before_size: i32,
    #[prost(int32, tag = "7")]
    pub after_size: i32,
    #[prost(string, tag = "8")]
    pub msg_id: String,
}
#[derive(Clone, PartialEq, Message)]
pub struct SendMessage {
    #[prost(string, tag = "2")]
    pub msg_id: String,
    #[prost(string, tag = "3")]
    pub chat_id: String,
    #[prost(int32, tag = "4")]
    pub chat_type: i32,
    #[prost(message, optional, tag = "5")]
    pub content: Option<MessageContent>,
    #[prost(int32, tag = "6")]
    pub content_type: i32,
    #[prost(int64, tag = "7")]
    pub command_id: i64,
    #[prost(string, tag = "8")]
    pub parent_id: String,
}
/// 撤回单条或多条消息的协议请求。
#[derive(Clone, PartialEq, Message)]
pub struct RecallMessage {
    #[prost(string, repeated, tag = "2")]
    pub msg_id: Vec<String>,
    #[prost(string, tag = "3")]
    pub chat_id: String,
    #[prost(int32, tag = "4")]
    pub chat_type: i32,
}
/// 上报机器人键盘点击，身份取当前登录会话。
#[derive(Clone, PartialEq, Message)]
pub struct ButtonReportRequest {
    #[prost(string, tag = "2")]
    pub msg_id: String,
    #[prost(int32, tag = "3")]
    pub chat_type: i32,
    #[prost(string, tag = "4")]
    pub chat_id: String,
    #[prost(string, tag = "5")]
    pub user_id: String,
    #[prost(string, tag = "6")]
    pub button_value: String,
}
/// 创建机器人使用客户端 Protobuf，而非机器人服务端接口。
#[derive(Clone, PartialEq, Message)]
pub struct CreateBot {
    #[prost(string, tag = "2")]
    pub name: String,
    #[prost(string, tag = "3")]
    pub introduction: String,
    #[prost(string, tag = "4")]
    pub avatar_url: String,
    #[prost(bool, tag = "5")]
    pub private: bool,
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn text_send_uses_verified_tags_and_type() {
        let msg = SendMessage {
            msg_id: "m".into(),
            chat_id: "c".into(),
            chat_type: 2,
            content: Some(MessageContent {
                text: "你好".into(),
                ..Default::default()
            }),
            content_type: 1,
            command_id: 0,
            parent_id: "p1".into(),
        };
        let bytes = msg.encode_to_vec();
        assert_eq!(&bytes[..3], &[0x12, 1, b'm']);
        assert_eq!(
            SendMessage::decode(bytes.as_slice())
                .unwrap()
                .content
                .unwrap()
                .text,
            "你好"
        );
        assert_eq!(
            SendMessage::decode(bytes.as_slice()).unwrap().parent_id,
            "p1"
        );
        let recall = RecallMessage {
            msg_id: vec!["m1".into()],
            chat_id: "c".into(),
            chat_type: 2,
        };
        let decoded = RecallMessage::decode(recall.encode_to_vec().as_slice()).unwrap();
        assert_eq!(decoded.msg_id, vec!["m1"]);
        assert_eq!(decoded.chat_id, "c");
        assert_eq!(decoded.chat_type, 2);
    }
}
