//! 客户端 Protobuf 字段，依据 yhchatAPI/full.proto 的相同标签。
use prost::Message;
use serde::Serialize;

#[derive(Clone, PartialEq, Message, Serialize)]
pub struct Status {
    #[prost(uint64, tag = "1")]
    pub request_id: u64,
    #[prost(uint64, tag = "2")]
    pub code: u64,
    #[prost(string, tag = "3")]
    pub msg: String,
}
#[derive(Clone, PartialEq, Message)]
pub struct StatusResponse {
    #[prost(message, optional, tag = "1")]
    pub status: Option<Status>,
}
#[derive(Clone, PartialEq, Message)]
pub struct UserResponse {
    #[prost(message, optional, tag = "1")]
    pub status: Option<Status>,
    #[prost(message, optional, tag = "2")]
    pub data: Option<User>,
}
#[derive(Clone, PartialEq, Message, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct User {
    #[prost(string, tag = "1")]
    pub id: String,
    #[prost(string, tag = "2")]
    pub name: String,
    #[prost(string, tag = "4")]
    pub avatar_url: String,
    #[prost(string, tag = "6")]
    pub phone: String,
    #[prost(string, tag = "7")]
    pub email: String,
    #[prost(double, optional, tag = "8")]
    pub coin: Option<f64>,
    #[prost(bool, tag = "9")]
    pub is_vip: bool,
    #[prost(double, optional, tag = "13")]
    #[serde(skip_serializing_if = "Option::is_none")]
    pub token_count: Option<f64>,
}

#[derive(Clone, PartialEq, Message)]
pub struct ProfileUserRequest {
    #[prost(string, tag = "2")]
    pub id: String,
}
#[derive(Clone, PartialEq, Message)]
pub struct ProfileUserResponse {
    #[prost(message, optional, tag = "2")]
    pub data: Option<ProfileStats>,
}
#[derive(Clone, PartialEq, Message, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ProfileStats {
    #[prost(int64, optional, tag = "11")]
    pub online_day: Option<i64>,
    #[prost(int64, optional, tag = "12")]
    pub continuous_online_day: Option<i64>,
}

#[derive(Clone, PartialEq, Message)]
pub struct ClientsResponse {
    #[prost(message, optional, tag = "1")]
    pub status: Option<Status>,
    #[prost(message, repeated, tag = "2")]
    pub devices: Vec<ClientsInfo>,
}

#[derive(Clone, PartialEq, Message, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ClientsInfo {
    #[prost(string, tag = "1")]
    pub user_id: String,
    #[prost(string, tag = "3")]
    pub platform: String,
    #[prost(string, tag = "4")]
    pub device_id: String,
    #[prost(int64, tag = "5")]
    pub login_timestamp: i64,
}
#[derive(Clone, PartialEq, Message)]
pub struct EditNicknameRequest {
    #[prost(string, tag = "3")]
    pub name: String,
}
#[derive(Clone, PartialEq, Message)]
pub struct EditAvatarRequest {
    #[prost(string, tag = "2")]
    pub url: String,
}
