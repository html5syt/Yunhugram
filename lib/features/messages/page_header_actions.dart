part of 'page.dart';

/// 聊天顶栏更多菜单与群聊子面板跳转逻辑（移动端与桌面端共用业务能力，外观各自遵循原版）。
extension _MessagePageHeaderActions on _MessagePageState {
  void _openMembers() {
    final group = _model.groupInfo;
    if (group != null &&
        group['hideGroupMembers'] == true &&
        !_model.canManageGroup) {
      return;
    }
    pushTgAdaptivePage<void>(
      context,
      (_) => ChatMembersPage(
        client: widget.client,
        groupId: widget.peer.id,
        selfId: widget.selfId,
        permission: _model.groupPermission,
        onChanged: () => _model.loadGroupRoles(),
        strings: widget.strings,
        onMember: (context, member) => openChatInfo(
          context,
          widget.client,
          member,
          widget.strings,
          selfId: widget.selfId,
          onChanged: widget.onSent,
        ),
      ),
    );
  }

  Future<void> _openInvite() async {
    final invited = await showGroupInviteSheet(
      context: context,
      client: widget.client,
      groupId: widget.peer.id,
      strings: widget.strings,
    );
    if (invited && mounted) await _model.loadGroupRoles();
  }

  void _openGroupBots() => pushTgAdaptivePage<void>(
    context,
    (_) => GroupBotsPage(
      client: widget.client,
      groupId: widget.peer.id,
      strings: widget.strings,
      canManage: _model.canManageGroup,
    ),
  );

  void _openGroupTags() => pushTgAdaptivePage<void>(
    context,
    (_) => GroupTagsManagePage(
      client: widget.client,
      groupId: widget.peer.id,
      strings: widget.strings,
      canManage: _model.canManageGroup,
    ),
  );

  Future<void> _openChatMoreMenu(
    BuildContext anchor, {
    required bool desktop,
  }) async {
    final s = widget.strings;
    final isGroup = widget.peer.type == 2;
    final group = _model.groupInfo;
    final canViewMembers =
        isGroup &&
        (group == null ||
            group['hideGroupMembers'] != true ||
            _model.canManageGroup);
    final boardData = _board?.value;
    final items = <TgMenuItem>[
      if (!desktop)
        TgMenuItem('search', s('chatSearch'), 'msg_search'),
      if (desktop)
        TgMenuItem(
          'newWindow',
          s('openInNewWindow'),
          'msg_viewchats',
          desktopIcon: 'dialogs_chat',
        ),
      TgMenuItem(
        'info',
        s(isGroup ? 'groupInfo' : 'chatProfile'),
        'msg_openprofile',
      ),
      if (canViewMembers)
        TgMenuItem('members', s('groupMembers'), 'msg_groups'),
      if (boardData != null)
        TgMenuItem('board', s('chatBoard'), 'msg_pin'),
      if (isGroup) ...[
        TgMenuItem(
          'invite',
          s('inviteToGroup'),
          'msg_contact_add',
          desktopIcon: 'invite',
        ),
        TgMenuItem(
          'bots',
          s('groupBots'),
          'msg_addbot',
          desktopIcon: 'bot_add',
        ),
        TgMenuItem('tags', s('manageGroupTags'), 'msg_permissions'),
      ],
      TgMenuItem('refresh', s('refresh'), 'msg_retry', desktopIcon: 'reload'),
    ];
    final action = await showTgMenu(anchor, items, label: s('more'));
    if (!mounted || action == null) return;
    switch (action) {
      case 'newWindow':
        final snap = AppController.latestDetachedSnapshot;
        await openNativeChatWindow(
          widget.peer,
          locale: snap?.locale,
          theme: snap?.theme,
          themeStyle: snap?.themeStyle,
          accent: snap?.accent,
          prefsJson: snap?.prefsJson,
          deviceId: snap?.deviceId,
          cacheDir: snap?.cacheDir,
          accountId: snap?.accountId ?? widget.selfId,
          userName: snap?.userName ?? widget.selfName,
          userAvatar: snap?.userAvatar ?? widget.selfAvatar,
        );
      case 'search':
        _toggleChatSearch();
      case 'info':
        _openInfo();
      case 'members':
        _openMembers();
      case 'board':
        if (boardData != null) _openBoards();
      case 'invite':
        await _openInvite();
      case 'bots':
        _openGroupBots();
      case 'tags':
        _openGroupTags();
      case 'refresh':
        await _model.load();
    }
  }
}
