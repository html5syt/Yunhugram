import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/bar.dart';
import '../../../ui/controls/detail_row.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/load_state.dart';
import '../../../ui/page_route.dart';
import '../../../ui/platform.dart';
import '../../../ui/theme/theme.dart';
import '../../home/models.dart';
import '../../profile/heading.dart';
import '../../profile/scroll_heading.dart';
import '../../profile/subpage.dart';
import 'chat_board.dart';
import 'chat_members.dart';
import 'chat_settings.dart';

/// 打开私聊或群聊资料页，展示头像、简介、成员、通知与群看板入口。
Future<void> openChatInfo(
  BuildContext context,
  CoreClient client,
  Peer peer,
  Strings strings, {
  String? selfId,
  VoidCallback? onChanged,
  ChatBoard? board,
}) async {
  await pushTgPage<void>(
    context,
    (_) => _ChatInfoPage(
      client: client,
      peer: peer,
      strings: strings,
      selfId: selfId,
      onChanged: onChanged,
      board: board,
    ),
  );
}

class _ChatInfoPage extends StatefulWidget {
  const _ChatInfoPage({
    required this.client,
    required this.peer,
    required this.strings,
    this.selfId,
    this.onChanged,
    this.board,
  });
  final CoreClient client;
  final Peer peer;
  final Strings strings;
  final String? selfId;
  final VoidCallback? onChanged;
  final ChatBoard? board;

  @override
  State<_ChatInfoPage> createState() => _ChatInfoPageState();
}

class _ChatInfoPageState extends State<_ChatInfoPage> {
  Map<String, dynamic>? _data;
  String? _error;
  bool _loading = false, _saving = false;
  bool get _group => widget.peer.type == 2;
  bool? get _muted => _data?['doNotDisturb'] as bool?;

