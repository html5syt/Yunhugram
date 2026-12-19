//! YunhuLib：独立于 Flutter 的云湖客户端核心库。
mod attachments;
mod auth;
mod backup;
mod bot_commands;
mod cache;
mod call_recorder;
mod call_recorder_mp4;
mod chat_settings;
mod chats;
mod engine;
mod ffi;
mod group_admin;
mod home;
mod live;
mod message_history;
mod messages;
mod network;
mod profile;
mod profile_activity;
mod protocol;
mod rtmp_amf;
mod rtmp_bridge;
mod rtmp_decoder;
mod rtmp_server;
mod session;
mod share;
mod socket;
mod stickers;
mod uploads;

pub use ffi::*;

/// 返回 Dart／原生库接口版本。
#[unsafe(no_mangle)]
pub extern "C" fn yh_abi_version() -> u32 {
    1
}
