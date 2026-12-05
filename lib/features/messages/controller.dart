import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../../core/client.dart';
import '../home/models.dart';
import 'bubbles/chat_markdown.dart';
import 'info/group_roles.dart';
import 'history/history_rows.dart';
import 'message.dart';
import 'attachment_kind.dart';
import 'bots/bot_command.dart';
import 'voice/voice_playback.dart';

part 'controller_actions.dart';

/// 按消息编号合并历史记录。刷新时更新已有消息，不重复添加。
class MessageController extends ChangeNotifier {
  MessageController(this.client, this.peer, this.generation) {
    _events = client.updates.listen((e) {
      if (e['@type'] == 'updateRefresh' && e['generation'] == generation) {
        _timer?.cancel();
        _timer = Timer(const Duration(milliseconds: 350), load);
      }
    });
  }
  final CoreClient client;
  final Peer peer;
  final int generation;
  List<ChatMessage> messages = const [];
  HistoryRows _historyRows = HistoryRows(const []);
  HistoryRows get historyRows => _historyRows;
  GroupRoles? groupRoles;
  int? groupHeadcount;
  int groupPermission = 0;
  Map<String, dynamic>? groupInfo;
  bool get canManageGroup => groupPermission == 2 || groupPermission == 100;
  bool get isGroupOwner => groupPermission == 100;
  final sending = ValueNotifier(false);
  final voice = ChatVoicePlayback();
  final _wallpaperUpdates = ValueNotifier(0);
  bool _loadedLatest = false;

  /// 只有首次读取之后出现新的本人消息，才通知壁纸换色。
  Listenable get wallpaperUpdates => _wallpaperUpdates;

  bool loading = false, hasMore = false;
  String? error;
  bool _disposed = false;
  bool _failedOlder = false, _refreshQueued = false;
  Future<void>? _pendingLoad;
  late final StreamSubscription<Map<String, dynamic>> _events;
  Timer? _timer;
  void _notify() => notifyListeners();
  Future<void> retry() => load(older: _failedOlder);

  Future<void> load({bool older = false}) {
    if (_disposed) return Future<void>.value();
    if (_pendingLoad case final active?) {
      // 当前读取结束后再刷新。等待期间重复收到的刷新请求合并为一次。
      if (!older) _refreshQueued = true;
      return active;
    }
    return _pendingLoad = Future<void>.microtask(() async {
      try {
        if (_disposed) return;
        await _loadPage(older: older);
        while (_refreshQueued && !_disposed) {
          _refreshQueued = false;
          await _loadPage(older: false);
        }
      } finally {
        _pendingLoad = null;
      }
    });
  }

  Future<void> _loadPage({required bool older}) async {
    loading = true;
    final hadError = error != null;
    error = null;
    if (messages.isEmpty || hadError) notifyListeners();
    final wasEmpty = messages.isEmpty;
    var changed = false;
    try {
      final data = await client.request('getMessages', {
        'chatId': peer.id,
        'chatType': peer.type,
        if (older && _loadedLatest && messages.isNotEmpty)
          'before': messages.last.id,
        if (!_loadedLatest) 'includeOffline': true,
        if (older || !_loadedLatest) 'includeArchive': true,
      });
      if (_disposed) return;
      final offline = data['offline'] as String?;
      final byId = {
        if (_loadedLatest || offline != null)
          for (final m in messages) m.id: m,
      };
      final rows = (data['list'] as List<dynamic>).cast<Map<String, dynamic>>();
      final archived = (data['archive'] as List?)?.cast<Map<String, dynamic>>();
      int? oldest;
      if (offline == null && archived != null && archived.isNotEmpty) {
        oldest = _loadedLatest ? messages.lastOrNull?.sequence : null;
        for (final row in rows) {
          final sequence = (row['msgSeq'] as num).toInt();
          if (oldest == null || sequence < oldest) oldest = sequence;
        }
      }
      final entries = [
        for (final row in rows) (row: row, local: false),
        if (archived != null)
          for (final row in archived)
            if (oldest == null || (row['msgSeq'] as num) < oldest)
              (row: row, local: true),
      ];
      final newMarkdown = <String, String>{};
      for (final (:row, local: _) in entries) {
        if (row['contentType'] != 3 || (row['recallTimestamp'] as num) > 0) {
          continue;
        }
        final text = (row['content'] as Map?)?['text'];
        final id = row['msgId'] as String;
        if (text is String && byId[id]?.markdown != text) {
          newMarkdown[id] = text;
        }
      }
      final previews = newMarkdown.isEmpty
          ? const <String, String>{}
          : await compute(chatMarkdownPreviews, newMarkdown);
      if (_disposed) return;
      final lastSequence = messages.firstOrNull?.sequence;
      final isLatestUpdate = !older && _loadedLatest;
      var animateWallpaper = false;
      for (final (:row, :local) in entries) {
        final id = row['msgId'] as String;
        if (local && byId.containsKey(id)) continue;
        final message = parseChatMessage(
          row,
          local: local,
          markdownPreview: previews[id] ?? byId[id]?.text,
        );
        animateWallpaper |=
            isLatestUpdate &&
            !local &&
            message.outgoing &&
            (lastSequence == null || message.sequence > lastSequence) &&
            !byId.containsKey(message.id);
        byId[message.id] = message;
      }
      final next = byId.values.toList()
        ..sort((a, b) => b.sequence.compareTo(a.sequence));
      if (!listEquals(next, messages)) {
        changed = true;
        messages = next;
        _historyRows = HistoryRows(next);
      }
      // 已到历史末尾时，刷新新消息不会重新启用历史翻页。
      if (older || !_loadedLatest) {
        final nextHasMore = data['hasMore'] == true;
        changed |= hasMore != nextHasMore;
        hasMore = nextHasMore;
      }
      if (offline != null) {
        error = offline;
        _failedOlder = false;
        changed = true;
      } else if (!older) {
        _loadedLatest = true;
      }
      if (animateWallpaper) _wallpaperUpdates.value++;
    } on ClientError catch (e) {
      error = e.message;
      _failedOlder = older;
      changed = true;
    } finally {
      loading = false;
      if (!_disposed && (changed || wasEmpty)) notifyListeners();
    }
  }

