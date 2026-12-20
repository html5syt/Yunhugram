import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/controls/list_cell.dart';
import '../../../ui/load_state.dart';
import '../../../ui/bar.dart';
import '../../../ui/button.dart';
import '../../../ui/controls/search_field.dart';
import '../../../ui/theme/theme.dart';
import '../../home/models.dart';
import '../../profile/subpage.dart';
import 'group_invite_sheet.dart';
import 'member_actions.dart';
import '../../../ui/toast.dart';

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
    this.selfId,
    this.permission = 0,
    this.onChanged,
    super.key,
  });

  final CoreClient client;
  final String groupId;
  final String? selfId;
  final int permission;
  final VoidCallback? onChanged;
  final Strings strings;
  final void Function(BuildContext, Peer) onMember;

  @override
  State<ChatMembersPage> createState() => _ChatMembersPageState();
}

class _ChatMembersPageState extends State<ChatMembersPage> {
  final _rows = <String, Peer>{};
  final _muted = <String>{};
  bool _editing = false;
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
      _muted.clear();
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
        if (row['isGag'] == true) {
          _muted.add(id);
        } else {
          _muted.remove(id);
        }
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

  Future<void> _editMember(BuildContext anchor, Peer peer) async {
    if (_editing) return;
    _editing = true;
    final s = widget.strings;
    try {
      final action = await chooseMemberAction(anchor, s, peer.title);
      if (!mounted || action == null) return;
      final int? seconds;
      if (action == MemberAction.tags) {
        await showMemberTagSheet(
          context: context,
          client: widget.client,
          groupId: widget.groupId,
          userId: peer.id,
          userName: peer.title,
          strings: s,
        );
        return;
      }
      if (action == MemberAction.remove) {
        if (!await confirmTg(
          context,
          s,
          s('memberRemove'),
          s('memberRemoveDetail').replaceFirst('{name}', peer.title),
          action: 'memberRemove',
          destructive: true,
        )) {
          return;
        }
        seconds = null;
      } else {
        seconds = await chooseMemberMute(context, s, _muted.contains(peer.id));
        if (seconds == null) return;
      }
      if (!mounted) return;
      await widget.client.request('editGroupMember', {
        'chatId': widget.groupId,
        'userId': peer.id,
        'action': seconds == null ? 'remove' : 'mute',
        'seconds': ?seconds,
      });
      if (!mounted) return;
      if (seconds == null) {
        _debounce?.cancel();
        _revision++;
        _page = 1;
        _more = true;
        _loading = false;
        _rows.clear();
        _muted.clear();
        _visible = const [];
        unawaited(_load());
        widget.onChanged?.call();
      } else {
        setState(() {
          if (seconds == 0) {
            _muted.remove(peer.id);
          } else {
            _muted.add(peer.id);
          }
        });
      }
    } on ClientError catch (error) {
      if (mounted) showTgToast(context, error.message, error: true);
    } finally {
      _editing = false;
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
      actions: [
        TgBarButton(
          'msg_contact_add',
          label: s('inviteToGroup'),
          onTap: () async {
            if (await showGroupInviteSheet(
                  context: context,
                  client: widget.client,
                  groupId: widget.groupId,
                  strings: s,
                ) &&
                mounted) {
              widget.onChanged?.call();
            }
          },
        ),
      ],
      body: Column(
        children: [
          ColoredBox(
            color: palette.bar.surface,
            child: TgSearchField(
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
                      subtitle: _muted.contains(peer.id)
                          ? s('memberMuted')
                          : memberRole(s, peer.permission),
                      contact: true,
                      onTap: () => widget.onMember(context, peer),
                      onContextMenu:
                          canManageMember(
                            widget.permission,
                            widget.selfId,
                            peer,
                          )
                          ? (anchor, _) => _editMember(anchor, peer)
                          : null,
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
