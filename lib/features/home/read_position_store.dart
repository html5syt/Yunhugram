import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

/// 单条会话的上次阅读位置记录（对照 Telegram 聊天恢复位置逻辑）。
class ChatReadPosition {
  const ChatReadPosition({
    required this.msgId,
    required this.sequence,
    required this.atBottom,
    this.scrollOffset = 0,
  });

  final String msgId;
  final int sequence;
  final bool atBottom;
  final double scrollOffset;

  Map<String, dynamic> toJson() => {
    'msgId': msgId,
    'sequence': sequence,
    'atBottom': atBottom,
    'scrollOffset': scrollOffset,
  };

  static ChatReadPosition? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = (raw['msgId'] as String?)?.trim() ?? '';
    final seq = (raw['sequence'] as num?)?.toInt() ?? 0;
    if (id.isEmpty && seq <= 0) return null;
    return ChatReadPosition(
      msgId: id,
      sequence: seq,
      atBottom: raw['atBottom'] == true,
      scrollOffset: ((raw['scrollOffset'] as num?)?.toDouble() ?? 0.0).clamp(
        0.0,
        1e7,
      ),
    );
  }
}

/// 按账号保存每个聊天的上次阅读消息编号与滚动偏移，打开聊天时优先回到上次读到的位置。
class ChatReadPositionStore {
  ChatReadPositionStore._();
  static final ChatReadPositionStore instance = ChatReadPositionStore._();

  final Map<String, Map<String, ChatReadPosition>> _byAccount = {};
  final Set<String> _loadedAccounts = {};
  final Map<String, Timer> _saveTimers = {};

  String _safeAccount(String accountId) {
    final cleaned = accountId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return cleaned.isEmpty ? 'default' : cleaned;
  }

  Future<File> _fileFor(String accountId) async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/read_positions_${_safeAccount(accountId)}.json');
  }

  /// 确保指定账号的阅读位置记录已载入内存。
  Future<void> ensureLoaded(String accountId) async {
    final key = _safeAccount(accountId);
    if (_loadedAccounts.contains(key)) return;
    _loadedAccounts.add(key);
    try {
      final file = await _fileFor(key);
      if (!file.existsSync()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return;
      final map = _byAccount.putIfAbsent(key, () => {});
      for (final entry in decoded.entries) {
        final pos = ChatReadPosition.fromJson(entry.value);
        if (pos != null) {
          map.putIfAbsent(entry.key.toString(), () => pos);
        }
      }
    } catch (_) {
      // 测试环境或首次启动读取失败时保持内存空表即可。
    }
  }

  ChatReadPosition? get(String accountId, String peerKey) =>
      _byAccount[_safeAccount(accountId)]?[peerKey];

  /// 更新会话阅读位置并在短延迟后写入本地文件。
  void save(String accountId, String peerKey, ChatReadPosition position) {
    final key = _safeAccount(accountId);
    final map = _byAccount.putIfAbsent(key, () => {});
    final prev = map[peerKey];
    if (prev != null &&
        prev.msgId == position.msgId &&
        prev.sequence == position.sequence &&
        prev.atBottom == position.atBottom &&
        (prev.scrollOffset - position.scrollOffset).abs() < 4) {
      return;
    }
    map[peerKey] = position;
    if (WidgetsBinding.instance.runtimeType.toString().contains('Test')) {
      return;
    }
    _saveTimers[key]?.cancel();
    _saveTimers[key] = Timer(const Duration(milliseconds: 500), () {
      _saveTimers.remove(key);
      unawaited(_write(key));
    });
  }

  Future<void> _write(String accountKey) async {
    final map = _byAccount[accountKey];
    if (map == null) return;
    try {
      final file = await _fileFor(accountKey);
      final payload = {
        for (final entry in map.entries) entry.key: entry.value.toJson(),
      };
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsString(jsonEncode(payload));
      if (file.existsSync()) {
        try {
          await file.delete();
        } catch (_) {}
      }
      await tmp.rename(file.path);
    } catch (_) {}
  }
}
