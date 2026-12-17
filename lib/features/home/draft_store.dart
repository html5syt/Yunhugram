import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/client.dart';

/// 维护按账号隔离的多端实时草稿表：
/// - 接收 WebSocket `updateDraft`（`draft_input`）即时刷新会话列表和打开中的聊天输入框；
/// - 本地输入采用首尾 60ms 节流即时经 `syncDraft`（`inputInfo`）同步到云湖其他端；
/// - 发送消息后立即清空并同步空草稿，本地草稿文件合并延迟保存避免逐字写盘。
class ChatDraftStore extends ChangeNotifier {
  ChatDraftStore._();
  static final instance = ChatDraftStore._();

  static const _syncThrottleMs = 60;
  static const _localSaveDebounceMs = 400;

  String _accountId = '';
  CoreClient? _anonymousClient;
  final Map<String, String> _drafts = <String, String>{};
  final Map<String, Timer> _timers = <String, Timer>{};
  final Map<String, DateTime> _lastLocalEdit = <String, DateTime>{};
  final Map<String, DateTime> _lastPushAt = <String, DateTime>{};
  final Map<String, String> _lastSentToCloud = <String, String>{};
  Timer? _localSaveTimer;

  String draftOf(String chatId, {CoreClient? client}) {
    if (_accountId.isEmpty && client != null && _anonymousClient != null && !identical(_anonymousClient, client)) {
      return '';
    }
    return _drafts[chatId] ?? '';
  }

  @visibleForTesting
  void resetForTest() {
    _cancelAllTimers();
    _accountId = '';
    _anonymousClient = null;
    _drafts.clear();
    _lastLocalEdit.clear();
    _lastPushAt.clear();
    _lastSentToCloud.clear();
  }

  bool isRecentlyEditedLocally(String chatId) {
    final ts = _lastLocalEdit[chatId];
    if (ts == null) return false;
    return DateTime.now().difference(ts).inMilliseconds < 350;
  }

  Future<void> bindAccount(String accountId) async {
    if (_accountId == accountId) return;
    _cancelAllTimers();
    _accountId = accountId;
    _drafts.clear();
    _lastLocalEdit.clear();
    _lastPushAt.clear();
    _lastSentToCloud.clear();
    notifyListeners();
    if (accountId.isEmpty) return;
    await _loadLocal(accountId);
  }

  /// 处理来自云湖 WebSocket 其他端的实时草稿覆盖推送。
  void applyRemote(String chatId, String input) {
    if (chatId.isEmpty) return;
    if (_lastSentToCloud[chatId] == input && (_drafts[chatId] ?? '') == input) {
      return;
    }
    final normalized = input.trim().isEmpty ? '' : input;
    final prev = _drafts[chatId] ?? '';
    if (prev == normalized) return;
    if (normalized.isEmpty) {
      _drafts.remove(chatId);
    } else {
      _drafts[chatId] = normalized;
    }
    notifyListeners();
    unawaited(_saveLocal());
  }

  /// 本地输入框编辑时调用：即时更新会话列表草稿预览，并防抖同步至云湖多端。
  void setLocal(CoreClient client, String chatId, String input) {
    if (chatId.isEmpty) return;
    if (_accountId.isEmpty && !identical(_anonymousClient, client)) {
      _cancelAllTimers();
      _drafts.clear();
      _lastLocalEdit.clear();
      _lastPushAt.clear();
      _lastSentToCloud.clear();
      _anonymousClient = client;
    }
    final normalized = input.trim().isEmpty ? '' : input;
    final now = DateTime.now();
    _lastLocalEdit[chatId] = now;
    final prev = _drafts[chatId] ?? '';
    if (prev != normalized) {
      if (normalized.isEmpty) {
        _drafts.remove(chatId);
      } else {
        _drafts[chatId] = normalized;
      }
      notifyListeners();
      _scheduleLocalSave();
    }
    final lastPush = _lastPushAt[chatId];
    final elapsedMs = lastPush == null
        ? _syncThrottleMs
        : now.difference(lastPush).inMilliseconds;
    _timers[chatId]?.cancel();
    if (elapsedMs >= _syncThrottleMs) {
      _timers.remove(chatId);
      _lastPushAt[chatId] = now;
      unawaited(_pushToCloud(client, chatId, normalized));
    } else {
      final wait = Duration(milliseconds: _syncThrottleMs - elapsedMs);
      _timers[chatId] = Timer(wait, () {
        _timers.remove(chatId);
        _lastPushAt[chatId] = DateTime.now();
        unawaited(_pushToCloud(client, chatId, _drafts[chatId] ?? ''));
      });
    }
  }

  /// 退出聊天页或切换账号时立刻把未发出的防抖草稿同步到云端。
  void flush(CoreClient client, String chatId) {
    if (_localSaveTimer != null) {
      _localSaveTimer?.cancel();
      _localSaveTimer = null;
      unawaited(_saveLocal());
    }
    final timer = _timers.remove(chatId);
    if (timer == null) return;
    timer.cancel();
    unawaited(_pushToCloud(client, chatId, _drafts[chatId] ?? ''));
  }

  /// 发送消息成功后立即清空本地与云端草稿。
  void clearAndSync(CoreClient client, String chatId) {
    if (chatId.isEmpty) return;
    _timers.remove(chatId)?.cancel();
    final had = _drafts.remove(chatId) != null;
    if (had) {
      notifyListeners();
      _localSaveTimer?.cancel();
      _localSaveTimer = null;
      unawaited(_saveLocal());
    }
    unawaited(_pushToCloud(client, chatId, ''));
  }

  Future<void> _pushToCloud(CoreClient client, String chatId, String input) async {
    if (_lastSentToCloud[chatId] == input) return;
    _lastSentToCloud[chatId] = input;
    try {
      await client.request('syncDraft', {'chatId': chatId, 'input': input});
    } catch (_) {
      // 断网期间忽略同步失败，保留本地草稿。
    }
  }

  Future<File?> _storeFile(String accountId) async {
    try {
      final dir = await getApplicationSupportDirectory();
      final safe = accountId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      return File('${dir.path}${Platform.pathSeparator}drafts_$safe.json');
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadLocal(String accountId) async {
    final file = await _storeFile(accountId);
    if (file == null || _accountId != accountId) return;
    try {
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map || _accountId != accountId) return;
      var changed = false;
      for (final entry in decoded.entries) {
        if (entry.key is String && entry.value is String) {
          final k = entry.key as String;
          final v = entry.value as String;
          if (k.isNotEmpty && v.trim().isNotEmpty && !_drafts.containsKey(k)) {
            _drafts[k] = v;
            changed = true;
          }
        }
      }
      if (changed) notifyListeners();
    } catch (_) {}
  }

  Future<void> _saveLocal() async {
    final account = _accountId;
    if (account.isEmpty) return;
    final file = await _storeFile(account);
    if (file == null) return;
    try {
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(_drafts));
    } catch (_) {}
  }

  void _scheduleLocalSave() {
    if (_accountId.isEmpty) return;
    _localSaveTimer?.cancel();
    _localSaveTimer = Timer(
      const Duration(milliseconds: _localSaveDebounceMs),
      () {
        _localSaveTimer = null;
        unawaited(_saveLocal());
      },
    );
  }

  void _cancelAllTimers() {
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    _localSaveTimer?.cancel();
    _localSaveTimer = null;
  }
}
