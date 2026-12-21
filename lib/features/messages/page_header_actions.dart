part of 'page.dart';

/// 聊天顶栏更多菜单与群聊子面板跳转逻辑（移动端与桌面端共用业务能力，外观各自遵循原版）。
extension _MessagePageHeaderActions on _MessagePageState {
  Future<void> _loadLiveRooms() async {
    if (widget.peer.type != 2 || _loadingLiveRooms) return;
    _loadingLiveRooms = true;
    try {
      final res = await widget.client.request('getGroupLiveRooms', {
        'chatId': widget.peer.id,
      });
      final raw = res['rooms'] as List? ?? const [];
      final rooms = [
        for (final item in raw)
          if (item is Map<String, dynamic>) LiveRoomInfo.fromJson(item),
      ];
      if (!mounted) return;
      _update(() => _liveRooms = rooms);
    } on ClientError {
      // 拉取群音视频房间失败时保持当前横幅状态，不影响聊天记录。
    } finally {
      _loadingLiveRooms = false;
    }
  }

  Widget? _liveBanner({required bool desktop}) => _liveRooms.isEmpty
      ? null
      : GroupCallBar(
          rooms: _liveRooms,
          strings: widget.strings,
          desktop: desktop,
          onJoinRoom: (room) => unawaited(
            _joinLiveRoom(roomId: room.roomId, title: room.title),
          ),
          onStartNew: widget.peer.type != 3
              ? () => unawaited(_startVideoChat())
              : null,
        );

  Future<void> _startVideoChat() async {
    final picked = await showLiveInviteDialog(
      context: context,
      client: widget.client,
      strings: widget.strings,
      chatId: widget.peer.id,
      chatType: widget.peer.type,
      selfId: widget.selfId,
      initialTitle: widget.peer.title,
    );
    if (!mounted || picked == null) return;
    final title = picked.title.isNotEmpty ? picked.title : widget.peer.title;
    await openLiveCallPage(
      context: context,
      client: widget.client,
      strings: widget.strings,
      chatId: widget.peer.id,
      chatType: widget.peer.type,
      initialTitle: title,
      selfId: widget.selfId ?? '',
      selfName: widget.selfName,
      selfAvatar: widget.selfAvatar,
      chatAvatar: widget.peer.avatar,
      inviteUserIds: picked.userIds,
    );
    if (mounted && widget.peer.type == 2) {
      unawaited(_loadLiveRooms());
    }
  }

  Future<void> _joinLiveRoom({String roomId = '', String? title}) async {
    var resolvedRoomId = roomId.trim();
    if (resolvedRoomId.isEmpty && _liveRooms.isNotEmpty) {
      resolvedRoomId = _liveRooms.first.roomId;
    }
    await openLiveCallPage(
      context: context,
      client: widget.client,
      strings: widget.strings,
      chatId: widget.peer.id,
      chatType: widget.peer.type,
      initialTitle: (title != null && title.trim().isNotEmpty)
          ? title.trim()
          : widget.peer.title,
      selfId: widget.selfId ?? '',
      selfName: widget.selfName,
      selfAvatar: widget.selfAvatar,
      chatAvatar: widget.peer.avatar,
      initialRoomId: resolvedRoomId,
    );
    if (mounted && widget.peer.type == 2) {
      unawaited(_loadLiveRooms());
    }
  }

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
      if (!desktop && widget.peer.type != 3)
        TgMenuItem('videoChat', s('liveStartVideoChat'), 'msg_video'),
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
      case 'videoChat':
        await _startVideoChat();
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
