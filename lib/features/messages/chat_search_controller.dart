import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/client.dart';
import '../home/models.dart';
import 'chat_search_bar.dart';
import 'message.dart';

/// 服务端聊天记录搜索返回的单条命中结果（对应 `POST /v1/search/chat-search`）。
class ChatSearchHit {
  const ChatSearchHit({
    required this.id,
    required this.sequence,
    required this.senderName,
    required this.avatarUrl,
    required this.content,
    required this.type,
    required this.timeMs,
    required this.timeText,
  });

  factory ChatSearchHit.fromJson(Map<String, dynamic> m) => ChatSearchHit(
    id: (m['id'] ?? m['msgId'] ?? '').toString(),
    sequence: (m['sequence'] as num?)?.toInt() ?? 0,
    senderName: (m['name'] as String?) ?? '',
    avatarUrl: (m['avatarUrl'] as String?) ?? '',
    content: (m['content'] as String?) ?? '',
    type: (m['type'] ?? '1').toString(),
    timeMs: (m['time'] as num?)?.toInt() ?? 0,
    timeText: (m['timeText'] as String?) ?? '',
  );

  final String id;
  final int sequence;
  final String senderName;
  final String avatarUrl;
  final String content;
  final String type;
  final int timeMs;
  final String timeText;
}

/// 参照 Telegram Desktop `HistoryView::ComposeSearch` 的聊天内全量搜索控制器：
/// 默认不限时间（`time = 9999999999999`），按游标自动向更早消息分页请求服务端搜索接口。
class ChatSearchController extends ChangeNotifier {
  ChatSearchController({
    required this.client,
    required this.peer,
    required this.localMessages,
    this.pageSize = 30,
  });

  static const int maxTimestampMs = 9999999999999;

  final CoreClient client;
  final Peer peer;
  final List<ChatMessage> Function() localMessages;
  final int pageSize;

  final _results = <ChatSearchHit>[];
  final _seenIds = <String>{};
  String _query = '';
  int _activeIndex = 0;
  int _nextTime = maxTimestampMs;
  int _generation = 0;
  bool _loading = false;
  bool _loadingMore = false;
  bool _streaming = false;
  Future<void>? _inFlightPage;
  bool _hasMore = false;
  bool _listExpanded = false;
  bool _disposed = false;
  Timer? _debounce;

  String get query => _query;
  List<ChatSearchHit> get results => List.unmodifiable(_results);
  int get activeIndex => _activeIndex;
  bool get loading => _loading;
  bool get loadingMore => _loadingMore || _streaming;
  bool get streaming => _streaming;
  bool get hasMore => _hasMore;
  bool get listExpanded => _listExpanded;
  ChatSearchHit? get currentHit =>
      (_activeIndex >= 0 && _activeIndex < _results.length)
      ? _results[_activeIndex]
      : null;

  void setListExpanded(bool expanded) {
    if (_listExpanded == expanded) return;
    _listExpanded = expanded;
    notifyListeners();
  }

  /// 更新搜索词：输入时防抖 260ms，按回车提交时立即发起请求。
  void setQuery(
    String raw, {
    bool immediate = false,
    void Function(ChatSearchHit hit)? onFocusHit,
  }) {
    final trimmed = raw.trim();
    _debounce?.cancel();
    if (trimmed == _query && !immediate) return;
    _query = trimmed;
    _generation++;
    _results.clear();
    _seenIds.clear();
    _activeIndex = 0;
    _nextTime = maxTimestampMs;
    _hasMore = false;
    _loadingMore = false;
    _streaming = false;

    if (trimmed.isEmpty) {
      _loading = false;
      _listExpanded = false;
      notifyListeners();
      return;
    }

    _loading = true;
    _listExpanded = true;
    notifyListeners();

    final gen = _generation;
    void run() => unawaited(_fetchPage(gen, initial: true, onFocusHit: onFocusHit));
    if (immediate) {
      run();
    } else {
      _debounce = Timer(const Duration(milliseconds: 260), run);
    }
  }

  /// 清空搜索状态与挂起定时器。
  void clear() {
    _debounce?.cancel();
    _generation++;
    _query = '';
    _results.clear();
    _seenIds.clear();
    _activeIndex = 0;
    _nextTime = maxTimestampMs;
    _loading = false;
    _loadingMore = false;
    _streaming = false;
    _hasMore = false;
    _listExpanded = false;
    notifyListeners();
  }

  /// 选中指定索引的搜索结果。
  ChatSearchHit? selectIndex(int index) {
    if (index < 0 || index >= _results.length) return null;
    _activeIndex = index;
    _listExpanded = false;
    notifyListeners();
    if (_hasMore && index >= _results.length - 5) {
      unawaited(loadMore());
    }
    return _results[index];
  }

