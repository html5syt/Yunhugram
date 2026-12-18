part of 'controller.dart';

/// 消息操作、机器人交互、编辑记录与转发等命令扩展。
extension MessageControllerActions on MessageController {
  /// 撤回或变更过的按钮不能执行旧操作。
  bool hasCurrentButtons(ChatMessage message) =>
      !_disposed &&
      messages.any(
        (m) =>
            m.id == message.id &&
            !m.recalled &&
            m.senderId == message.senderId &&
            m.buttons == message.buttons,
      );

  Future<void> reportButton(ChatMessage message, String value) async {
    if (!hasCurrentButtons(message)) return;
    await client.request('reportMessageButton', {
      'generation': generation,
      'chatId': peer.id,
      'chatType': peer.type,
      'msgId': message.id,
      'buttonValue': value,
    });
  }

  /// 用原消息标识上报操作，不接受卡片填写的聊天对象或发送者。
  Future<void> submitA2ui(
    ChatMessage message,
    String surface,
    String action,
    String component,
    Map<String, Object?> values,
  ) async {
    if (_disposed ||
        message.recalled ||
        message.senderId.isEmpty ||
        !messages.any(
          (m) =>
              m.id == message.id &&
              m.senderId == message.senderId &&
              !m.recalled &&
              m.a2ui == message.a2ui,
        )) {
      throw const ClientError('messageChanged', '此消息已变化，请重新打开');
    }
    await client.request('submitA2ui', {
      'generation': generation,
      'chatId': peer.id,
      'chatType': peer.type,
      'msgId': message.id,
      'senderId': message.senderId,
      'actionName': action,
      'sourceComponentId': component,
      'formContext': values,
      'interactionJson': jsonEncode({
        'version': 'v0.9',
        'action': {
          'name': action,
          'surfaceId': surface,
          'sourceComponentId': component,
          'timestamp': DateTime.now().toUtc().toIso8601String(),
          'context': values,
        },
      }),
    });
  }


  /// 编辑已发送的文本消息并刷新聊天历史。
  Future<bool> edit(ChatMessage message, String text) async {
    if (_disposed || sending.value || text.trim().isEmpty) return false;
    sending.value = true;
    try {
      await client.request('editMessage', {
        'generation': generation,
        'chatId': peer.id,
        'chatType': peer.type,
        'msgId': message.id,
        'text': text,
        if (message.quoteId.isNotEmpty) 'parentId': message.quoteId,
        if (message.quoteText.isNotEmpty) 'parentText': message.quoteText,
      });
      await load();
      return true;
    } on ClientError catch (e) {
      if (!_disposed) {
        error = e.message;
        _failedOlder = false;
        _notify();
      }
      return false;
    } finally {
      if (!_disposed) sending.value = false;
    }
  }

  /// 批量撤回选中的多条消息并刷新历史记录。
  Future<void> recallBatch(List<ChatMessage> items) async {
    if (_disposed || items.isEmpty) return;
    final ids = [for (final item in items) item.id];
    await client.request('recallMessagesBatch', {
      'generation': generation,
      'chatId': peer.id,
      'chatType': peer.type,
      'msgIds': ids,
    });
    if (!_disposed && !(antiRecall?.call() ?? false)) {
      _liveRecalledIds.value = ids;
    }
    await load();
  }

  /// 撤回指定消息并同步刷新历史记录。
  Future<void> recall(ChatMessage message) async {
    if (_disposed) return;
    await client.request('recallMessage', {
      'generation': generation,
      'chatId': peer.id,
      'chatType': peer.type,
      'msgId': message.id,
    });
    if (!_disposed && !(antiRecall?.call() ?? false)) {
      _liveRecalledIds.value = [message.id];
    }
    await load();
  }

  /// 读取指定已编辑消息的全部历史编辑记录（支持分页拉取，保留原消息类型与精确时间）。
  Future<List<({String text, int contentType, DateTime editedAt})>>
  loadEditHistory(ChatMessage message) async {
    if (_disposed) return const [];
    const pageSize = 50;
    const maxPages = 4;
    final out = <({String text, int contentType, DateTime editedAt})>[];
    for (var page = 1; page <= maxPages; page++) {
      if (_disposed) break;
      final res = await client.request('getMessageEditHistory', {
        'generation': generation,
        'chatId': peer.id,
        'chatType': peer.type,
        'msgId': message.id,
        'page': page,
        'size': pageSize,
      });
      final list = (res['list'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .toList(growable: false);
      for (final row in list) {
        final raw = row['contentOld'] as String? ?? '';
        var text = raw;
        try {
          final decoded = jsonDecode(raw);
          if (decoded is Map && decoded['text'] is String) {
            text = decoded['text'] as String;
          }
        } on FormatException {
          // 服务端直接返回纯文本时按原样展示。
        }
        final contentType = (row['contentType'] as num?)?.toInt() ?? 1;
        final rawTs =
            (row['msgTime'] as num?)?.toInt() ??
            (row['createTime'] as num?)?.toInt() ??
            0;
        final ms = rawTs > 0 && rawTs < 100000000000 ? rawTs * 1000 : rawTs;
        out.add((
          text: text,
          contentType: contentType,
          editedAt: DateTime.fromMillisecondsSinceEpoch(ms),
        ));
      }
      final total = (res['total'] as num?)?.toInt() ?? 0;
      if (list.length < pageSize || (total > 0 && out.length >= total)) {
        break;
      }
    }
    return out;
  }

  /// 将指定消息转发至一个或多个目标会话。
  Future<void> forward(
    ChatMessage message,
    List<({String chatId, int chatType})> targets,
  ) async {
    if (_disposed || targets.isEmpty) return;
    await client.request('forwardMessage', {
      'generation': generation,
      'chatId': peer.id,
      'chatType': peer.type,
      'msgId': message.id,
      'receive': [
        for (final target in targets)
          {'chatId': target.chatId, 'chatType': target.chatType},
      ],
    });
  }

  /// 从本账号记录中删除指定消息（不撤回对方消息）。
  Future<void> deleteForMe(ChatMessage message) async {
    if (_disposed) return;
    await client.request('deleteMessage', {
      'generation': generation,
      'chatId': peer.id,
      'chatType': peer.type,
      'msgId': message.id,
    });
    if (_disposed) return;
    _liveRecalledIds.value = [message.id];
    final next = messages.where((m) => m.id != message.id).toList();
    if (next.length != messages.length) {
      messages = next;
      _historyRows = HistoryRows(next);
      _notify();
    }
  }

}
