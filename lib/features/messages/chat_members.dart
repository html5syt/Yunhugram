import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/list_cell.dart';
import '../../ui/load_state.dart';
import '../../ui/button.dart';
import '../../ui/search_field.dart';
import '../../ui/theme.dart';
import '../home/models.dart';
import '../profile/subpage.dart';

String memberRole(Strings strings, int permission) =>
    strings(switch (permission) {
      100 => 'groupOwner',
      2 => 'groupAdmin',
      _ => 'groupMember',
    });

/// 只请求可见范围附近的成员；忽略上一次搜索迟到的结果。
class ChatMembersPage extends StatefulWidget {
  const ChatMembersPage({
    required this.client,
    required this.groupId,
    required this.strings,
    required this.onMember,
    super.key,
  });

  final CoreClient client;
  final String groupId;
  final Strings strings;
  final void Function(BuildContext, Peer) onMember;

  @override
  State<ChatMembersPage> createState() => _ChatMembersPageState();
}

class _ChatMembersPageState extends State<ChatMembersPage> {
  final _rows = <String, Peer>{};
  final _search = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  List<Peer> _visible = const [];
  Timer? _debounce;
  var _query = '', _revision = 0, _page = 1;
  var _loading = false, _more = true, _searching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_nearEnd);
    _load();
  }

  void _nearEnd() {
    if (_scroll.position.extentAfter < 250 && _error == null) {
      unawaited(_load());
    }
  }

  void _setQuery(String text) {
    final query = text.trim();
    if (query == _query) return;
    _debounce?.cancel();
    setState(() {
      _query = query;
      _revision++;
      _page = 1;
      _more = true;
      _error = null;
      _loading = true;
      _rows.clear();
      _visible = const [];
    });
    _debounce = Timer(const Duration(milliseconds: 250), () {
      _loading = false;
      unawaited(_load());
    });
  }

  Future<void> _load() async {
    if (_loading || !_more) return;
    final revision = _revision;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.client.request('getGroupMembers', {
        'chatId': widget.groupId,
        'page': _page,
        'query': _query,
      });
      if (!mounted || revision != _revision) return;
      final before = _rows.length;
      for (final row
          in (result['members'] as List).cast<Map<String, dynamic>>()) {
        final user = row['userInfo'] as Map<String, dynamic>?;
        final id = user?['userId'] as String?;
        if (id == null || id.isEmpty) continue;
        _rows[id] = Peer.fromJson({
          ...user!,
          'chatId': id,
          'chatType': 1,
          'permissionLevel': row['permissionLevel'],
        });
      }
      _visible = _rows.values.toList(growable: false);
      _more = result['hasMore'] == true && _rows.length > before;
      _page++;
    } on ClientError catch (error) {
      if (mounted && revision == _revision) _error = error.message;
    } finally {
      if (mounted && revision == _revision) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _scroll.dispose();
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    return ProfileSubpage(
      title: s('groupMembers'),
      strings: s,
      body: Column(
        children: [
          TgSearchField(
            label: s('search'),
            closeLabel: s('cancel'),
            controller: _search,
            focusNode: _focus,
            active: _searching,
            onOpen: () => setState(() => _searching = true),
            onClose: () {
              _search.clear();
              _setQuery('');
              setState(() => _searching = false);
            },
            onChanged: _setQuery,
          ),
          Expanded(
            child: LoadState(
              strings: s,
              loading: _loading,
              error: _error,
              emptyLabel: 'noGroupMembers',
              isEmpty: _visible.isEmpty,
              onRetry: _load,
              palette: palette,
              child: ColoredBox(
                color: palette.surface,
                child: ListView.builder(
                  controller: _scroll,
                  padding: EdgeInsets.zero,
                  itemCount:
                      _visible.length + (_more && _error == null ? 1 : 0),
                  itemBuilder: (context, index) {
                    if (index == _visible.length) {
                      return TgTextButton(
                        s('older'),
                        onPressed: _loading ? null : _load,
                      );
                    }
                    final peer = _visible[index];
                    return TgListCell(
                      id: peer.key,
                      title: peer.title,
                      avatar: peer.avatar,
                      subtitle: memberRole(s, peer.permission),
                      contact: true,
                      onTap: () => widget.onMember(context, peer),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
