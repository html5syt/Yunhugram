import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/client.dart';
import '../../core/connection_status.dart';
import 'draft_store.dart';
import 'models.dart';
import 'folders/store.dart';

/// 列表和连接状态独立通知，推送只触发摘要更新，不重建整个应用。
class HomeController {
  HomeController(
    this.client,
    this.generation, {
    required String accountId,
    ConnectionStatus? initialConnection,
    Duration? periodicRefreshInterval = const Duration(seconds: 20),
  }) : _accountId = accountId,
       folders = ChatFolderStore(accountId),
       connection = ValueNotifier(initialConnection) {
    unawaited(_loadLocalPins());
    unawaited(ChatDraftStore.instance.bindAccount(accountId));
    _events = client.updates.listen((v) {
      if (v['generation'] != generation) return;
      if (v['@type'] == 'updateConnection') {
        connection.value = readConnectionStatus(v);
      }
      if (v['@type'] == 'updateDraft') {
        final chatId = (v['chatId'] as String?) ?? '';
        final input = (v['input'] as String?) ?? '';
        ChatDraftStore.instance.applyRemote(chatId, input);
      }
      if (v['@type'] == 'updateRefresh') {
        _refreshTimer?.cancel();
    _periodicRefreshTimer?.cancel();
        _refreshTimer = Timer(const Duration(milliseconds: 300), refresh);
      }
    });
    _periodicInterval = periodicRefreshInterval;
  }

  final CoreClient client;
  final int generation;
  final String _accountId;
  final _conversations = ValueNotifier<List<Conversation>>(const []);
  ValueListenable<List<Conversation>> get conversations => _conversations;
  final List<String> _pinnedOrder = <String>[];
  final Set<String> _pinned = <String>{};
  List<Conversation> _rawConversations = const [];

  bool isPinned(String peerKey) => _pinned.contains(peerKey);

  void togglePin(String peerKey) {
    final added = _pinned.add(peerKey);
    if (added) {
      _pinnedOrder.remove(peerKey);
      _pinnedOrder.insert(0, peerKey);
    } else {
      _pinned.remove(peerKey);
      _pinnedOrder.remove(peerKey);
    }
    _conversations.value = _applyPins(_rawConversations);
    unawaited(_saveLocalPins());
    unawaited(_syncPinCloud(peerKey, pin: added));
  }

