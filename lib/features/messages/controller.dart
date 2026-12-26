import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../../core/client.dart';
import '../../core/ui_sounds.dart';
import '../home/models.dart';
import 'bubbles/chat_markdown.dart';
import 'info/group_roles.dart';
import 'history/history_rows.dart';
import 'message.dart';
import '../../ui/composer/markdown_controller.dart';
import 'attachment_kind.dart';
import 'bots/bot_command.dart';
import 'media/file_uploads.dart';
import 'voice/voice_playback.dart';

part 'controller_actions.dart';

/// 按消息编号合并历史记录。刷新时更新已有消息，不重复添加。
class MessageController extends ChangeNotifier {
  MessageController(
    this.client,
    this.peer,
    this.generation, {
    this.antiRecall,
  }) {
    _events = client.updates.listen((e) {
      if (e['generation'] != generation) return;
      final type = e['@type'];
      if (type == 'updateRefresh') {
        _timer?.cancel();
        _timer = Timer(const Duration(milliseconds: 350), load);
        if (_offlineQueue.isNotEmpty) unawaited(_flushOfflineQueue());
      } else if (type == 'updateConnection' && e['state'] == 'connected') {
        if (_offlineQueue.isNotEmpty) unawaited(_flushOfflineQueue());
      } else if (type == 'updateUploadProgress') {
        final id = e['uploadId'] as String?;
        final sent = (e['sent'] as num?)?.toInt() ?? 0;
        final total = (e['total'] as num?)?.toInt() ?? 0;
        if (id != null && id.isNotEmpty) {
          ChatFileUploads.instance.update(id, sent, total);
        }
      }
    });
  }
  final CoreClient client;
  final Peer peer;
  final int generation;
  final bool Function()? antiRecall;
  final ValueNotifier<List<String>> _liveRecalledIds =
      ValueNotifier<List<String>>(const []);
  ValueListenable<List<String>> get liveRecalledIds => _liveRecalledIds;
  List<ChatMessage> messages = const [];
  final List<ChatMessage> _pending = <ChatMessage>[];
  final Map<String, Map<String, dynamic>> _offlineQueue =
      <String, Map<String, dynamic>>{};
  bool _flushingOffline = false;
  int _localSeq = 0;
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
  bool get loadedLatest => _loadedLatest;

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

