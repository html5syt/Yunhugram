/// 收到消息后先提取显示所需的数据，绘制时直接使用。
typedef ChatMessage = ({
  String id,
  int sequence,
  DateTime sentAt,
  int day,
  String time,
  String text,
  String senderId,
  String senderAvatar,
  String sender,
  bool outgoing,
  bool recalled,
  bool supported,
});

ChatMessage parseChatMessage(Map<String, dynamic> data) {
  final timestamp = (data['sendTimestampMs'] as num).toInt();
  final date = DateTime.fromMillisecondsSinceEpoch(timestamp);
  String two(int value) => value.toString().padLeft(2, '0');
  final sender = data['sender'] as Map<String, dynamic>?;
  final content = data['content'] as Map<String, dynamic>?;
  return (
    id: data['msgId'] as String,
    sequence: (data['msgSeq'] as num).toInt(),
    sentAt: date,
    day: date.year * 10000 + date.month * 100 + date.day,
    time: '${two(date.hour)}:${two(date.minute)}',
    text: (content?['text'] as String?) ?? '',
    sender: (sender?['name'] as String?) ?? '',
    senderId: (sender?['chatId'] as String?) ?? '',
    senderAvatar: (sender?['avatarUrl'] as String?) ?? '',
    outgoing: data['direction'] == 'right',
    recalled: (data['recallTimestamp'] as num) > 0,
    supported: data['contentType'] == 1,
  );
}

/// 同日、同一发送者的相邻消息可连在一起。Android 最多五分钟，桌面少于十五分钟。
bool joinsMessage(
  ChatMessage a,
  ChatMessage? b, {
  required bool group,
  bool desktop = false,
}) {
  if (b == null ||
      a.outgoing != b.outgoing ||
      !a.supported ||
      !b.supported ||
      a.recalled ||
      b.recalled) {
    return false;
  }
  if (group &&
      !a.outgoing &&
      (a.senderId.isEmpty || a.senderId != b.senderId)) {
    return false;
  }
  if (a.day != b.day) return false;
  final gap = a.sentAt.difference(b.sentAt).abs();
  return desktop
      ? gap < const Duration(minutes: 15)
      : gap <= const Duration(minutes: 5);
}
