import 'dart:async';
import '../contacts/add_panel.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../../app/controller.dart';
import '../../core/client.dart';
import '../../core/deep_link.dart';
import '../../l10n/strings.dart';
import '../../ui/platform.dart';
import '../../ui/controls/menu.dart';
import '../../ui/dialogs.dart';
import '../messages/info/chat_info.dart';
import '../../ui/theme/theme.dart';
import '../../ui/painting/desktop_text.dart';
import '../messages/page.dart';
import '../messages/wallpaper/desktop_wallpaper.dart';
import '../live/live_active_bars.dart';
import '../settings/recording_merge_dialog.dart';
import '../settings/recording_merge_floating.dart';
import '../settings/recording_merge_manager.dart';
import '../live/incoming_call_overlay.dart';
import '../live/live_call_page.dart';
import '../live/live_session_manager.dart';
import '../messages/wallpaper/wallpaper.dart';
import '../../ui/theme/window_chrome.dart';
import 'adaptive.dart';
import 'bot_panel.dart';
import 'detached_chat_window.dart';
import 'group_panel.dart';
import 'controller.dart';
import 'folders/settings.dart';
import 'menu_actions.dart';
import '../profile/subpage.dart';
import 'models.dart';
import 'notification_banner.dart';
import 'panel.dart';
import '../settings/desktop_modal.dart';
import '../settings/page.dart';
import 'search.dart';
import '../../ui/toast.dart';

