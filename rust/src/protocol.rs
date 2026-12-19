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
    #[test]
    fn calibrated_official_proto_tags_match_full_proto() {
        // ConversationListRequest: field 2 = pagination, field 3 = hash
        let conv_req = ConversationListRequest {
            pagination: Some(RequestPagination { size: 50, page: 1 }),
            hash: Some("abc".into()),
        };
        let bytes = conv_req.encode_to_vec();
        let decoded = ConversationListRequest::decode(bytes.as_slice()).unwrap();
        assert_eq!(decoded.hash.as_deref(), Some("abc"));
        assert_eq!(decoded.pagination.as_ref().unwrap().size, 50);
        // Hash-only encodes tag 3 (0x1a), not tag 2 (0x12)
        let hash_only = ConversationListRequest {
            pagination: None,
            hash: Some("abc".into()),
        }
        .encode_to_vec();
        assert_eq!(hash_only, [0x1a, 3, b'a', b'b', b'c']);

        // FriendRequestListRequest: field 1 = pagination
        let fr_req = FriendRequestListRequest {
            pagination: Some(RequestPagination { size: 20, page: 1 }),
        };
        let fr_decoded =
            FriendRequestListRequest::decode(fr_req.encode_to_vec().as_slice()).unwrap();
        assert_eq!(fr_decoded.pagination.unwrap().size, 20);

        // FriendRequestItem: field 21 = ignore
        let item = FriendRequestItem {
            request_id: 99,
            ignore: 1,
            result: 0,
            ..Default::default()
        };
        let item_decoded = FriendRequestItem::decode(item.encode_to_vec().as_slice()).unwrap();
        assert_eq!(item_decoded.request_id, 99);
        assert_eq!(item_decoded.ignore, 1);

        // ClientsInfo: user_id=1, platform=3, device_id=4, login_timestamp=5
        let dev = ClientsInfo {
            user_id: "u1".into(),
            platform: "windows".into(),
            device_id: "dev1".into(),
            login_timestamp: 1_700_000_000,
        };
        let dev_decoded = ClientsInfo::decode(dev.encode_to_vec().as_slice()).unwrap();
        assert_eq!(dev_decoded.platform, "windows");
        assert_eq!(dev_decoded.login_timestamp, 1_700_000_000);
    }
}