  /// 上下切换命中结果（`delta > 0` 向更早翻，`delta < 0` 向更新翻）；
  /// 当接近或越过当前已加载页末尾且服务端仍有更多数据时自动翻页加载。
  Future<ChatSearchHit?> step(int delta) async {
    if (_results.isEmpty) return null;
    final target = _activeIndex + delta;
    if (target >= _results.length && _hasMore) {
      await loadMore();
      if (_disposed) return null;
      if (target < _results.length) {
        _activeIndex = target;
        notifyListeners();
        return _results[_activeIndex];
      }
    }
    final wrapped = (target % _results.length + _results.length) % _results.length;
    _activeIndex = wrapped;
    notifyListeners();
    if (_hasMore && _activeIndex >= _results.length - 5) {
      unawaited(loadMore());
    }
    return _results[_activeIndex];
  }

  /// 按时间游标自动请求下一页更早的聊天记录搜索结果。
  Future<void> loadMore() async {
    if (_disposed || _loading || !_hasMore || _query.isEmpty) {
      return;
    }
    final active = _inFlightPage;
    if (active != null) {
      await active;
      return;
    }
    if (_loadingMore) return;
    _loadingMore = true;
    notifyListeners();
    final fut = _fetchPage(_generation, initial: false);
    _inFlightPage = fut;
    try {
      await fut;
    } finally {
      if (identical(_inFlightPage, fut)) _inFlightPage = null;
    }
  }

  /// 首屏返回后在后台持续向更早时间流式分页拉取全部匹配结果并实时追加到前端，避免用户等待或手动翻页。
  Future<void> _streamOlderPages(int gen) async {
    if (_disposed || gen != _generation || !_hasMore) return;
    _streaming = true;
    notifyListeners();
    try {
      while (!_disposed && gen == _generation && _hasMore && _query.isNotEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 40));
        if (_disposed || gen != _generation || !_hasMore) break;
        final active = _inFlightPage;
        if (active != null) {
          await active;
          continue;
        }
        final fut = _fetchPage(gen, initial: false);
        _inFlightPage = fut;
        try {
          await fut;
        } finally {
          if (identical(_inFlightPage, fut)) _inFlightPage = null;
        }
      }
    } finally {
      if (!_disposed && gen == _generation) {
        _streaming = false;
        notifyListeners();
      }
    }
  }

  Future<void> _fetchPage(
    int gen, {
    required bool initial,
    void Function(ChatSearchHit hit)? onFocusHit,
  }) async {
    final requestTime = initial ? maxTimestampMs : _nextTime;
    try {
      final res = await client.request('searchChatMessages', {
        'chatId': peer.id,
        'chatType': peer.type,
        'word': _query,
        'type': 'all',
        'size': pageSize,
        'time': requestTime,
        'direction': 1,
      });
      if (_disposed || gen != _generation) return;
      final rawList = (res['list'] as List?) ?? const [];
      var added = 0;
      int? pageMinTime;
      for (final row in rawList) {
        if (row is! Map) continue;
        final hit = ChatSearchHit.fromJson(Map<String, dynamic>.from(row));
        if (hit.id.isEmpty) continue;
        if (hit.timeMs > 0) {
          pageMinTime = pageMinTime == null
              ? hit.timeMs
              : (hit.timeMs < pageMinTime ? hit.timeMs : pageMinTime);
        }
        if (_seenIds.add(hit.id)) {
          _results.add(hit);
          added++;
        }
      }
      final serverNext = (res['nextTime'] as num?)?.toInt() ?? 0;
      final computedNext = serverNext > 0
          ? serverNext
          : (pageMinTime != null && pageMinTime > 1 ? pageMinTime - 1 : 0);
      final serverHasMore = res['hasMore'] == true;
      final canAdvance =
          computedNext > 0 && computedNext < requestTime && added > 0;
      _nextTime = canAdvance ? computedNext : 0;
      _hasMore = serverHasMore && canAdvance;
      _loading = false;
      _loadingMore = false;
      notifyListeners();
      if (initial && _results.isNotEmpty) {
        onFocusHit?.call(_results.first);
      }
      if (initial && _hasMore && !_streaming) {
        unawaited(_streamOlderPages(gen));
      }
    } on ClientError {
      if (_disposed || gen != _generation) return;
      if (initial) {
        _fallbackToLocal(onFocusHit: onFocusHit);
      } else {
        _hasMore = false;
        _loadingMore = false;
        notifyListeners();
      }
    }
  }

  void _fallbackToLocal({void Function(ChatSearchHit hit)? onFocusHit}) {
    final msgs = localMessages();
    final indices = findChatMessageMatches(msgs, _query);
    for (final idx in indices) {
      final m = msgs[idx];
      if (_seenIds.add(m.id)) {
        _results.add(
          ChatSearchHit(
            id: m.id,
            sequence: m.sequence,
            senderName: m.sender,
            avatarUrl: m.senderAvatar,
            content: m.markdown ?? m.text,
            type: '1',
            timeMs: m.sentAt.millisecondsSinceEpoch,
            timeText: m.time,
          ),
        );
      }
    }
    _hasMore = false;
    _loading = false;
    _loadingMore = false;
    notifyListeners();
    if (_results.isNotEmpty) {
      onFocusHit?.call(_results.first);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    super.dispose();
  }
}