  @override
  void initState() {
    super.initState();
    if (widget.peer.type != 3) _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await widget.client.request(
        _group ? 'getGroupInfo' : 'getChatUser',
        {'chatId': widget.peer.id},
      );
      if (mounted) {
        _data = result[_group ? 'group' : 'user'] as Map<String, dynamic>;
      }
    } on ClientError catch (error) {
      if (mounted) _error = error.message;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleMute() async {
    final muted = _muted;
    if (muted == null || _saving) return;
    setState(() => _saving = true);
    try {
      await widget.client.request('setChatMuted', {
        'chatId': widget.peer.id,
        'muted': !muted,
      });
      if (!mounted) return;
      _data = {..._data!, 'doNotDisturb': !muted};
      widget.onChanged?.call();
    } on ClientError catch (error) {
      if (mounted) await noticeTg(context, widget.strings, error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _edit(ChatSettingsKind kind) async {
    final data = _data;
    if (data == null || _loading || _saving) return;
    final changed = await openChatSettings(
      context,
      widget.client,
      widget.peer.id,
      widget.strings,
      data,
      kind,
    );
    if (changed == true && mounted) {
      widget.onChanged?.call();
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final s = widget.strings;
    final peer = widget.peer;
    final data = _data;
    final intro = data?['introduction'] as String? ?? '';
    final muted = _muted;
    final permission = data?['permissionLevel'];
    final remark = data?['remarkInfo'] as Map<String, dynamic>?;
    final nameOverride = remark?['remarkName'] as String?;
    final editKind = _group
        ? (permission == 2 || permission == 100 ? ChatSettingsKind.group : null)
        : (peer.type == 1 && peer.id != widget.selfId
              ? ChatSettingsKind.remark
              : null);
    final actions = [
      if (editKind != null && data != null && !_loading)
        TgBarButton(
          'group_edit_profile',
          label: s(editKind.title),
          onTap: () => _edit(editKind),
        ),
    ];
    final title = s(_group ? 'groupInfo' : 'chatProfile');
    final heading = <String, dynamic>{
      'id': peer.id,
      'name': nameOverride?.isNotEmpty == true
          ? nameOverride
          : (data?['name'] as String? ?? peer.title),
      'avatarUrl': data?['avatarUrl'] as String? ?? peer.avatar,
      'isVip': data?['isVip'],
    };
    final collapse = !tgIsDesktopLayout(context);
    final rows = <Widget>[
      if (collapse)
        const ProfileHeadingSpace()
      else
        ProfileHeading(user: heading, strings: s),
      const SizedBox(height: 8),
      ColoredBox(
        color: palette.surface,
        child: Column(
          children: [
            if (intro.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(23, 14, 23, 14),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: SelectableRegion(
                    focusNode: _descriptionFocus,
                    selectionControls: emptyTextSelectionControls,
                    child: Text(
                      intro,
                      style: Tg.text(16, color: palette.primaryText),
                    ),
                  ),
                ),
              ),
            TgDetailRow(
              title: peer.id,
              subtitle: s('accountId'),
              divider: muted != null,
              onTap: () => Clipboard.setData(ClipboardData(text: peer.id)),
            ),
            if (muted != null)
              TgDetailRow(
                title: s('chatNotifications'),
                subtitle: s(muted ? 'chatMuted' : 'chatUnmuted'),
                leading: TgIcon('msg_mute', color: palette.secondaryText),
                onTap: _saving ? null : _toggleMute,
              ),
            if (_group && data != null)
              TgDetailRow(
                title: s('myGroupNickname'),
                subtitle:
                    (data['myGroupNickname'] as String?)?.isNotEmpty == true
                    ? data['myGroupNickname'] as String
                    : null,
                leading: TgIcon('msg_edit', color: palette.secondaryText),
                onTap: _loading ? null : () => _edit(ChatSettingsKind.nickname),
              ),
            if (widget.board case final board?)
              ValueListenableBuilder(
                valueListenable: board,
                builder: (context, data, _) => data == null
                    ? const SizedBox.shrink()
                    : TgDetailRow(
                        title: s('chatBoard'),
                        leading: TgIcon(
                          'msg_pin',
                          color: palette.secondaryText,
                        ),
                        onTap: () => openChatBoard(context, s, data),
                      ),
              ),
            if (_group &&
                data != null &&
                (data['hideGroupMembers'] != true ||
                    permission == 100 ||
                    permission == 2))
              TgDetailRow(
                title: s('groupMembers'),
                subtitle: '${data['headcount']}',
                leading: TgIcon('msg_groups', color: palette.secondaryText),
                onTap: () => pushTgPage<void>(
                  context,
                  (_) => ChatMembersPage(
                    client: widget.client,
                    groupId: peer.id,
                    selfId: widget.selfId,
                    permission: permission is int ? permission : 0,
                    onChanged: () {
                      if (mounted) _load();
                    },
                    strings: s,
                    onMember: (context, member) => openChatInfo(
                      context,
                      widget.client,
                      member,
                      s,
                      selfId: widget.selfId,
                      onChanged: widget.onChanged,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ];
    Widget load(Widget child) => LoadState(
      strings: s,
      loading: _loading,
      error: _error,
      emptyLabel: 'chatProfile',
      isEmpty: false,
      onRetry: _load,
      palette: palette,
      child: child,
    );
    final list = CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverList.list(children: rows),
        if (collapse) const ProfileHeadingFooter(),
      ],
    );
    if (!collapse) {
      return ProfileSubpage(
        title: title,
        strings: s,
        body: load(list),
        actions: actions,
      );
    }
    return ColoredBox(
      color: palette.groupedSurface,
      child: SafeArea(
        child: load(
          ProfileScrollHeading(
            user: heading,
            strings: s,
            scroll: _scroll,
            toolbar: TgBar.transparent(
              title: const SizedBox.shrink(),
              actions: actions,
              leading: TgBarButton(
                'ic_ab_back',
                label: s('back'),
                onTap: () => Navigator.maybePop(context),
              ),
            ),
            child: list,
          ),
        ),
      ),
    );
  }

  final _scroll = ScrollController();

  final _descriptionFocus = FocusNode();

  @override
  void dispose() {
    _descriptionFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }
}
