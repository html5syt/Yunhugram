/// 收到消息后先提取显示所需的数据，绘制时直接使用。
typedef ChatMessage = ({
  String id,
  int sequence,
  int timestamp,
  String time,
  String text,
  String senderId,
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
    timestamp: timestamp,
    time: '${two(date.hour)}:${two(date.minute)}',
    text: (content?['text'] as String?) ?? '',
    sender: (sender?['name'] as String?) ?? '',
    senderId: (sender?['chatId'] as String?) ?? '',
    outgoing: data['direction'] == 'right',
    recalled: (data['recallTimestamp'] as num) > 0,
    supported: data['contentType'] == 1,
  );
}

/// 只把确认为同一发送者、且同日相隔不超过五分钟的相邻消息连起来。
bool joinsMessage(ChatMessage a, ChatMessage? b, {required bool group}) {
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
  if ((a.timestamp - b.timestamp).abs() >
      const Duration(minutes: 5).inMilliseconds) {
    return false;
  }
  final first = DateTime.fromMillisecondsSinceEpoch(a.timestamp);
  final second = DateTime.fromMillisecondsSinceEpoch(b.timestamp);
  return first.year == second.year &&
      first.month == second.month &&
      first.day == second.day;
}
