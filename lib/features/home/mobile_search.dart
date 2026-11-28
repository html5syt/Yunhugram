part of 'search.dart';

/// 移动端先显示最近与本地对象，再显示云湖返回的新对象。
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
      final query = search.query.toLowerCase();
      final known = {for (final row in local) row.peer.key: row.peer};
      bool matches(Peer p) =>
          p.title.toLowerCase().contains(query) ||
          p.name.toLowerCase().contains(query);
      final seen = <String>{};
      final recent = [for (final p in search._recent) known[p.key] ?? p]
          .where(matches)
          .take(query.isEmpty ? search._recent.length : _filteredRecentLimit)
          .toList();
      seen.addAll(recent.map((p) => p.key));
      if (query.isEmpty && recent.isEmpty) return const SizedBox.expand();
      final chats = [
        if (query.isNotEmpty)
          for (final p in known.values)
            if (matches(p) && seen.add(p.key)) p,
      ];
      final global = [
        for (final p in search.peers)
          if (seen.add(p.key)) known[p.key] ?? p,
      ];
      return LoadState(
        palette: TgTheme.of(context),
        strings: strings,
        loading: search.loading,
        error: search.error,
        emptyLabel: 'noResults',
        isEmpty: recent.isEmpty && chats.isEmpty && global.isEmpty,
        onRetry: () => search.change(search.query),
        child: CustomScrollView(
          key: ValueKey(search.query),
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          slivers: [
            ..._section(
              context,
              'recentSearch',
              recent,
              onClear: () => _clear(
                context,
                query.isEmpty ? null : recent.map((p) => p.key).toSet(),
              ),
            ),
            ..._section(context, 'searchLocalChats', chats),
            ..._section(context, 'globalSearch', global),
          ],
        ),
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
