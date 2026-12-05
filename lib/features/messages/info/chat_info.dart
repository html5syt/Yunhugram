import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/bar.dart';
import '../../../ui/button.dart';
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
import '../message.dart';
import 'chat_board.dart';
import 'chat_members.dart';
import 'chat_settings.dart';
import 'group_bots_page.dart';
import 'group_invite_sheet.dart';
import 'group_tags_page.dart';
import 'shared_media_section.dart';

/// 打开私聊或群聊资料页，展示头像、简介、成员、机器人、群标签、通知、群看板与共享媒体。
Future<void> openChatInfo(
  BuildContext context,
  CoreClient client,
  Peer peer,
  Strings strings, {
  String? selfId,
  VoidCallback? onChanged,
  VoidCallback? onSearch,
  VoidCallback? onDismissed,
  ChatBoard? board,
  List<ChatMessage> messages = const [],
}) async {
  await pushTgPage<void>(
    context,
    (_) => _ChatInfoPage(
      client: client,
      peer: peer,
      strings: strings,
      selfId: selfId,
      onChanged: onChanged,
      onSearch: onSearch,
      onDismissed: onDismissed,
      board: board,
      messages: messages,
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
    this.onSearch,
    this.onDismissed,
    this.board,
    this.messages = const [],
  });
  final CoreClient client;
  final Peer peer;
  final Strings strings;
  final String? selfId;
  final VoidCallback? onChanged, onSearch, onDismissed;
  final ChatBoard? board;
  final List<ChatMessage> messages;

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
    var dismissed = false;
    final changed = await openChatSettings(
      context,
      widget.client,
      widget.peer.id,
      widget.strings,
      data,
      kind,
      onDismissed: () => dismissed = true,
    );
    if (dismissed && mounted) {
      Navigator.pop(context);
      widget.onDismissed?.call();
      return;
    }
    if (changed == true && mounted) {
      widget.onChanged?.call();
      await _load();
    }
  }

  void _openMembers(int permission) => pushTgPage<void>(
    context,
    (_) => ChatMembersPage(
      client: widget.client,
      groupId: widget.peer.id,
      selfId: widget.selfId,
      permission: permission,
      onChanged: () {
        if (mounted) _load();
      },
      strings: widget.strings,
      onMember: (context, member) => openChatInfo(
        context,
        widget.client,
        member,
        widget.strings,
        selfId: widget.selfId,
        onChanged: widget.onChanged,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final s = widget.strings;
    final peer = widget.peer;
    final data = _data;
    final intro = data?['introduction'] as String? ?? '';
    final muted = _muted;
    final permission = (data?['permissionLevel'] as num?)?.toInt() ?? 0;
    final canManage = permission == 2 || permission == 100;
    final remark = data?['remarkInfo'] as Map<String, dynamic>?;
    final nameOverride = remark?['remarkName'] as String?;
    final editKind = _group
        ? (canManage ? ChatSettingsKind.group : null)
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
    final showMembers =
        _group && data != null && (data['hideGroupMembers'] != true || canManage);
    final rows = <Widget>[
      if (collapse)
        const ProfileHeadingSpace()
      else ...[
        ColoredBox(
          color: palette.surface,
          child: ProfileHeading(user: heading, strings: s),
        ),
        const SizedBox(height: 12),
      ],
      if (collapse)
        _MobileProfileActions(
          muted: muted,
          saving: _saving,
          isGroup: _group,
          strings: s,
          onToggleMute: muted == null ? null : _toggleMute,
          onSearch: widget.onSearch == null
              ? null
              : () {
                  Navigator.pop(context);
                  widget.onSearch!();
                },
          onInvite: _group
              ? () => showGroupInviteSheet(
                  context: context,
                  client: widget.client,
                  groupId: peer.id,
                  strings: s,
                )
              : null,
        ),
      ColoredBox(
        color: palette.surface,
        child: Column(
          children: [
            if (intro.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(23, 16, 23, 8),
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
              divider: muted != null || _group,
              onTap: () async {
                await Clipboard.setData(ClipboardData(text: peer.id));
                if (context.mounted) await noticeTg(context, s, s('copied'));
              },
            ),
            if (muted != null)
              TgDetailRow(
                title: s('chatNotifications'),
                subtitle: s(muted ? 'chatMuted' : 'chatUnmuted'),
                leading: TgIcon('msg_mute', color: palette.secondaryText),
                divider: _group,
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
                divider: true,
                onTap: _loading ? null : () => _edit(ChatSettingsKind.nickname),
              ),
            if (widget.board case final board?)
              ValueListenableBuilder(
                valueListenable: board,
                builder: (context, value, _) => value == null
                    ? const SizedBox.shrink()
                    : TgDetailRow(
                        title: s('chatBoard'),
                        leading: TgIcon(
                          'msg_pin',
                          color: palette.secondaryText,
                        ),
                        divider: true,
                        onTap: () => openChatBoard(context, s, value),
                      ),
              ),
            if (showMembers)
              TgDetailRow(
                title: s('groupMembers'),
                subtitle: '${data['headcount']}',
                leading: TgIcon('msg_groups', color: palette.secondaryText),
                divider: true,
                onTap: () => _openMembers(permission),
              ),
            if (_group) ...[
              TgDetailRow(
                title: s('inviteToGroup'),
                leading: TgIcon(
                  'msg_contact_add',
                  color: palette.secondaryText,
                ),
                divider: true,
                onTap: () => showGroupInviteSheet(
                  context: context,
                  client: widget.client,
                  groupId: peer.id,
                  strings: s,
                ),
              ),
              TgDetailRow(
                title: s('groupBots'),
                leading: TgIcon('msg_addbot', color: palette.secondaryText),
                divider: true,
                onTap: () => pushTgPage<void>(
                  context,
                  (_) => GroupBotsPage(
                    client: widget.client,
                    groupId: peer.id,
                    strings: s,
                    canManage: canManage,
                  ),
                ),
              ),
              TgDetailRow(
                title: s('manageGroupTags'),
                leading: TgIcon(
                  'msg_permissions',
                  color: palette.secondaryText,
                ),
                onTap: () => pushTgPage<void>(
                  context,
                  (_) => GroupTagsManagePage(
                    client: widget.client,
                    groupId: peer.id,
                    strings: s,
                    canManage: canManage,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      if (widget.messages.isNotEmpty) ...[
        const SizedBox(height: 12),
        SharedMediaSection(messages: widget.messages, strings: s),
      ],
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

/// 复刻 Telegram Android `ProfileActionsView` 资料页顶部快捷按钮行（静音、搜索、邀请）。
class _MobileProfileActions extends StatelessWidget {
  const _MobileProfileActions({
    required this.muted,
    required this.saving,
    required this.isGroup,
    required this.strings,
    this.onToggleMute,
    this.onSearch,
    this.onInvite,
  });

  final bool? muted;
  final bool saving, isGroup;
  final Strings strings;
  final VoidCallback? onToggleMute, onSearch, onInvite;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final items = <(String icon, String label, VoidCallback? onTap)>[
      if (onToggleMute != null)
        (
          'msg_mute',
          strings(muted == true ? 'chatUnmuted' : 'chatMuted'),
          saving ? null : onToggleMute,
        ),
      if (onSearch != null) ('msg_search', strings('search'), onSearch),
      if (isGroup && onInvite != null)
        ('msg_contact_add', strings('inviteToGroup'), onInvite),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Row(
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: TgButton(
                onPressed: items[i].$3,
                radius: 12,
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: palette.surface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 6,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TgIcon(
                          items[i].$1,
                          size: 22,
                          color: palette.accentText,
                        ),
                        const SizedBox(height: 5),
                        Text(
                          items[i].$2,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tg.text(
                            12,
                            color: palette.accentText,
                            weight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
