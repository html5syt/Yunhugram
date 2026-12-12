part of 'search.dart';

/// 移动端搜索对齐 Telegram Android：分类选项卡、空关键词下「常用联系人」头像栏与「最近搜索」，输入时支持名称/云湖号/消息搜索与去重。
class _MobileSearchView extends StatelessWidget {
  const _MobileSearchView({
    required this.search,
    required this.strings,
    required this.local,
    required this.onOpen,
  });

  final HomeSearch search;
  final Strings strings;
  final List<Conversation> local;
  final ValueChanged<Peer> onOpen;
  static const _filteredRecentLimit = 5;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: search,
    builder: (context, _) {
      final query = search.query;
      final tab = search.tab;
      final known = {for (final row in local) row.peer.key: row.peer};
      final seen = <String>{};
      final recent = [for (final p in search._recent) known[p.key] ?? p]
          .where(
            (p) =>
                HomeSearch.matchesTab(p, tab) &&
                HomeSearch.matchesPeer(p, query),
          )
          .take(query.isEmpty ? search._recent.length : _filteredRecentLimit)
          .toList();
      seen.addAll(recent.map((p) => p.key));

      final showTopPeers =
          query.isEmpty && tab == HomeSearchTab.chats && local.isNotEmpty;

      final List<Peer> chats;
      final List<Conversation> messageRows;
      if (tab == HomeSearchTab.messages) {
        chats = const [];
        messageRows = [
          if (query.isNotEmpty)
            for (final row in local)
              if (HomeSearch.matchesMessage(row, query)) row,
        ];
      } else {
        messageRows = const [];
        chats = [
          if (query.isNotEmpty)
            for (final p in known.values)
              if (HomeSearch.matchesTab(p, tab) &&
                  HomeSearch.matchesPeer(p, query) &&
                  seen.add(p.key))
                p,
        ];
      }

      final global = [
        if (tab != HomeSearchTab.messages)
          for (final p in search.peers)
            if (HomeSearch.matchesTab(p, tab) && seen.add(p.key))
              known[p.key] ?? p,
      ];

      final isEmpty =
          !showTopPeers &&
          recent.isEmpty &&
          chats.isEmpty &&
          messageRows.isEmpty &&
          global.isEmpty;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeSearchTabBar(
            selected: tab,
            strings: strings,
            desktop: false,
            onSelect: search.setTab,
          ),
          Expanded(
            child: query.isEmpty && recent.isEmpty && !showTopPeers
                ? const SizedBox.expand()
                : LoadState(
                    palette: TgTheme.of(context),
                    strings: strings,
                    loading: search.loading,
                    error: search.error,
                    emptyLabel: 'noResults',
                    isEmpty: isEmpty,
                    onRetry: () => search.change(search.query),
                    child: CustomScrollView(
                      key: ValueKey('${tab.name}:$query'),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      slivers: [
                        if (showTopPeers)
                          SliverToBoxAdapter(
                            child: HomeSearchTopPeers(
                              conversations: local,
                              strings: strings,
                              desktop: false,
                              onOpen: (peer) {
                                FocusScope.of(context).unfocus();
                                search._remember(peer);
                                onOpen(peer);
                              },
                            ),
                          ),
                        ..._section(
                          context,
                          'recentSearch',
                          recent,
                          onClear: () => _clear(
                            context,
                            query.isEmpty
                                ? null
                                : recent.map((p) => p.key).toSet(),
                          ),
                        ),
                        ..._section(context, 'searchLocalChats', chats),
                        if (messageRows.isNotEmpty) ...[
                          SliverToBoxAdapter(
                            child: TgSectionRow(
                              title: strings('searchTabMessages'),
                            ),
                          ),
                          SliverFixedExtentList.builder(
                            itemExtent: TgListCell.extent(context),
                            itemCount: messageRows.length,
                            itemBuilder: (context, index) {
                              final row = messageRows[index];
                              return homeConversationCell(
                                row,
                                time: androidDialogDateLabel(
                                  strings,
                                  row.sentAt,
                                  DateTime.now(),
                                  use24h: MediaQuery.alwaysUse24HourFormatOf(context),
                                ),
                                selected: false,
                                onTap: () {
                                  FocusScope.of(context).unfocus();
                                  search._remember(row.peer);
                                  onOpen(row.peer);
                                },
                              );
                            },
                          ),
                        ],
                        ..._section(context, 'globalSearch', global),
                      ],
                    ),
                  ),
          ),
        ],
      );
    },
  );

  List<Widget> _section(
    BuildContext context,
    String title,
    List<Peer> peers, {
    VoidCallback? onClear,
  }) => [
    if (peers.isNotEmpty) ...[
      SliverToBoxAdapter(
        child: TgSectionRow(
          title: strings(title),
          trailing: onClear == null ? null : strings('clear'),
          onTrailingTap: onClear,
        ),
      ),
      SliverFixedExtentList.builder(
        itemExtent: TgListCell.extent(context, contact: true),
        itemCount: peers.length,
        itemBuilder: (context, index) {
          final p = peers[index];
          return TgListCell(
            key: ValueKey(p.key),
            id: p.key,
            title: p.title,
            subtitle: '',
            avatar: p.avatar,
            contact: true,
            onTap: () {
              FocusScope.of(context).unfocus();
              search._remember(p);
              onOpen(p);
            },
          );
        },
      ),
    ],
  ];

  Future<void> _clear(BuildContext context, Set<String>? matching) async {
    final confirmed = await confirmTg(
      context,
      strings,
      strings('clearRecentSearch'),
      strings(
        matching == null
            ? 'clearRecentSearchMessage'
            : 'clearRecentMatchesMessage',
      ),
      action: 'clear',
      destructive: true,
    );
    if (confirmed && context.mounted) search._clearRecent(matching);
  }
}
