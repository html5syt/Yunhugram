import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../core/client.dart';
import '../../core/connection_status.dart';
import 'models.dart';

/// 列表和连接状态独立通知，推送只触发摘要更新，不重建整个应用。
class HomeController {
  HomeController(
    this.client,
    this.generation, {
    ConnectionStatus? initialConnection,
  }) : connection = ValueNotifier(initialConnection) {
    _events = client.updates.listen((v) {
      if (v['generation'] != generation) return;
      if (v['@type'] == 'updateConnection') {
        connection.value = readConnectionStatus(v);
      }
      if (v['@type'] == 'updateRefresh') {
        _refreshTimer?.cancel();
        _refreshTimer = Timer(const Duration(milliseconds: 300), refresh);
      }
    });
  }
  final CoreClient client;
  final int generation;
  final _conversations = ValueNotifier<List<Conversation>>(const []);
  ValueListenable<List<Conversation>> get conversations => _conversations;
  Map<String, int> _conversationIndices = const {};
  int? conversationIndex(Key key) =>
      key is ValueKey<String> ? _conversationIndices[key.value] : null;
  final contacts = ValueNotifier<List<ContactGroup>>(ContactGroup.parse([]));
  final chatError = ValueNotifier<String?>(null),
      contactError = ValueNotifier<String?>(null);
  final chatLoading = ValueNotifier<bool>(true),
      contactLoading = ValueNotifier<bool>(true);
  final ValueNotifier<ConnectionStatus?> connection;
  late final StreamSubscription<Map<String, dynamic>> _events;
  Timer? _refreshTimer;
  bool _disposed = false;
  Future<void>? _refreshing;

  /// 只重试当前页面对应的会话。
  Future<void> retryConnection() async {
    await client.request('retryConnection', {'generation': generation});
  }

  Future<void> refresh({bool force = false}) {
    if (_disposed) return Future.value();
    return _refreshing ??= _load(force).whenComplete(() => _refreshing = null);
  }

  Future<void> _load(bool force) async {
    chatError.value = null;
    contactError.value = null;
    chatLoading.value = true;
    contactLoading.value = true;
    try {
      final data = await client.request('getConversations', {'force': force});
      if (!_disposed) {
        final next = (data['list'] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .map(Conversation.fromJson)
            .toList(growable: false);
        if (!listEquals(next, _conversations.value)) {
          // 只在数据变化时更新位置，加载提示不需要遍历列表。
          _conversationIndices = {
            for (var i = 0; i < next.length; i++) next[i].peer.key: i,
          };
          _conversations.value = next;
        }
      }
    } on ClientError catch (e) {
      if (!_disposed) chatError.value = e.message;
    } finally {
      if (!_disposed) chatLoading.value = false;
    }
    if (_disposed) return;
    try {
      final data = await client.request('getContacts', {'force': force});
      if (!_disposed) {
        final next = ContactGroup.parse(data['list'] as List<dynamic>);
        if (!listEquals(next, contacts.value)) contacts.value = next;
      }
    } on ClientError catch (e) {
      if (!_disposed) contactError.value = e.message;
    } finally {
      if (!_disposed) contactLoading.value = false;
    }
  }

  void dispose() {
    _disposed = true;
    _events.cancel();
    _refreshTimer?.cancel();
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
