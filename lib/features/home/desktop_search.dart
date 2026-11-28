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
    final extent = TgListCell.extent(context);
    return ListenableBuilder(
      listenable: search,
      builder: (context, _) {
        final words = search.query
            .toLowerCase()
            .split(_wordBreak)
            .where((word) => word.isNotEmpty)
            .toList(growable: false);
        // 尚未接入桌面搜索建议与历史。空关键词显示最近会话。
        final local = [
          for (final row in widget.local)
            if (_matches(row.peer, words)) row,
        ];
        final known = {for (final row in local) row.peer.key};
        final remote = [
          for (final peer in search.peers)
            if (known.add(peer.key)) peer,
        ];
        final now = DateTime.now();
        return LoadState(
          palette: palette,
          strings: strings,
          loading: search.loading,
          error: search.error,
          emptyLabel: 'noResults',
          isEmpty: local.isEmpty && remote.isEmpty,
          onRetry: () => search.change(search.query),
          child: CustomScrollView(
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
                      onTap: () => widget.onOpen(peer),
                    );
                  },
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