  /// 首次打开会话（尤其是独立对话窗口）时并行读取本地缓存记录，避免首帧等待网络返回。
  Future<void> primeLocal() async {
    if (_disposed || _loadedLatest || messages.isNotEmpty) return;
    final keepRecalled = antiRecall?.call() ?? false;
    try {
      final localData = await client.request('getLocalMessages', {
        'chatId': peer.id,
        'chatType': peer.type,
      });
      if (_disposed || _loadedLatest || messages.isNotEmpty) return;
      final rows = (localData['list'] as List?)?.cast<Map<String, dynamic>>();
      if (rows == null || rows.isEmpty) return;
      final parsed = <ChatMessage>[];
      for (final row in rows) {
        final message = parseChatMessage(row, local: true);
        if (message.recalled && !keepRecalled) continue;
        parsed.add(message);
      }
      if (parsed.isEmpty) return;
      parsed.sort((a, b) => b.sequence.compareTo(a.sequence));
      messages = _pending.isEmpty
          ? parsed
          : <ChatMessage>[..._pending, ...parsed];
      _historyRows = HistoryRows(messages);
      notifyListeners();
    } catch (_) {
      // 缓存缺失或测试替身未实现本地缓存命令时直接等待网络读取。
    }
  }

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
      final keepRecalled = antiRecall?.call() ?? false;
      final data = await client.request('getMessages', {
        'chatId': peer.id,
        'chatType': peer.type,
        'antiRecall': keepRecalled,
        if (older && _loadedLatest && messages.isNotEmpty)
          'before': messages.last.id,
        if (!_loadedLatest) 'includeOffline': true,
        if (older || !_loadedLatest) 'includeArchive': true,
      });
      if (_disposed) return;
      final offline = data['offline'] as String?;
      final byId = {
        if (_loadedLatest || offline != null)
          for (final m in messages)
            if (!m.pending) m.id: m,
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
        final recalledRow = ((row['recallTimestamp'] as num?) ?? 0) > 0;
        if (recalledRow && !keepRecalled) continue;
        final kind = row['contentType'];
        final content = row['content'] as Map?;
        final rawText = (content?['text'] as String?) ?? '';
        final postTitle = ((content?['postTitle'] as String?) ?? '').trim();
        final postBody = ((content?['postContent'] as String?) ?? '').trim();
        final postType = ((content?['postContentType'] as String?) ?? '').trim();
        final isPost = kind == 6;
        final candidate = isPost
            ? (postTitle.isNotEmpty && postBody.isNotEmpty
                  ? '# $postTitle\n\n$postBody'
                  : (postBody.isNotEmpty
                        ? postBody
                        : (postTitle.isNotEmpty ? postTitle : rawText)))
            : rawText;
        final isMd =
            kind == 3 ||
            (isPost &&
                (postType == '2' ||
                    postTitle.isNotEmpty ||
                    looksLikeChatMarkdown(candidate)));
        if (!isMd || candidate.isEmpty) continue;
        final id = row['msgId'] as String;
        if (byId[id]?.markdown != candidate) {
          newMarkdown[id] = candidate;
        }
      }
      final totalMdChars = newMarkdown.values.fold<int>(
        0,
        (sum, v) => sum + v.length,
      );
      // 常规单页会话内小批 Markdown 直接同步提取预览，避免每次进聊天页都拉起后台隔离线程导致首帧卡顿。
      final previews = newMarkdown.isEmpty
          ? const <String, String>{}
          : (newMarkdown.length <= 24 && totalMdChars <= 12000)
          ? chatMarkdownPreviews(newMarkdown)
          : await compute(chatMarkdownPreviews, newMarkdown);
      if (_disposed) return;
      final lastSequence = messages.firstOrNull?.sequence;
      final isLatestUpdate = !older && _loadedLatest;
      var animateWallpaper = false;
      final newlyRecalled = <String>[];
      for (final (:row, :local) in entries) {
        final id = row['msgId'] as String;
        if (local && byId.containsKey(id)) continue;
        final previous = byId[id];
        var message = parseChatMessage(
          row,
          local: local,
          markdownPreview: previews[id] ?? previous?.text,
        );
        final isRecallPlaceholder =
            message.media == null &&
            message.a2ui == null &&
            _looksLikeRecallPlaceholder(message.text);
        if (message.recalled || (isRecallPlaceholder && previous != null)) {
          if (!keepRecalled) {
            if (previous != null && !previous.recalled) {
              newlyRecalled.add(id);
            }
            byId.remove(id);
            continue;
          }
          final previousHasOriginal =
              previous != null &&
              (previous.media != null ||
                  previous.a2ui != null ||
                  previous.html != null ||
                  (previous.text.trim().isNotEmpty &&
                      !_looksLikeRecallPlaceholder(previous.text)));
          if (previousHasOriginal &&
              (!previous.recalled ||
                  isRecallPlaceholder ||
                  (message.text.trim().isEmpty &&
                      message.media == null &&
                      message.a2ui == null))) {
            message = (
              id: message.id,
              sequence: message.sequence,
              sentAt: message.sentAt,
              day: message.day,
              time: message.time,
              text: previous.text,
              markdown: previous.markdown,
              html: previous.html,
              media: previous.media,
              buttons: previous.buttons,
              a2ui: previous.a2ui,
              senderId: previous.senderId.isNotEmpty
                  ? previous.senderId
                  : message.senderId,
              senderAvatar: previous.senderAvatar.isNotEmpty
                  ? previous.senderAvatar
                  : message.senderAvatar,
              sender: previous.sender.isNotEmpty
                  ? previous.sender
                  : message.sender,
              senderTags: previous.senderTags.isNotEmpty
                  ? previous.senderTags
                  : message.senderTags,
              quoteId: previous.quoteId,
              quoteText: previous.quoteText,
              quoteImage: previous.quoteImage,
              edited: previous.edited,
              outgoing: previous.outgoing,
              recalled: true,
              supported: previous.supported,
              pending: false,
              uploadId: null,
              call: null,
              sticker: null,
            );
          }
        }
        animateWallpaper |=
            isLatestUpdate &&
            !local &&
            message.outgoing &&
            (lastSequence == null || message.sequence > lastSequence) &&
            previous == null;
        byId[message.id] = message;
      }
      if (!keepRecalled) {
        byId.removeWhere((_, m) => m.recalled);
      }
      if (newlyRecalled.isNotEmpty) {
        _liveRecalledIds.value = newlyRecalled;
      }
      final sorted = byId.values.toList()
        ..sort((a, b) => b.sequence.compareTo(a.sequence));
      final next = _pending.isEmpty
          ? sorted
          : <ChatMessage>[..._pending, ...sorted];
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

