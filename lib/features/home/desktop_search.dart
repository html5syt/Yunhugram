part of 'search.dart';

/// 桌面搜索对齐 Telegram Desktop：顶部对象分类栏、空关键词下「常用联系人」头像条与「最近」记录、输入时本地+全局结果与键盘导航。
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
        final index = _cursor;
        if (index >= 0) {
          final peer = _peerAt(index);
          widget.search._remember(peer);
          widget.onOpen(peer);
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

  Future<void> _clearRecent(BuildContext context, HomeSearch search) async {
    final confirmed = await confirmTg(
      context,
      widget.strings,
      widget.strings('clearRecentSearch'),
      widget.strings('clearRecentSearchMessage'),
      action: 'clear',
      destructive: true,
    );
    if (confirmed && context.mounted) search._clearRecent(null);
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
        final tab = search.tab;
        final query = search.query;
        final known = {for (final row in widget.local) row.peer.key: row};
        final local = _local = [
          for (final row in widget.local)
            if (HomeSearch.matchesTab(row.peer, tab) &&
                (tab == HomeSearchTab.messages
                    ? HomeSearch.matchesMessage(row, query)
                    : HomeSearch.matchesPeer(row.peer, query)))
              row,
        ];
        final indices = _indices = {
          for (var i = 0; i < local.length; i++) local[i].peer.key: i,
        };
        final remote = _remote = <Peer>[];
        if (tab != HomeSearchTab.messages) {
          for (final peer in search.peers) {
            if (!HomeSearch.matchesTab(peer, tab) ||
                indices.containsKey(peer.key)) {
              continue;
            }
            indices[peer.key] = local.length + remote.length;
            remote.add(peer);
          }
        }
        final recent = query.isEmpty && tab == HomeSearchTab.chats
            ? [
                for (final p in search._recent)
                  if (HomeSearch.matchesTab(p, tab)) known[p.key]?.peer ?? p,
              ]
            : const <Peer>[];
        if (_cursor < 0) _clearHighlight();
        final now = DateTime.now();

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HomeSearchTabBar(
              selected: tab,
              strings: strings,
              desktop: true,
              onSelect: search.setTab,
            ),
            Expanded(
              child: LoadState(
                palette: palette,
                strings: strings,
                loading: search.loading,
                error: search.error,
                emptyLabel: 'noResults',
                isEmpty: local.isEmpty && remote.isEmpty && recent.isEmpty,
                onRetry: () => search.change(search.query),
                child: MouseRegion(
                  onHover: (_) => _clearHighlight(),
                  child: CustomScrollView(
                    controller: _scroll,
                    primary: false,
                    slivers: [
                      if (query.isEmpty &&
                          tab == HomeSearchTab.chats &&
                          widget.local.isNotEmpty)
                        SliverToBoxAdapter(
                          child: HomeSearchTopPeers(
                            conversations: widget.local,
                            strings: strings,
                            desktop: true,
                            onOpen: (peer) {
                              search._remember(peer);
                              widget.onOpen(peer);
                            },
                          ),
                        ),
                      if (recent.isNotEmpty) ...[
                        SliverToBoxAdapter(
                          child: TgSectionRow(
                            title: strings('recentSearch'),
                            style: TgSectionStyle.desktopSearch,
                            trailing: strings('clear'),
                            onTrailingTap: () => _clearRecent(context, search),
                          ),
                        ),
                        SliverFixedExtentList.builder(
                          itemExtent: TgListCell.extent(context, contact: true),
                          itemCount: recent.length,
                          itemBuilder: (context, index) {
                            final peer = recent[index];
                            return TgListCell(
                              key: ValueKey('recent_${peer.key}'),
                              id: peer.key,
                              title: peer.title,
                              subtitle: '${strings('cloudId')} ${peer.id}',
                              avatar: peer.avatar,
                              contact: true,
                              selected: peer.key == widget.selected,
                              onTap: () {
                                search._remember(peer);
                                widget.onOpen(peer);
                              },
                            );
                          },
                        ),
                      ],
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
                            selected: row.peer.key == widget.selected,
                            keyboardSelection: _highlight,
                            onTap: () {
                              search._remember(row.peer);
                              widget.onOpen(row.peer);
                            },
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
                              subtitle: '${strings('cloudId')} ${peer.id}',
                              avatar: peer.avatar,
                              desktopKind: desktopKindOf(peer),
                              selected: peer.key == widget.selected,
                              keyboardSelection: _highlight,
                              onTap: () {
                                search._remember(peer);
                                widget.onOpen(peer);
                              },
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
