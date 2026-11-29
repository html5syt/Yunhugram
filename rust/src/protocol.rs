//! 按职责组织云湖客户端 Protobuf 协议。
mod account;
mod chat_info;
pub use chat_info::*;
mod lists;
mod messages;
mod websocket;
pub use account::*;
pub use lists::*;
pub use messages::*;
pub use websocket::*;
#[cfg(test)]
mod tests {
    use super::*;
    use prost::Message;
    #[test]
    fn send_command_id_uses_field_seven() {
        assert_eq!(
            SendMessage {
                command_id: 42,
                ..Default::default()
            }
            .encode_to_vec(),
            [0x38, 42]
        );
    }
    #[test]
    fn cache_hash_uses_field_two_not_one() {
        let encode = |md5: &str| {
            ListRequest {
                md5: Some(md5.into()),
            }
            .encode_to_vec()
        };
        assert_eq!(encode(""), [0x12, 0]);
        assert_eq!(encode("abc"), [0x12, 3, b'a', b'b', b'c']);
    }
    #[test]
    fn contact_group_preserves_type_and_remark() {
        let group = ContactGroup {
            chat_type: 2,
            list_name: "群聊".into(),
            data: vec![Contact {
                chat_id: "12".into(),
                remark: "备注".into(),
                ..Default::default()
            }],
        };
        let decoded = ContactGroup::decode(group.encode_to_vec().as_slice()).unwrap();
        assert_eq!(decoded.chat_type, 2);
        assert_eq!(decoded.data[0].remark, "备注");
    }
}