  Future<void> loadGroupRoles() async {
    if (_disposed || peer.type != 2) return;
    try {
      final result = await client.request('getGroupInfo', {'chatId': peer.id});
      if (_disposed) return;
      if (result['group'] case final Map<String, dynamic> group) {
        groupInfo = group;
        groupRoles = GroupRoles(group);
        groupPermission = (group['permissionLevel'] as num?)?.toInt() ?? 0;
        final count = (group['headcount'] as num?)?.toInt();
        if (count != null && count > 0) groupHeadcount = count;
        notifyListeners();
      }
    } on ClientError {
      // 群资料暂不可用时不猜测管理员身份。
    }
  }

  Future<bool> sendVoice(String path, int seconds) => sendAttachments([
    (kind: ChatAttachmentKind.audio, path: path, duration: seconds),
  ]);

  /// 云湖没有合并相册的发送格式，按选取顺序逐条发送，只刷新一次。
  Future<bool> sendAttachments(List<ChatAttachment> items) async {
    if (_disposed || sending.value || items.isEmpty) return false;
    sending.value = true;
    var completed = 0;
    try {
      for (final item in items) {
        if (_disposed) break;
        await client.request('sendChatAttachment', {
          'generation': generation,
          'chatId': peer.id,
          'chatType': peer.type,
          'mediaKind': item.kind.name,
          'path': item.path,
          'duration': ?item.duration,
        });
        completed++;
      }
      return completed > 0;
    } finally {
      try {
        if (!_disposed && completed > 0) await load();
      } finally {
        if (!_disposed) sending.value = false;
      }
    }
  }

  Future<List<ChatBotCommand>> loadBotCommands() async {
    final result = await client.request('getBotCommands', {
      'chatId': peer.id,
      'chatType': peer.type,
      'generation': generation,
    });
    return (result['commands'] as List? ?? const [])
        .cast<Map<String, dynamic>>()
        .map(ChatBotCommand.fromJson)
        .toList(growable: false);
  }

  Future<bool> sendSticker({
    required String image,
    String expressionId = '',
    int stickerItemId = 0,
    int stickerPackId = 0,
    String? parentId,
  }) async {
    if (_disposed || sending.value || image.isEmpty) return false;
    sending.value = true;
    try {
      await client.request('sendSticker', {
        'chatId': peer.id,
        'chatType': peer.type,
        'image': image,
        if (expressionId.isNotEmpty) 'expressionId': expressionId,
        if (stickerItemId > 0) 'stickerItemId': stickerItemId,
        if (stickerPackId > 0) 'stickerPackId': stickerPackId,
        if (parentId != null && parentId.isNotEmpty) 'parentId': parentId,
      });
      await load();
      return true;
    } on ClientError catch (e) {
      if (!_disposed) {
        error = e.message;
        _failedOlder = false;
        notifyListeners();
      }
      return false;
    } finally {
      if (!_disposed) sending.value = false;
    }
  }

  Future<bool> send(
    String text, {
    int? commandId,
    Map<String, Object>? commandForm,
    String? parentId,
    String? parentText,
    List<String>? atIds,
  }) async {
    if (_disposed ||
        sending.value ||
        (commandForm == null && text.trim().isEmpty)) {
      return false;
    }
    sending.value = true;
    if (error != null) {
      error = null;
      notifyListeners();
    }
    try {
      await client.request('sendMessage', {
        'chatId': peer.id,
        'chatType': peer.type,
        'text': text,
        'commandId': ?commandId,
        'commandForm': ?commandForm,
        if (parentId != null && parentId.isNotEmpty) 'parentId': parentId,
        if (parentText != null && parentText.isNotEmpty)
          'parentText': parentText,
        if (atIds != null && atIds.isNotEmpty) 'atIds': atIds,
        if (commandId != null) 'generation': generation,
      });
      await load();
      return true;
    } on ClientError catch (e) {
      if (!_disposed) {
        error = e.message;
        _failedOlder = false;
        notifyListeners();
      }
      return false;
    } finally {
      if (!_disposed) sending.value = false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _events.cancel();
    sending.dispose();
    voice.dispose();
    _wallpaperUpdates.dispose();
    _timer?.cancel();
    super.dispose();
  }
}
