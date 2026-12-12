import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../../core/client.dart';
import '../../l10n/calendar.dart';
import '../../l10n/desktop_calendar.dart';
import '../../l10n/strings.dart';
import '../../ui/dialogs.dart';
import '../../ui/controls/list_cell.dart';
import '../../ui/load_state.dart';
import '../../ui/platform.dart';
import '../../ui/controls/section_row.dart';
import '../../ui/theme/theme.dart';
import 'conversation_cell.dart';
import 'models.dart';
import 'search_tabs.dart';

part 'desktop_search.dart';
part 'mobile_search.dart';

/// 输入停止后查询；过期响应不覆盖最新关键词结果，并支持 Telegram 分类筛选、常用联系人与最近历史。
class HomeSearch extends ChangeNotifier {
  HomeSearch(this.client);
  final CoreClient client;
  String query = '';
  HomeSearchTab tab = HomeSearchTab.chats;
  List<Peer> peers = [];
  bool loading = false;
  String? error;
  Timer? _timer;
  int _revision = 0;
  bool _disposed = false;
  KeyEventResult Function(KeyEvent)? _desktopKeys;
  final _recent = <Peer>[];

  void setTab(HomeSearchTab next) {
    if (tab == next) return;
    tab = next;
    notifyListeners();
  }

  void _remember(Peer peer) {
    _recent.removeWhere((p) => p.key == peer.key);
    _recent.insert(0, peer);
    if (_recent.length > 20) _recent.removeLast();
    notifyListeners();
  }

  void _clearRecent(Set<String>? matching) {
    if (matching == null) {
      _recent.clear();
    } else {
      _recent.removeWhere((p) => matching.contains(p.key));
    }
    notifyListeners();
  }

  static bool matchesTab(Peer peer, HomeSearchTab tab) => switch (tab) {
    HomeSearchTab.chats || HomeSearchTab.messages => true,
    HomeSearchTab.users => peer.type == 1,
    HomeSearchTab.groups => peer.type == 2,
    HomeSearchTab.bots => peer.type == 3,
  };

  /// 同时支持中英文子串匹配、备注匹配与云湖号精确/片段匹配。
  static bool matchesPeer(Peer peer, String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return true;
    final tokens = q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty);
    final hay = '${peer.title} ${peer.name} ${peer.id}'.toLowerCase();
    return tokens.every(hay.contains);
  }

  static bool matchesMessage(Conversation row, String rawQuery) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return row.preview.trim().isNotEmpty;
    return row.preview.toLowerCase().contains(q) ||
        matchesPeer(row.peer, rawQuery);
  }

  KeyEventResult handleDesktopKey(KeyEvent event) =>
      _desktopKeys?.call(event) ?? KeyEventResult.ignored;

  void _submitPending() {
    if (_timer?.isActive != true) return;
    _timer!.cancel();
    unawaited(_load(_revision));
  }

  void change(String value) {
    query = value.trim();
    _revision++;
    _timer?.cancel();
    error = null;
    peers = [];
    if (query.isEmpty) {
      loading = false;
      notifyListeners();
      return;
    }
    loading = true;
    notifyListeners();
    final revision = _revision;
    _timer = Timer(const Duration(milliseconds: 300), () => _load(revision));
  }

  Future<void> _load(int revision) async {
    try {
      final data = await client.request('search', {'word': query});
      if (!_disposed && revision == _revision) peers = parseSearch(data);
    } on ClientError catch (e) {
      if (!_disposed && revision == _revision) error = e.message;
    } finally {
      if (!_disposed && revision == _revision) {
        loading = false;
        notifyListeners();
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}

class SearchView extends StatelessWidget {
  const SearchView({
    required this.search,
    required this.strings,
    required this.onOpen,
    required this.local,
    this.selected,
    super.key,
  });
  final HomeSearch search;
  final Strings strings;
  final ValueChanged<Peer> onOpen;
  final List<Conversation> local;
  final String? selected;
  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    return ColoredBox(
      color: tgIsDesktopLayout(context)
          ? palette.desktopHeader.surface
          : palette.surface,
      child: tgIsDesktopLayout(context)
          ? _DesktopSearchView(
              search: search,
              strings: strings,
              local: local,
              onOpen: onOpen,
              selected: selected,
            )
          : _MobileSearchView(
              search: search,
              strings: strings,
              local: local,
              onOpen: onOpen,
            ),
    );
  }
}