  /// 按服务端消息编号与序号拉取该条历史消息的上下文并并入当前会话列表，供全量搜索快速定位旧消息。
  Future<int> loadAround(String msgId, int sequence) async {
    if (_disposed || msgId.isEmpty) return -1;
    final existing = messages.indexWhere((m) => m.id == msgId);
    if (existing >= 0) return existing;
    try {
      final keepRecalled = antiRecall?.call() ?? false;
      final data = await client.request('getMessagesAround', {
        'chatId': peer.id,
        'chatType': peer.type,
        'msgId': msgId,
        'sequence': sequence,
        'beforeSize': 15,
        'afterSize': 15,
      });
      if (_disposed) return -1;
      final rows =
          (data['list'] as List<dynamic>? ?? const []).cast<Map<String, dynamic>>();
      if (rows.isEmpty) return -1;
      final byId = {
        for (final m in messages)
          if (!m.pending) m.id: m,
      };
      for (final row in rows) {
        final msg = parseChatMessage(row, local: false);
        if (msg.recalled && !keepRecalled) continue;
        byId[msg.id] = msg;
      }
      final sorted = byId.values.toList()
        ..sort((a, b) => b.sequence.compareTo(a.sequence));
      final next = _pending.isEmpty
          ? sorted
          : <ChatMessage>[..._pending, ...sorted];
      if (!listEquals(next, messages)) {
        messages = next;
        _historyRows = HistoryRows(next);
        notifyListeners();
      }
      return messages.indexWhere((m) => m.id == msgId);
    } on ClientError {
      return -1;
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

  void _addPending(ChatMessage item) {
    _pending.insert(0, item);
    final server = messages.where((m) => !m.pending);
    messages = <ChatMessage>[..._pending, ...server];
    _historyRows = HistoryRows(messages);
    notifyListeners();
  }

  void _removePending(String id) {
    final before = _pending.length;
    _pending.removeWhere((m) => m.id == id);
    if (_pending.length == before) return;
    final server = messages.where((m) => !m.pending);
    messages = <ChatMessage>[..._pending, ...server];
    _historyRows = HistoryRows(messages);
    if (!_disposed) notifyListeners();
  }

  ChatMessage _buildPendingMessage({
    required String id,
    String text = '',
    String? markdown,
    ChatMedia? media,
    String quoteId = '',
    String quoteText = '',
    Uri? quoteImage,
    String? uploadId,
  }) {
    final now = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    final topSeq = messages.firstOrNull?.sequence ?? 0;
    return (
      id: id,
      sequence: topSeq + 100000 + (++_localSeq),
      sentAt: now,
      day: now.year * 10000 + now.month * 100 + now.day,
      time: '${two(now.hour)}:${two(now.minute)}',
      text: text,
      markdown: markdown,
      html: null,
      media: media,
      buttons: '',
      a2ui: null,
      senderId: '',
      senderAvatar: '',
      sender: '',
      senderTags: '',
      quoteId: quoteId,
      quoteText: quoteText,
      quoteImage: quoteImage,
      edited: false,
      outgoing: true,
      recalled: false,
      supported: true,
      pending: true,
      uploadId: uploadId,
      call: null,
      sticker: null,
    );
  }

  /// 云湖没有合并相册的发送格式，按选取顺序逐条发送，同时在气泡内实时展示上传圆环进度。
  Future<bool> sendAttachments(List<ChatAttachment> items) async {
    if (_disposed || sending.value || items.isEmpty) return false;
    sending.value = true;
    var completed = 0;
    final tracked = <(String pendingId, String uploadId)>[];
    try {
      for (final item in items) {
        if (_disposed) break;
        final file = File(item.path);
        final fileName = item.path
            .split(RegExp(r'[/\\]'))
            .where((p) => p.isNotEmpty)
            .lastOrNull ?? '';
        var fileBytes = 0;
        try {
          fileBytes = await file.length();
        } catch (_) {}
        final uploadId = 'up_${DateTime.now().microsecondsSinceEpoch}_${++_localSeq}';
        final pendingId = 'local_$uploadId';
        ChatFileUploads.instance.start(
          id: uploadId,
          kind: item.kind,
          localPath: item.path,
          name: fileName,
          total: fileBytes,
        );
        tracked.add((pendingId, uploadId));
        _addPending(
          _buildPendingMessage(
            id: pendingId,
            text: fileName,
            uploadId: uploadId,
            media: (
              kind: item.kind,
              uri: null,
              name: fileName,
              seconds: item.duration ?? 0,
              bytes: fileBytes,
              aspect: item.kind == ChatAttachmentKind.image ? 1.35 : null,
            ),
          ),
        );
        try {
          await client.request('sendChatAttachment', {
            'generation': generation,
            'chatId': peer.id,
            'chatType': peer.type,
            'mediaKind': item.kind.name,
            'path': item.path,
            'uploadId': uploadId,
            'duration': ?item.duration,
          });
          completed++;
        } catch (_) {
          ChatFileUploads.instance.markFailed(uploadId);
          rethrow;
        }
      }
      return completed > 0;
    } finally {
      try {
        if (!_disposed && completed > 0) await load();
      } finally {
        for (final (pendingId, uploadId) in tracked) {
          ChatFileUploads.instance.finish(uploadId);
          _removePending(pendingId);
        }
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
    Uri? parentImage,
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
    final isMarkdown = commandForm == null && hasMarkdownFormatting(text);
    final pendingId = commandForm == null
        ? 'local_msg_${DateTime.now().microsecondsSinceEpoch}_${++_localSeq}'
        : null;
    if (pendingId != null) {
      _addPending(
        _buildPendingMessage(
          id: pendingId,
          text: text,
          markdown: isMarkdown ? text : null,
          quoteId: parentId ?? '',
          quoteText: parentText ?? '',
          quoteImage: parentImage,
        ),
      );
    }
    final payload = <String, dynamic>{
      'chatId': peer.id,
      'chatType': peer.type,
      'text': text,
      if (isMarkdown) 'contentType': 3,
      if (isMarkdown) 'markdown': true,
      'commandId': ?commandId,
      'commandForm': ?commandForm,
      if (parentId != null && parentId.isNotEmpty) 'parentId': parentId,
      if (parentText != null && parentText.isNotEmpty)
        'parentText': parentText,
      if (parentImage != null) 'parentImgUrl': parentImage.toString(),
      if (atIds != null && atIds.isNotEmpty) 'atIds': atIds,
      if (commandId != null) 'generation': generation,
    };
    try {
      await client.request('sendMessage', payload);
      unawaited(TgUiSounds.instance.playMessageSent());
      await load();
      if (pendingId != null) {
        _offlineQueue.remove(pendingId);
        _removePending(pendingId);
      }
      return true;
    } on ClientError catch (e) {
      if (pendingId != null && e.kind == 'network') {
        // 断网发送时保留待发气泡与时钟图标，网络恢复后自动重发并在成功后隐藏状态标记。
        _offlineQueue[pendingId] = payload;
      } else if (pendingId != null) {
        _removePending(pendingId);
      }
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

  Future<void> _flushOfflineQueue() async {
    if (_disposed || _flushingOffline || _offlineQueue.isEmpty) return;
    _flushingOffline = true;
    var sentAny = false;
    try {
      final entries = _offlineQueue.entries.toList(growable: false);
      for (final entry in entries) {
        if (_disposed) break;
        try {
          await client.request('sendMessage', entry.value);
          _offlineQueue.remove(entry.key);
          _removePending(entry.key);
          sentAny = true;
        } on ClientError catch (e) {
          if (e.kind == 'network') break;
          _offlineQueue.remove(entry.key);
          _removePending(entry.key);
        }
      }
      if (sentAny && !_disposed) {
        await load();
      }
    } finally {
      _flushingOffline = false;
    }
  }

  /// 清空当前会话列表中全部已标记撤回的消息（用于隐私设置中的一键清理）。
  void purgeRecalledLocal() {
    if (_disposed) return;
    final next = messages.where((m) => !m.recalled).toList(growable: false);
    if (next.length == messages.length) return;
    messages = next;
    _historyRows = HistoryRows(next);
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _events.cancel();
    sending.dispose();
    voice.dispose();
    _wallpaperUpdates.dispose();
    _liveRecalledIds.dispose();
    _timer?.cancel();
    super.dispose();
  }
}

bool _looksLikeRecallPlaceholder(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return false;
  return text.contains('撤回一条消息') ||
      text.contains('撤回了一条消息') ||
      text.endsWith('recalled a message') ||
      text == '该消息已撤回' ||
      text == '此消息已撤回';
}
