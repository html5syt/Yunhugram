//! 群资料、成员列表和会话看板的客户端协议。
use super::Status;
use prost::Message;
use serde::Serialize;

#[derive(Clone, PartialEq, Message)]
pub struct GroupInfoRequest {
    #[prost(string, tag = "2")]
    pub group_id: String,
}

#[derive(Clone, PartialEq, Message)]
pub struct GroupInfoResponse {
    #[prost(message, optional, tag = "1")]
    pub status: Option<Status>,
    #[prost(message, optional, tag = "2")]
    pub data: Option<GroupInfo>,
}

#[derive(Clone, PartialEq, Message, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct GroupInfo {
    #[prost(string, tag = "1")]
    pub group_id: String,
    #[prost(string, tag = "2")]
    pub name: String,
    #[prost(string, tag = "3")]
    pub avatar_url: String,
    #[prost(string, tag = "5")]
    pub introduction: String,
    #[prost(uint64, tag = "6")]
    pub headcount: u64,
    #[prost(bool, tag = "8")]
    pub direct_join: bool,
    #[prost(int32, tag = "9")]
    pub permission_level: i32,
    #[prost(bool, tag = "10")]
    pub history_msg: bool,
    #[prost(string, tag = "11")]
    pub category_name: String,
    #[prost(uint64, tag = "12")]
    pub category_id: u64,
    #[prost(bool, tag = "13")]
    pub private: bool,
    #[prost(bool, tag = "14")]
    pub do_not_disturb: bool,
    #[prost(string, repeated, tag = "20")]
    pub admin: Vec<String>,
    #[prost(string, tag = "22")]
    pub limited_msg_type: String,
    #[prost(string, tag = "23")]
    pub owner: String,
    #[prost(bool, tag = "24")]
    pub recommandation: bool,
    #[prost(string, tag = "28")]
    pub my_group_nickname: String,
    #[prost(string, tag = "29")]
    pub group_code: String,
    #[prost(bool, tag = "30")]
    pub hide_group_members: bool,
    #[prost(int64, tag = "32")]
    pub auto_delete_message: i64,
    #[prost(bool, tag = "33")]
    pub deny_members_upload_to_group_disk: bool,
}

#[derive(Clone, PartialEq, Message)]
pub struct EditGroupRequest {
    #[prost(string, tag = "2")]
    pub group_id: String,
    #[prost(string, tag = "3")]
    pub name: String,
    #[prost(string, tag = "4")]
    pub introduction: String,
    #[prost(string, tag = "5")]
    pub avatar_url: String,
    #[prost(bool, tag = "6")]
    pub direct_join: bool,
    #[prost(bool, tag = "7")]
    pub history_msg: bool,
    #[prost(string, tag = "8")]
    pub category_name: String,
    #[prost(uint64, tag = "9")]
    pub category_id: u64,
    #[prost(bool, tag = "10")]
    pub private: bool,
    #[prost(bool, tag = "11")]
    pub hide_group_members: bool,
}

#[derive(Clone, PartialEq, Message)]
pub struct GroupMembersRequest {
    #[prost(message, optional, tag = "2")]
    pub paging: Option<MemberPaging>,
    #[prost(string, tag = "3")]
    pub group_id: String,
    #[prost(string, tag = "4")]
    pub keywords: String,
}

#[derive(Clone, PartialEq, Message)]
pub struct MemberPaging {
    #[prost(int32, tag = "1")]
    pub size: i32,
    #[prost(int32, tag = "2")]
    pub page: i32,
}

#[derive(Clone, PartialEq, Message)]
pub struct GroupMembersResponse {
    #[prost(message, optional, tag = "1")]
    pub status: Option<Status>,
    #[prost(message, repeated, tag = "2")]
    pub members: Vec<GroupMember>,
    #[prost(int64, tag = "3")]
    pub total: i64,
}

#[derive(Clone, PartialEq, Message, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct GroupMember {
    #[prost(message, optional, tag = "2")]
    pub user_info: Option<MemberUser>,
    #[prost(int32, tag = "3")]
    pub permission_level: i32,
    #[prost(bool, tag = "5")]
    pub is_gag: bool,
}

#[derive(Clone, PartialEq, Message, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct MemberUser {
    #[prost(string, tag = "1")]
    pub user_id: String,
    #[prost(string, tag = "2")]
    pub name: String,
    #[prost(string, tag = "4")]
    pub avatar_url: String,
}

#[derive(Clone, PartialEq, Message)]
pub struct BoardRequest {
    #[prost(string, tag = "3")]
    pub id: String,
    #[prost(int32, tag = "4")]
    pub chat_type: i32,
}

#[derive(Clone, PartialEq, Message)]
pub struct BoardResponse {
    #[prost(message, optional, tag = "1")]
    pub status: Option<Status>,
    #[prost(message, repeated, tag = "2")]
    pub data: Vec<Board>,
}

#[derive(Clone, PartialEq, Message, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct Board {
    #[prost(string, tag = "1")]
    #[serde(default)]
    pub bot_id: String,
    #[prost(string, tag = "4")]
    pub content: String,
    #[prost(int32, tag = "5")]
    pub content_type: i32,
    #[prost(int64, tag = "6")]
    #[serde(default)]
    pub last_update_timestamp: i64,
    #[prost(string, tag = "7")]
    pub bot_name: String,
}

#[derive(Clone, PartialEq, Message)]
pub struct ChatUserRequest {
    #[prost(string, tag = "2")]
    pub id: String,
}

#[derive(Clone, PartialEq, Message)]
pub struct ChatUserResponse {
    #[prost(message, optional, tag = "1")]
    pub status: Option<Status>,
    #[prost(message, optional, tag = "2")]
    pub data: Option<ChatUser>,
}

#[derive(Clone, PartialEq, Message, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ChatUser {
    #[prost(string, tag = "2")]
    pub name: String,
    #[prost(string, tag = "4")]
    pub avatar_url: String,
    #[prost(bool, tag = "8")]
    pub do_not_disturb: bool,
    #[prost(bool, tag = "13")]
    pub is_vip: bool,
    #[prost(message, optional, tag = "18")]
    pub remark_info: Option<ChatRemark>,
}

#[derive(Clone, PartialEq, Message, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ChatRemark {
    #[prost(string, tag = "1")]
    pub remark_name: String,
    #[prost(string, tag = "2")]
    pub phone: String,
    #[prost(string, tag = "3")]
    pub extra_remark: String,
}
