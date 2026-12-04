part of 'search.dart';

/// 桌面对象搜索先画最近会话，再单列云湖返回的其他对象。
class _DesktopSearchView extends StatefulWidget {
  const _DesktopSearchView({
    required this.search,
    required this.strings,
    required this.local,
    required this.onOpen,
    required this.selected,
  });

  final HomeSearch search;
  final Strings strings;
  final List<Conversation> local;
  final ValueChanged<Peer> onOpen;
  final String? selected;

  @override
  State<_DesktopSearchView> createState() => _DesktopSearchViewState();
}

class _DesktopSearchViewState extends State<_DesktopSearchView> {
  late final _calendar = DesktopShortCalendar(
    defaultTargetPlatform,
    WidgetsBinding.instance.platformDispatcher.locale,
  );

  final _highlight = ValueNotifier<String?>(null);
  final _scroll = ScrollController(keepScrollOffset: false);
  List<Conversation> _local = const [];
  List<Peer> _remote = const [];
  Map<String, int> _indices = const {};
  late String _query;
  double _rowHeight = 0, _sectionHeight = 0;

  @override
  void initState() {
    super.initState();
    _bind(widget.search);
  }

  @override
  void didUpdateWidget(_DesktopSearchView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.search == widget.search) return;
    _unbind(oldWidget.search);
    _clearHighlight();
    _bind(widget.search);
  }

  void _bind(HomeSearch search) {
    _query = search.query;
    search._desktopKeys = _handleKey;
    search.addListener(_searchChanged);
  }

  void _unbind(HomeSearch search) {
    if (search._desktopKeys == _handleKey) search._desktopKeys = null;
    search.removeListener(_searchChanged);
  }

  void _clearHighlight() => _highlight.value = null;

  void _searchChanged() {
    final query = widget.search.query;
    if (_query == query) return;
    _query = query;
    _clearHighlight();
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  int get _count => _local.length + _remote.length;

  Peer _peerAt(int index) => index < _local.length
      ? _local[index].peer
      : _remote[index - _local.length];

  int get _cursor => _indices[_highlight.value] ?? -1;

  /// 保留编辑焦点，使用与鼠标悬停相同的颜色标记当前行。
  KeyEventResult _handleKey(KeyEvent event) {
    final keyboard = HardwareKeyboard.instance;
    if (event is KeyUpEvent ||
        keyboard.isControlPressed ||
        keyboard.isShiftPressed ||
        keyboard.isAltPressed ||
        keyboard.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      if (event is KeyDownEvent) {
        final selected = _cursor;
        if (selected >= 0) {
          widget.onOpen(_peerAt(selected));
        } else if (_local.isNotEmpty) {
          widget.onOpen(_local.first.peer);
        } else {
          widget.search._submitPending();
        }
      }
      return KeyEventResult.handled;
    }
    if (!_scroll.hasClients || _count == 0) return KeyEventResult.ignored;
    final position = _scroll.position;
    final page = (position.viewportDimension / _rowHeight).floor().clamp(
      1,
      _count,
    );
    final delta = switch (key) {
      LogicalKeyboardKey.arrowUp => -1,
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.pageUp => -page,
      LogicalKeyboardKey.pageDown => page,
      _ => 0,
    };
    if (delta == 0) return KeyEventResult.ignored;
    final selected = _cursor;
    final next = selected < 0 ? 0 : (selected + delta).clamp(0, _count - 1);
    _highlight.value = _peerAt(next).key;
    _reveal(next, position);
    return KeyEventResult.handled;
  }

  /// 首个全局结果连同它的分组标题一起滚入视口。
  void _reveal(int index, ScrollPosition position) {
    final rowTop =
        index * _rowHeight + (index >= _local.length ? _sectionHeight : 0);
    final top = index == _local.length ? rowTop - _sectionHeight : rowTop;
    final bottom = rowTop + _rowHeight;
    final offset = position.pixels;
    final target = top < offset
        ? top
        : bottom > offset + position.viewportDimension
        ? bottom - position.viewportDimension
        : offset;
    if (target != offset) {
      _scroll.jumpTo(
        target.clamp(position.minScrollExtent, position.maxScrollExtent),
      );
    }
  }

  @override
  void dispose() {
    _unbind(widget.search);
    _scroll.dispose();
    _highlight.dispose();
    super.dispose();
  }

  static final _wordBreak = RegExp(r'[\s\p{P}\p{S}]+', unicode: true);

  /// 本地匹配对象名称和备注。输入中的每个词都须匹配词首。
  static bool _matches(Peer peer, List<String> queryWords) {
    if (queryWords.isEmpty) return true;
    final words = '${peer.title} ${peer.name}'.toLowerCase().split(_wordBreak);
    return queryWords.every(
      (query) => words.any((word) => word.startsWith(query)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final search = widget.search;
    final strings = widget.strings;
    final extent = _rowHeight = TgListCell.extent(context);
    _sectionHeight = TgSectionRow.desktopSearchExtent(
      MediaQuery.textScalerOf(context),
    );
    return ListenableBuilder(
      listenable: search,
      builder: (context, _) {
        final words = search.query
            .toLowerCase()
            .split(_wordBreak)
            .where((word) => word.isNotEmpty)
            .toList(growable: false);
        // 暂未添加桌面搜索建议与历史，空关键词时展示最近会话。
        final local = _local = [
          for (final row in widget.local)
            if (_matches(row.peer, words)) row,
        ];
        final indices = _indices = {
          for (var i = 0; i < local.length; i++) local[i].peer.key: i,
        };
        final remote = _remote = <Peer>[];
        for (final peer in search.peers) {
          if (indices.containsKey(peer.key)) continue;
          indices[peer.key] = local.length + remote.length;
          remote.add(peer);
        }
        if (_cursor < 0) _clearHighlight();
        final now = DateTime.now();
        return LoadState(
          palette: palette,
          strings: strings,
          loading: search.loading,
          error: search.error,
          emptyLabel: 'noResults',
          isEmpty: local.isEmpty && remote.isEmpty,
          onRetry: () => search.change(search.query),
          child: MouseRegion(
            onHover: (_) => _clearHighlight(),
            child: CustomScrollView(
              controller: _scroll,
              primary: false,
              slivers: [
                SliverFixedExtentList.builder(
                  itemExtent: extent,
                  itemCount: local.length,
                  itemBuilder: (context, index) {
                    final row = local[index];
                    return homeConversationCell(
                      row,
                      time: desktopDialogDateLabel(
                        strings,
                        row.sentAt,
                        now,
                        shortDate: _calendar.date,
                        shortTime: _calendar.time,
                      ),
                      selected: widget.selected == row.peer.key,
                      keyboardSelection: _highlight,
                      onTap: () => widget.onOpen(row.peer),
                    );
                  },
                ),
                if (remote.isNotEmpty) ...[
                  SliverToBoxAdapter(
                    child: TgSectionRow(
                      title: strings('globalSearchResults'),
                      style: TgSectionStyle.desktopSearch,
                    ),
                  ),
                  SliverFixedExtentList.builder(
                    itemExtent: extent,
                    itemCount: remote.length,
                    itemBuilder: (context, index) {
                      final peer = remote[index];
                      return TgListCell(
                        key: ValueKey(peer.key),
                        id: peer.key,
                        title: peer.title,
                        subtitle: '',
                        avatar: peer.avatar,
                        desktopKind: desktopKindOf(peer),
                        selected: widget.selected == peer.key,
                        keyboardSelection: _highlight,
                        onTap: () => widget.onOpen(peer),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