/// 只管理选择、菜单和页面切换；布局与列表显示由独立组件承担。
class HomePage extends StatefulWidget {
  const HomePage({required this.app, required this.strings, super.key});
  final AppController app;
  final Strings strings;
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  late final _client = widget.app.client!;
  late final _home = HomeController(
    _client,
    widget.app.generation,
    accountId: widget.app.user!['id'] as String,
    initialConnection: widget.app.currentConnection,
  )..refresh();
  late final _search = HomeSearch(_client);
  final _input = TextEditingController();
  final _focus = FocusNode();
  final _pageFocus = FocusNode(debugLabel: 'homePageFocus');
  final _detached = DetachedChatManager();
  int _tab = 0;
  bool _searching = false;
  bool _settingsOpen = false;
  bool _sortName = false;
  Peer? _selected;
  int _selectedInitialUnread = 0;
  Timer? _markReadTimer;
  Timer? _incomingCallTimer;
  StreamSubscription<Map<String, dynamic>>? _liveInviteSub;
  String? _activeIncomingRoomId;
  final Set<String> _handledIncomingRooms = <String>{};
  Strings get s => widget.strings;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    desktopWindowFocused.addListener(_onWindowFocusChanged);
    HardwareKeyboard.instance.addHandler(_onGlobalKeyEvent);
    _home.conversations.addListener(_syncWindowTitle);
    LiveSessionManager.instance.onFocusMainRequested = _openCallConversation;
    LiveSessionManager.instance.onCallNotice = _showCallNotice;
    LiveSessionManager.instance.onAutoMergeRequested = _handleDetachedAutoMerge;
    IncomingCallBridge.bindNativeActions(_handleNativeIncomingCallAction);
    _liveInviteSub = _client.updates.listen(_onHomeCoreUpdate);
    unawaited(_checkPendingIncomingCalls());
    _incomingCallTimer = Timer.periodic(
      const Duration(seconds: 6),
      (_) => unawaited(_pollIncomingCallInvite()),
    );
    YunhuDeepLinkBridge.instance.bindHost(
      client: _client,
      generation: widget.app.generation,
      onOpenPeer: _open,
      onDeepLink: _handleDeepLink,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncWindowTitle();
      final shortest = View.of(context).display.size.shortestSide.round();
      unawaited(ChatWallpaper.warmUp(shortest));
    });
  }

  void _syncWindowTitle() {
    final base = _selected?.title.isNotEmpty == true
        ? _selected!.title
        : 'Yunhugram';
    final totalUnread = _home.conversations.value.fold<int>(
      0,
      (sum, c) => sum + (c.unread > 0 ? c.unread : 0),
    );
    setDesktopWindowTitle(totalUnread > 0 ? '$base – ($totalUnread)' : base);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _restoreFocusAndRead();
    }
  }

  void _onWindowFocusChanged() {
    if (desktopWindowFocused.value) {
      _restoreFocusAndRead();
    }
  }

  void _restoreFocusAndRead() {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if ((route == null || route.isCurrent) && !_pageFocus.hasFocus) {
        _pageFocus.requestFocus();
      }
    });
    final active = _selected;
    if (active != null) {
      final hasUnread = _home.conversations.value.any(
        (c) => c.peer.key == active.key && c.unread > 0,
      );
      if (hasUnread) {
        unawaited(_markRead(active, refreshList: true));
      }
    }
  }

  /// 窗口最小化或切出再返回后若焦点停留在根作用域，保证按 Esc 仍可关闭当前聊天。
  bool _onGlobalKeyEvent(KeyEvent event) {
    if (!mounted || event is! KeyDownEvent) return false;
    if (event.logicalKey != LogicalKeyboardKey.escape) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    if (_pageFocus.hasFocus) return false;
    if (!_settingsOpen && !_searching && _selected == null) return false;
    _back();
    _pageFocus.requestFocus();
    return true;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    desktopWindowFocused.removeListener(_onWindowFocusChanged);
    HardwareKeyboard.instance.removeHandler(_onGlobalKeyEvent);
    _markReadTimer?.cancel();
    _incomingCallTimer?.cancel();
    unawaited(_liveInviteSub?.cancel());
    IncomingCallBridge.bindNativeActions(null);
    if (LiveSessionManager.instance.onFocusMainRequested == _openCallConversation) {
      LiveSessionManager.instance.onFocusMainRequested = null;
    }
    if (LiveSessionManager.instance.onCallNotice == _showCallNotice) {
      LiveSessionManager.instance.onCallNotice = null;
    }
    if (LiveSessionManager.instance.onAutoMergeRequested ==
        _handleDetachedAutoMerge) {
      LiveSessionManager.instance.onAutoMergeRequested = null;
    }
    YunhuDeepLinkBridge.instance.unbindHost(_handleDeepLink);
    _home.conversations.removeListener(_syncWindowTitle);
    _home.dispose();
    _search.dispose();
    _input.dispose();
    _focus.dispose();
    _pageFocus.dispose();
    _detached.dispose();
    super.dispose();
  }

  void _tabChanged(int value) {
    setState(() {
      _tab = value;
      _settingsOpen = false;
      _searching = false;
    });
    _focus.unfocus();
    _input.clear();
    _search.change('');
  }

  bool get _wide {
    final media = MediaQuery.of(context);
    return HomeAdaptive.isWide(
      media.size.width - media.padding.horizontal,
      desktop: tgIsDesktopLayout(context),
    );
  }

  void _startSearch() {
    if (_selected != null && !_wide) return;
    if (!_searching) {
      setState(() {
        _settingsOpen = false;
        _searching = true;
      });
    }
    if (tgIsDesktopLayout(context) && !_focus.hasFocus) _focus.requestFocus();
  }

  void _openSettings() {
    if (tgIsDesktopLayout(context)) {
      unawaited(showDesktopSettingsModal(context, widget.app, _home));
    } else {
      unawaited(openSettings(context, widget.app, _home));
    }
  }

  bool Function()? _chatBackHandler;

  void _back() {
    if (!_settingsOpen &&
        _selected != null &&
        (_chatBackHandler?.call() ?? false)) {
      return;
    }
    if (_settingsOpen) {
      setState(() => _settingsOpen = false);
    } else if (_selected != null && !_wide) {
      setState(() => _selected = null);
      _syncWindowTitle();
    } else if (_searching) {
      _tabChanged(_tab);
    } else {
      setState(() => _selected = null);
      _syncWindowTitle();
    }
  }

  void _handleDetachedAutoMerge(Map<String, dynamic> req) {
    if (!mounted) return;
    final manifestPath = (req['manifestPath'] as String?)?.trim() ?? '';
    if (manifestPath.isEmpty) return;
    final format = (req['format'] as String?)?.trim() ?? 'mp4';
    final singleTrack = req['singleTrack'] != false;
    final resolution = (req['resolution'] as String?)?.trim() ?? '1080p';
    final fps = (req['fps'] as num?)?.toInt() ?? 60;
    unawaited(
      RecordingMergeManager.instance.startMerge(
        client: _client,
        manifestPath: manifestPath,
        format: format,
        singleTrack: singleTrack,
        resolution: resolution,
        fps: fps,
        startMinimized: true,
      ),
    );
  }

  void _openCallConversation(String chatId, int chatType) {
    if (!mounted || chatId.isEmpty) return;
    focusDesktopWindow();
    Peer? target;
    for (final c in _home.conversations.value) {
      if (c.peer.id == chatId && (chatType <= 0 || c.peer.type == chatType)) {
        target = c.peer;
        break;
      }
    }
    target ??= Peer(
      id: chatId,
      type: chatType > 0 ? chatType : 2,
      name: LiveSessionManager.instance.title.isNotEmpty
          ? LiveSessionManager.instance.title
          : chatId,
      avatar: LiveSessionManager.instance.avatarUrl,
    );
    _open(target);
  }

  void _onHomeCoreUpdate(Map<String, dynamic> event) {
    if (event['@type'] != 'updateLive') return;
    unawaited(_pollIncomingCallInvite());
  }

  Future<void> _checkPendingIncomingCalls() async {
    final pending = await IncomingCallBridge.consumePendingAction();
    if (!mounted) return;
    if (pending != null) {
      _handleNativeIncomingCallAction(pending.action, pending.info);
      return;
    }
    await _pollIncomingCallInvite();
  }

  void _handleNativeIncomingCallAction(String action, IncomingCallInfo info) {
    if (!mounted) return;
    if (action == 'accept') {
      _handledIncomingRooms.add(info.roomId);
      IncomingCallBridge.dismissActiveDialog();
      unawaited(_acceptIncomingCall(info));
    } else if (action == 'decline') {
      _handledIncomingRooms.add(info.roomId);
      IncomingCallBridge.dismissActiveDialog();
      unawaited(_declineIncomingCall(info));
    } else {
      unawaited(_presentIncomingCall(info));
    }
  }

  Future<void> _pollIncomingCallInvite() async {
    if (!mounted || LiveSessionManager.instance.hasActiveCall) return;
    try {
      final res = await _client.request('getCallingLive', const {});
      if (!mounted) return;
      final info = IncomingCallInfo.fromCallingApi(res);
      if (info == null) return;
      if (_activeIncomingRoomId == info.roomId ||
          _handledIncomingRooms.contains(info.roomId)) {
        return;
      }
      await _presentIncomingCall(info);
    } catch (_) {}
  }

  Future<void> _presentIncomingCall(IncomingCallInfo info) async {
    if (!mounted || _activeIncomingRoomId == info.roomId) return;
    _activeIncomingRoomId = info.roomId;
    final accepted = await showIncomingCallDialog(
      context: context,
      info: info,
      strings: s,
    );
    _activeIncomingRoomId = null;
    _handledIncomingRooms.add(info.roomId);
    if (!mounted) return;
    if (accepted == true) {
      await _acceptIncomingCall(info);
    } else if (accepted == false) {
      await _declineIncomingCall(info);
    }
  }

  Future<void> _acceptIncomingCall(IncomingCallInfo info) async {
    if (!mounted) return;
    await openLiveCallPage(
      context: context,
      client: _client,
      strings: s,
      chatId: info.chatId,
      chatType: info.chatType,
      initialTitle: info.title,
      selfId: widget.app.activeAccountId ?? '',
      selfName: (widget.app.user?['name'] as String?) ?? '',
      selfAvatar: (widget.app.user?['avatarUrl'] as String?) ?? '',
      chatAvatar: info.callerAvatar,
      initialRoomId: info.roomId,
    );
  }

  Future<void> _declineIncomingCall(IncomingCallInfo info) async {
    try {
      await _client.request('refuseLiveCall', {'roomId': info.roomId});
    } catch (_) {}
  }

  void _showCallNotice(String noticeKey) {
    if (!mounted || noticeKey.isEmpty) return;
    showTgToast(context, s(noticeKey), error: true);
  }

  Future<void> _handleDeepLink(Uri uri) async {
    if (!mounted) return;
    await openChatLink(
      context,
      s,
      uri,
      client: _client,
      generation: widget.app.generation,
      onOpenPeer: _open,
    );
  }

  void _open(Peer p) {
    var unread = 0;
    for (final c in _home.conversations.value) {
      if (c.peer.key == p.key) {
        unread = c.unread;
        break;
      }
    }
    setState(() {
      _selected = p;
      _selectedInitialUnread = unread;
      _settingsOpen = false;
    });
    _syncWindowTitle();
    _markReadTimer?.cancel();
    // 有未读消息时保留到用户滚动阅读至底部再上报已读；无未读时维持轻量已读同步。
    if (unread == 0) {
      _markReadTimer = Timer(const Duration(milliseconds: 350), () {
        if (!mounted || _selected?.key != p.key) return;
        unawaited(_markRead(p, refreshList: false));
      });
    }
  }

  Future<void> _markRead(Peer p, {required bool refreshList}) async {
    try {
      await _client.request('markRead', {'chatId': p.id});
      if (mounted && refreshList) {
        await _home.refresh();
      }
    } on ClientError catch (e) {
      if (mounted) {
        _home.chatError.value = e.message;
      }
    }
  }

  Future<void> _openInNewWindow(Peer peer) async {
    final snap = AppController.latestDetachedSnapshot;
    final launched = await openNativeChatWindow(
      peer,
      locale: widget.app.locale.languageCode,
      theme: widget.app.theme.name,
      themeStyle: widget.app.themeStyle?.name,
      accent: widget.app.accent.name,
      prefsJson: snap?.prefsJson,
      deviceId: snap?.deviceId,
      cacheDir: snap?.cacheDir,
      accountId: widget.app.activeAccountId,
      userName: widget.app.user?['name'] as String?,
      userAvatar: widget.app.user?['avatarUrl'] as String?,
    );
    if (!launched && mounted) {
      _detached.open(peer);
    }
  }

  Future<void> _conversationMenu(
    BuildContext anchor,
    Conversation c,
    Offset? position,
  ) async {
    final desktop = tgIsDesktopLayout(context);
    final isGroup = c.peer.type == 2;
    final pinned = _home.isPinned(c.peer.key);
    final items = <TgMenuItem>[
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
      if (c.unread > 0)
        TgMenuItem('markRead', s('markAsRead'), 'ic_ab_done'),
      TgMenuItem(
        'mute',
        s(c.muted ? 'unmuteChat' : 'muteChat'),
        'msg_mute',
      ),
      TgMenuItem(
        'pin',
        s(pinned ? 'unpinChat' : 'pinChat'),
        'msg_pin',
        groupStart: true,
      ),
      TgMenuItem(
        'folders',
        s('addToFolder'),
        'msg_groups',
        desktopIcon: 'groups_create',
      ),
      TgMenuItem('copyId', s('copyChatId'), 'menu_copy_s'),
      if (isGroup)
        TgMenuItem(
          'leave',
          s('leaveGroup'),
          'msg_leave',
          desktopIcon: 'leave',
          destructive: true,
          groupStart: true,
        ),
      TgMenuItem(
        'delete',
        s('deleteChat'),
        'msg_delete',
        destructive: true,
        groupStart: !isGroup,
      ),
    ];
    final action = await showTgMenu(
      anchor,
      items,
      label: c.peer.title,
      position: position,
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'newWindow':
        await _openInNewWindow(c.peer);
      case 'markRead':
        await _markRead(c.peer, refreshList: true);
      case 'mute':
        try {
          await _client.request('setChatMuted', {
            'chatId': c.peer.id,
            'muted': !c.muted,
          });
          if (mounted) await _home.refresh(force: true);
        } on ClientError catch (e) {
          if (mounted) showTgToast(context, e.message, error: true);
        }
      case 'pin':
        _home.togglePin(c.peer.key);
      case 'folders':
        if (desktop) {
          await showDesktopSettingsModal(
            context,
            widget.app,
            _home,
            initialSection: DesktopSettingsSection.folders,
          );
        } else {
          await openProfilePage<void>(
            context,
            widget.app,
            (_) => FolderSettings(app: widget.app, home: _home, strings: s),
          );
        }
      case 'copyId':
        await Clipboard.setData(ClipboardData(text: c.peer.id));
        if (mounted) showTgToast(context, s('copied'));
      case 'info':
        await openChatInfo(
          context,
          _client,
          c.peer,
          s,
          selfId: widget.app.activeAccountId,
          onChanged: () => _home.refresh(force: true),
        );
      case 'leave':
        if (!await confirmTg(
              context,
              s,
              s('leaveGroup'),
              s('leaveGroupConfirm'),
              action: 'leave',
            ) ||
            !mounted) {
          return;
        }
        try {
          await _client.request('leaveGroup', {'groupId': c.peer.id});
          if (mounted) {
            if (_selected?.key == c.peer.key) setState(() => _selected = null);
            await _home.refresh(force: true);
          }
        } on ClientError catch (e) {
          if (mounted) showTgToast(context, e.message, error: true);
        }
      case 'delete':
        await _delete(c);
    }
  }

  Future<void> _delete(Conversation c) async {
    if (!await confirmTg(
      context,
      s,
      s('deleteChatConfirm'),
      '',
      action: 'delete',
    )) {
      return;
    }
    try {
      await _client.request('removeConversation', {'chatId': c.peer.id});
      if (mounted) {
        await _home.refresh(force: true);
      }
    } on ClientError catch (e) {
      if (mounted) {
        showTgToast(context, e.message, error: true);
      }
    }
  }

  void _toggleContactSort() => setState(() => _sortName = !_sortName);

  Future<void> _menu(BuildContext anchor) async {
    final action = await chooseHomeMenu(anchor, _tab, _sortName, s);
    if (!mounted) {
      return;
    }
    switch (action) {
      case 'addContact':
        final added = await showTgPanel<bool>(
          context,
          (_) => AddContactPanel(
            client: _client,
            strings: s,
            initialType: 1,
          ),
          label: s('addContact'),
        );
        if (added == true && mounted) {
          showTgToast(context, s('added'));
          await _home.refresh(force: true);
        }
      case 'createGroup':
        final groupId = await showTgPanel<String>(
          context,
          (_) => CreateGroupPanel(client: _client, strings: s),
          label: s('createGroup'),
        );
        if (groupId != null && mounted) {
          await _home.refresh(force: true);
        }
      case 'addGroup':
        final added = await showTgPanel<bool>(
          context,
          (_) => AddContactPanel(
            client: _client,
            strings: s,
            initialType: 2,
          ),
          label: s('addGroup'),
        );
        if (added == true && mounted) {
          showTgToast(context, s('added'));
          await _home.refresh(force: true);
        }
      case 'createBot':
        final created = await showTgPanel<bool>(
          context,
          (_) => BotPanel(
            client: _client,
            strings: s,
            avatar: widget.app.user!['avatarUrl'] as String,
          ),
          label: s('createBot'),
        );
        if (created == true && mounted) {
          await _home.refresh(force: true);
        }
      case 'refresh':
        await _home.refresh(force: true);
      case 'sort':
        _toggleContactSort();
      case 'logout':
        await confirmLogout(context, widget.app, s);
    }
  }

  Widget _details(bool back) => _settingsOpen
      ? SettingsView(
          app: widget.app,
          home: _home,
          onBack: _back,
          inColumn: !back,
        )
      : MessagePage(
          key: ValueKey(_selected!.key),
          client: _client,
          peer: _selected!,
          selfId: widget.app.activeAccountId,
          selfName: (widget.app.user?['name'] as String?) ?? '',
          selfAvatar: (widget.app.user?['avatarUrl'] as String?) ?? '',
          onOpenPeer: _open,
          generation: widget.app.generation,
          strings: s,
          onBack: back ? _back : null,
          onSent: () => _home.refresh(),
          onRegisterBackHandler: (handler) => _chatBackHandler = handler,
          initialUnreadCount: _selectedInitialUnread,
          onReachedBottom: () {
            final current = _selected;
            if (current != null) {
              unawaited(_markRead(current, refreshList: true));
            }
          },
        );
  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.keyF, control: true):
          _startSearch,
      const SingleActivator(LogicalKeyboardKey.keyF, meta: true): _startSearch,
      const SingleActivator(LogicalKeyboardKey.escape): _back,
    },
    child: Focus(
      focusNode: _pageFocus,
      autofocus: true,
      child: DesktopDetachedChatLayer(
        manager: _detached,
        client: _client,
        selfId: widget.app.activeAccountId,
        selfName: (widget.app.user?['name'] as String?) ?? '',
        selfAvatar: (widget.app.user?['avatarUrl'] as String?) ?? '',
        onOpenPeer: _open,
        generation: widget.app.generation,
        strings: s,
        onSent: () => _home.refresh(),
        child: Stack(
          fit: StackFit.expand,
          children: [
            HomeNotificationOverlay(
          home: _home,
          app: widget.app,
          selectedKey: _selected?.key,
          onOpen: _open,
          onOpenSettings: _openSettings,
          onNetworkAvailable: () => unawaited(_pollIncomingCallInvite()),
          onReturnHome: () {
            if (!mounted) return;
            setState(() {
              _searching = false;
              _settingsOpen = false;
              _selected = null;
              _tab = 0;
            });
          },
          child: HomeAdaptive(
        left: HomePanel(
          app: widget.app,
          home: _home,
          strings: s,
          tab: _tab,
          sortName: _sortName,
          onSort: _toggleContactSort,
          search: _search,
          searching: _searching,
          input: _input,
          focus: _focus,
          onTab: _tabChanged,
          onSearch: _startSearch,
          onMenu: _menu,
          onSettings: _openSettings,
          onBack: _back,
          onOpen: _open,
          onDelete: _delete,
          onConversationMenu: _conversationMenu,
          selected: _selected?.key,
        ),
        details: _details,
        detailTopBar: DesktopActiveCallBar(strings: s),
        detailsUseWindowInsets:
            !_settingsOpen && MessagePage.usesWindowInsetsOf(context),
        placeholder: _EmptyChatPlaceholder(label: s('chooseChat')),
        selected: _settingsOpen || _selected != null,
        searching: _searching,
        onBack: _back,
      ),
      ),
            MobileCallPipOverlay(
              strings: s,
              onExpand: () {
                final ctrl = LiveSessionManager.instance.inProcessController;
                if (ctrl != null && mounted) {
                  unawaited(
                    openMobileLiveCallSheet(
                      context: context,
                      controller: ctrl,
                      strings: s,
                    ),
                  );
                }
              },
            ),
            RecordingMergePipOverlay(
              strings: s,
              onExpand: () {
                if (!mounted) return;
                unawaited(
                  showRecordingMergeDialog(
                    context: context,
                    client: _client,
                    strings: s,
                  ),
                );
              },
            ),
          ],
        ),
      ),
    ),
  );
}


/// 复刻 Telegram Desktop 空会话占位：绘制聊天壁纸并居中显示半透明胶囊提示。
class _EmptyChatPlaceholder extends StatelessWidget {
  const _EmptyChatPlaceholder({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final pill = Center(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: palette.desktopDateBackground,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Text(
            label,
            style: tgIsDesktopLayout(context)
                ? tgDesktopText(13, const Color(0xffffffff), semibold: true)
                : Tg.text(
                    14,
                    color: const Color(0xffffffff),
                    weight: FontWeight.w500,
                  ),
          ),
        ),
      ),
    );
    final updates = Listenable.merge(const []);
    return tgIsDesktopLayout(context)
        ? DesktopChatWallpaper(updates: updates, child: pill)
        : ChatWallpaper(updates: updates, child: pill);
  }
}
