//! WebSocket 外层与 Any 数据。
use super::{MessageContent, Sender};
use prost::Message;

#[derive(Clone, PartialEq, Message)]
pub struct WsInfo {
    #[prost(string, tag = "1")]
    pub seq: String,
    #[prost(string, tag = "2")]
    pub cmd: String,
}
#[derive(Clone, PartialEq, Message)]
pub struct AnyData {
    #[prost(string, tag = "1")]
    pub type_url: String,
    #[prost(bytes = "vec", tag = "2")]
    pub value: Vec<u8>,
}
#[derive(Clone, PartialEq, Message)]
pub struct WsWrapper {
    #[prost(message, optional, tag = "1")]
    pub info: Option<WsInfo>,
    #[prost(message, optional, tag = "2")]
    pub data: Option<AnyData>,
}

/// 云湖 WebSocket 多端实时草稿同步负载（cmd = draft_input）。
#[derive(Clone, PartialEq, Message)]
pub struct MsgInput {
    #[prost(string, tag = "1")]
    pub chat_id: String,
    #[prost(string, tag = "2")]
    pub input: String,
}

/// 云湖 WebSocket 推送 / 编辑 / 撤回消息负载（cmd = push_message / edit_message / recall_message / blocked_message）。
#[derive(Clone, PartialEq, Message)]
pub struct WsPushMessage {
    #[prost(string, tag = "1")]
    pub msg_id: String,
    #[prost(message, optional, tag = "2")]
    pub sender: Option<Sender>,
    #[prost(string, tag = "3")]
    pub recv_id: String,
    #[prost(string, tag = "4")]
    pub chat_id: String,
    #[prost(int32, tag = "5")]
    pub chat_type: i32,
    #[prost(message, optional, tag = "6")]
    pub content: Option<MessageContent>,
    #[prost(int32, tag = "7")]
    pub content_type: i32,
    #[prost(int64, tag = "8")]
    pub send_time: i64,
    #[prost(int64, tag = "10")]
    pub is_recall: i64,
    #[prost(string, tag = "11")]
    pub parent_id: String,
    #[prost(int64, tag = "12")]
    pub sequence: i64,
    #[prost(int64, tag = "14")]
    pub edit_time: i64,
}

/// 云湖 WebSocket 流式消息追加块（cmd = stream_message）。
#[allow(dead_code)]
#[derive(Clone, PartialEq, Message)]
pub struct WsStreamMessage {
    #[prost(string, tag = "1")]
    pub msg_id: String,
    #[prost(string, tag = "2")]
    pub recv_id: String,
    #[prost(string, tag = "3")]
    pub chat_id: String,
    #[prost(string, tag = "4")]
    pub text: String,
}