  Future<File?> _pinsFile() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final safe = _accountId.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
      return File('${dir.path}${Platform.pathSeparator}pinned_chats_$safe.json');
    } catch (_) {
      return null;
    }
  }

  Future<void> _loadLocalPins() async {
    final file = await _pinsFile();
    if (file == null || _disposed) return;
    try {
      if (!await file.exists()) return;
      final raw = jsonDecode(await file.readAsString());
      if (raw is! List || _disposed) return;
      final keys = raw.whereType<String>().where((k) => k.contains(':')).toList();
      if (keys.isEmpty || _pinned.isNotEmpty) return;
      _pinnedOrder
        ..clear()
        ..addAll(keys);
      _pinned
        ..clear()
        ..addAll(keys);
      if (_rawConversations.isNotEmpty) {
        _conversations.value = _applyPins(_rawConversations);
      }
    } catch (_) {
      // 忽略损坏的本地置顶缓存，下次云端同步会覆盖。
    }
  }

  Future<void> _saveLocalPins() async {
    final file = await _pinsFile();
    if (file == null) return;
    try {
      await file.parent.create(recursive: true);
      await file.writeAsString(jsonEncode(_pinnedOrder));
    } catch (_) {
      // 忽略无写权限或测试环境缺少目录的情况。
    }
  }

  Future<void> _syncPinCloud(String peerKey, {required bool pin}) async {
    final parts = peerKey.split(':');
    if (parts.length != 2) return;
    final chatType = int.tryParse(parts[0]);
    final chatId = parts[1];
    if (chatType == null || chatId.isEmpty) return;
    try {
      await client.request(
        pin ? 'addStickyChat' : 'deleteStickyChat',
        {'chatId': chatId, 'chatType': chatType},
      );
    } catch (_) {
      // 离线或临时失败时保留本地置顶状态。
    }
  }

  Future<void> _syncPinsFromCloud() async {
    try {
      final res = await client.request('getStickyChats');
      if (_disposed) return;
      final list = res['sticky'];
      if (list is! List) return;
      final keys = <String>[];
      for (final item in list) {
        if (item is! Map) continue;
        final chatId = (item['chatId'] as String?) ?? '';
        final chatType = (item['chatType'] as num?)?.toInt() ?? 0;
        if (chatId.isNotEmpty && chatType > 0) {
          final key = '$chatType:$chatId';
          if (!keys.contains(key)) keys.add(key);
        }
      }
      _pinnedOrder
        ..clear()
        ..addAll(keys);
      _pinned
        ..clear()
        ..addAll(keys);
      unawaited(_saveLocalPins());
    } catch (_) {
      // 云端置顶列表拉取失败时保留本地缓存的置顶状态。
    }
  }

  List<Conversation> _applyPins(List<Conversation> rows) {
    if (_pinned.isEmpty) return rows;
    final rank = <String, int>{
      for (var i = 0; i < _pinnedOrder.length; i++) _pinnedOrder[i]: i,
    };
    final pinned = <Conversation>[];
    final regular = <Conversation>[];
    for (final row in rows) {
      if (_pinned.contains(row.peer.key)) {
        pinned.add(row);
      } else {
        regular.add(row);
      }
    }
    pinned.sort(
      (a, b) => (rank[a.peer.key] ?? 9999).compareTo(rank[b.peer.key] ?? 9999),
    );
    return [...pinned, ...regular];
  }

  final ChatFolderStore folders;
  final contacts = ValueNotifier<List<ContactGroup>>(ContactGroup.parse([]));
  final chatError = ValueNotifier<String?>(null),
      contactError = ValueNotifier<String?>(null);
  final chatLoading = ValueNotifier<bool>(true),
      contactLoading = ValueNotifier<bool>(true);
  final ValueNotifier<ConnectionStatus?> connection;
  late final StreamSubscription<Map<String, dynamic>> _events;
  Timer? _refreshTimer;
  Timer? _periodicRefreshTimer;
  Duration? _periodicInterval;
  int _periodicTick = 0;

  /// 启动后台定时静默同步（默认每 20 秒），用于批准入群/好友申请后及时拉取新会话与通讯录。
  void startPeriodicRefresh([Duration? interval]) {
    final period = interval ?? _periodicInterval;
    if (_disposed || period == null || period <= Duration.zero) return;
    _periodicRefreshTimer?.cancel();
    _periodicRefreshTimer = Timer.periodic(period, (_) {
      if (_disposed || _refreshing != null) return;
      _periodicTick++;
      unawaited(refresh(force: _periodicTick % 3 == 0, silent: true));
    });
  }
  bool _disposed = false;
  Future<void>? _refreshing;

  /// 只重试当前页面对应的会话。
  Future<void> retryConnection() async {
    await client.request('retryConnection', {'generation': generation});
  }

  Future<void> refresh({bool force = false, bool silent = false}) {
    if (_disposed) return Future.value();
    return _refreshing ??=
        _load(force, silent: silent).whenComplete(() => _refreshing = null);
  }

  Future<void> _load(bool force, {bool silent = false}) async {
    if (!silent) {
      chatError.value = null;
      contactError.value = null;
      chatLoading.value = true;
      contactLoading.value = true;
    }
    try {
      final data = await client.request('getConversations', {'force': force});
      await _syncPinsFromCloud();
      if (!_disposed) {
        _rawConversations = (data['list'] as List<dynamic>? ?? const [])
            .cast<Map<String, dynamic>>()
            .map(Conversation.fromJson)
            .toList(growable: false);
        final next = _applyPins(_rawConversations);
        if (!listEquals(next, _conversations.value)) {
          _conversations.value = next;
        }
      }
    } on ClientError catch (e) {
      if (!_disposed && !silent) chatError.value = e.message;
    } finally {
      if (!_disposed) chatLoading.value = false;
    }
    if (_disposed) return;
    try {
      final data = await client.request('getContacts', {'force': force});
      if (!_disposed) {
        final next = ContactGroup.parse(
          data['list'] as List<dynamic>? ?? const [],
        );
        if (!listEquals(next, contacts.value)) contacts.value = next;
      }
    } on ClientError catch (e) {
      if (!_disposed && !silent) contactError.value = e.message;
    } finally {
      if (!_disposed) contactLoading.value = false;
    }
  }

  void dispose() {
    _disposed = true;
    _events.cancel();
    _refreshTimer?.cancel();
    _periodicRefreshTimer?.cancel();
    for (final n in [
      _conversations,
      contacts,
      chatError,
      contactError,
      chatLoading,
      contactLoading,
      connection,
    ]) {
      n.dispose();
    }
  }
}
