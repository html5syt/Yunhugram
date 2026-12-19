//! 对话与通讯录协议。
use super::Status;
use prost::Message;
use serde::Serialize;
#[derive(Clone, PartialEq, Message)]
pub struct RequestPagination {
    #[prost(int32, tag = "1")]
    pub size: i32,
    #[prost(int32, tag = "2")]
    pub page: i32,
}

#[derive(Clone, PartialEq, Message)]
pub struct ConversationListRequest {
    #[prost(message, optional, tag = "2")]
    pub pagination: Option<RequestPagination>,
    #[prost(string, optional, tag = "3")]
    pub hash: Option<String>,
}

#[derive(Clone, PartialEq, Message)]
pub struct ListRequest {
    // AddressBookRequest：字段 2 为上一次通讯录的 MD5 摘要。
    #[prost(string, optional, tag = "2")]
    pub md5: Option<String>,
}
#[derive(Clone, PartialEq, Message)]
pub struct ConversationResponse {
    #[prost(message, optional, tag = "1")]
    pub status: Option<Status>,
    #[prost(message, repeated, tag = "2")]
    pub data: Vec<Conversation>,
    #[prost(int64, tag = "3")]
    pub total: i64,
    #[prost(string, tag = "4")]
    pub md5: String,
}
#[derive(Clone, PartialEq, Message, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Conversation {
    #[prost(string, tag = "1")]
    pub chat_id: String,
    #[prost(int32, tag = "2")]
    pub chat_type: i32,
    #[prost(string, tag = "3")]
    pub remark: String,
    #[prost(string, tag = "4")]
    pub chat_content: String,
    #[prost(uint64, tag = "5")]
    pub timestamp_ms: u64,
    #[prost(int32, tag = "6")]
    pub unread_msg: i32,
    #[prost(bool, tag = "7")]
    pub at: bool,
    #[prost(string, tag = "9")]
    pub avatar_url: String,
    #[prost(bool, tag = "11")]
    pub do_not_disturb: bool,
    #[prost(uint64, tag = "12")]
    pub send_timestamp: u64,
    #[prost(string, tag = "15")]
    pub name: String,
}
#[derive(Clone, PartialEq, Message)]
pub struct ContactResponse {
    #[prost(message, optional, tag = "1")]
    pub status: Option<Status>,
    #[prost(message, repeated, tag = "2")]
    pub data: Vec<ContactGroup>,
    #[prost(string, tag = "3")]
    pub md5: String,
}
#[derive(Clone, PartialEq, Message, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ContactGroup {
    #[prost(string, tag = "1")]
    pub list_name: String,
    #[prost(message, repeated, tag = "2")]
    pub data: Vec<Contact>,
    #[prost(int32, tag = "3")]
    pub chat_type: i32,
}
#[derive(Clone, PartialEq, Message, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Contact {
    #[prost(string, tag = "1")]
    pub chat_id: String,
    #[prost(string, tag = "2")]
    pub remark: String,
    #[prost(string, tag = "3")]
    pub avatar_url: String,
    #[prost(int32, tag = "4")]
    pub permission_level: i32,
    #[prost(bool, tag = "5")]
    pub no_disturb: bool,
    #[prost(string, tag = "8")]
    pub name: String,
}

#[derive(Clone, PartialEq, Message)]
pub struct FriendRequestListRequest {
    #[prost(message, optional, tag = "1")]
    pub pagination: Option<RequestPagination>,
}

#[derive(Clone, PartialEq, Message)]
pub struct RequestListResponse {
    #[prost(message, optional, tag = "1")]
    pub status: Option<Status>,
    #[prost(message, repeated, tag = "2")]
    pub requests: Vec<FriendRequestItem>,
    #[prost(int64, tag = "3")]
    pub total: i64,
    #[prost(int64, tag = "4")]
    pub pending: i64,
}

#[derive(Clone, PartialEq, Message, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct FriendRequestItem {
    #[prost(string, tag = "1")]
    pub receiver_name: String,
    #[prost(string, tag = "2")]
    pub receiver_avatar: String,
    #[prost(string, tag = "3")]
    pub name: String,
    #[prost(string, tag = "4")]
    pub avatar: String,
    #[prost(string, tag = "5")]
    pub group_name: String,
    #[prost(string, tag = "6")]
    pub group_avatar: String,
    #[prost(string, tag = "7")]
    pub inviter_id: String,
    #[prost(string, tag = "8")]
    pub user_id: String,
    #[prost(int32, tag = "9")]
    pub source_type: i32,
    #[prost(int64, tag = "10")]
    pub target_type: i64,
    #[prost(string, tag = "11")]
    pub target_id: String,
    #[prost(string, tag = "12")]
    pub receiver_id: String,
    #[prost(int64, tag = "13")]
    pub result: i64,
    #[prost(int64, tag = "14")]
    pub processed_at: i64,
    #[prost(string, tag = "15")]
    pub agree_reason: String,
    #[prost(int64, tag = "16")]
    pub invite_at: i64,
    #[prost(string, tag = "17")]
    pub invite_at_str: String,
    #[prost(int64, tag = "18")]
    pub request_id: i64,
    #[prost(string, tag = "19")]
    pub bot_name: String,
    #[prost(string, tag = "20")]
    pub bot_avatar: String,
    #[prost(int64, tag = "21")]
    pub ignore: i64,
    #[prost(string, tag = "22")]
    pub processor_name: String,
    #[prost(string, tag = "23")]
    pub note: String,
    #[prost(bool, tag = "24")]
    pub is_vip: bool,
}
