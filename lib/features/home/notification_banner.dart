import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../core/notifications.dart';
import '../../core/system_tray.dart';
import '../../l10n/strings.dart';
import '../../ui/theme/preferences.dart';
import '../../ui/theme/theme.dart';
import '../../ui/theme/window_chrome.dart';
import 'controller.dart';
import 'models.dart';

/// 格式化托盘菜单与悬停提示中展示的当前账号标识（如 `昵称 (ID: 123456)`）。
String formatTrayAccountLabel(Map<String, dynamic>? user) {
  if (user == null) return '';
  final name = ((user['name'] ?? user['nickname']) as String? ?? '').trim();
  final id = ((user['id'] ?? user['userId'])?.toString() ?? '').trim();
  if (name.isNotEmpty && id.isNotEmpty) return '$name (ID: $id)';
  if (name.isNotEmpty) return name;
  if (id.isNotEmpty) return 'ID: $id';
  return '';
}

/// 跨平台消息通知与桌面系统托盘协调器：
/// - 移动端/竖屏不绘制应用内自定义通知横幅，统一经系统通知通道发送（并自动检查 Android 13+ 通知权限）；
/// - 桌面端不局限在主窗口内绘制横幅，而是调用独立置顶桌面悬浮通知窗口或系统通知，并同步系统托盘状态与未读提示。
class HomeNotificationOverlay extends StatefulWidget {
  const HomeNotificationOverlay({
    required this.home,
    required this.selectedKey,
    required this.onOpen,
    required this.child,
    this.app,
    this.onOpenSettings,
    this.onReturnHome,
    this.onNetworkAvailable,
    super.key,
  });

  final HomeController home;
  final AppController? app;
  final String? selectedKey;
  final ValueChanged<Peer> onOpen;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onReturnHome;
  final VoidCallback? onNetworkAvailable;
  final Widget child;

  @override
  State<HomeNotificationOverlay> createState() =>
      _HomeNotificationOverlayState();
}

class _HomeNotificationOverlayState extends State<HomeNotificationOverlay>
    with WidgetsBindingObserver {
  final _seen = <String, ({int unread, int ts})>{};
  bool _initialized = false;
  bool _askedPermission = false;
  late bool _lifecycleFocused =
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  bool get _windowFocused => _lifecycleFocused && desktopWindowFocused.value;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    desktopWindowFocused.addListener(_onWindowFocusChanged);
    widget.home.conversations.addListener(_onConversationsChanged);
    widget.app?.addListener(_syncTray);
    _bindPlatformCallbacks();
    _snapshot(widget.home.conversations.value);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncTray();
      unawaited(_ensureMobileNotificationPermission());
    });
  }

  void _bindPlatformCallbacks() {
    NotificationService.instance.bind(
      onNetworkAvailable: () {
        if (!mounted) return;
        unawaited(widget.home.retryConnection());
        unawaited(widget.home.refresh());
        widget.onNetworkAvailable?.call();
      },
      onOpenChat: (chatId, chatType) {
        if (!mounted) return;
        final nav = Navigator.maybeOf(context);
        if (nav != null && nav.canPop()) {
          nav.popUntil((route) => route.isFirst);
        }
        if (chatId == 'test' || chatId == '__test__' || chatId.isEmpty) {
          widget.onReturnHome?.call();
          return;
        }
        for (final c in widget.home.conversations.value) {
          if (c.peer.id == chatId && c.peer.type == chatType) {
            widget.onOpen(c.peer);
            return;
          }
        }
        widget.onOpen(Peer(id: chatId, type: chatType, name: chatId));
      },
    );
    SystemTrayService.instance.bind(
      onToggleNotifications: () {
        final app = widget.app;
        if (app == null) return;
        unawaited(
          app.updatePreferences(
            desktopNotifications: !app.preferences.desktopNotifications,
          ),
        );
      },
      onOpenSettings: () {
        if (mounted) widget.onOpenSettings?.call();
      },
    );
  }

  Future<void> _ensureMobileNotificationPermission() async {
    if (_askedPermission || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    _askedPermission = true;
    final prefs = widget.app?.preferences ?? const TgPreferencesData();
    if (!prefs.desktopNotifications) return;
    final has = await NotificationService.instance.hasPermission();
    if (!has) {
      await NotificationService.instance.requestPermission();
    }
  }

  @override
  void didUpdateWidget(HomeNotificationOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.home != widget.home) {
      oldWidget.home.conversations.removeListener(_onConversationsChanged);
      widget.home.conversations.addListener(_onConversationsChanged);
      _seen.clear();
      _initialized = false;
      _snapshot(widget.home.conversations.value);
    }
    if (oldWidget.app != widget.app) {
      oldWidget.app?.removeListener(_syncTray);
      widget.app?.addListener(_syncTray);
    }
    if (widget.selectedKey != null &&
        widget.selectedKey != oldWidget.selectedKey) {
      final sep = widget.selectedKey!.indexOf(':');
      final chatId = sep >= 0
          ? widget.selectedKey!.substring(sep + 1)
          : widget.selectedKey!;
      unawaited(NotificationService.instance.cancelChat(chatId));
    }
    _bindPlatformCallbacks();
    _syncTray();
  }

  void _snapshot(List<Conversation> list) {
    if (list.isEmpty) return;
    for (final c in list) {
      _seen[c.peer.key] = (
        unread: c.unread,
        ts: c.sentAt.millisecondsSinceEpoch,
      );
    }
    _initialized = true;
  }

  int _computeUnreadBadge(List<Conversation> list, TgPreferencesData prefs) {
    var total = 0;
    for (final c in list) {
      if (c.unread <= 0) continue;
      if (c.muted && !prefs.countMutedUnread) continue;
      total += prefs.countUnreadChats ? 1 : c.unread;
    }
    return total;
  }

  void _syncTray() {
    if (!mounted) return;
    final app = widget.app;
    final prefs = app?.preferences ?? TgPreferences.readOf(context);
    final s = Strings(app?.locale ?? const Locale('zh'));
    final unread = _computeUnreadBadge(widget.home.conversations.value, prefs);
    final accountLabel = formatTrayAccountLabel(app?.user);
    final baseTooltip = accountLabel.isNotEmpty
        ? 'Yunhugram ($accountLabel)'
        : 'Yunhugram';
    final tooltip = unread > 0
        ? '$baseTooltip - ${s('trayUnreadTooltip').replaceFirst('Yunhugram - ', '').replaceFirst('{count}', '$unread')}'
        : baseTooltip;
    unawaited(
      SystemTrayService.instance.sync(
        enabled: prefs.showTrayIcon,
        closeToTray: prefs.closeToTray,
        notificationsEnabled: prefs.desktopNotifications,
        unreadCount: unread,
        openLabel: s('trayOpenApp'),
        hideLabel: s('trayHideToTray'),
        muteLabel: s('trayMuteNotifications'),
        unmuteLabel: s('trayUnmuteNotifications'),
        settingsLabel: s('settings'),
        quitLabel: s('trayQuitApp'),
        tooltip: tooltip,
        accountLabel: accountLabel,
      ),
    );
  }

  bool _scopeAllowed(int chatType, TgPreferencesData prefs) => switch (chatType) {
    2 => prefs.notifyGroups,
    3 => prefs.notifyBots,
    _ => prefs.notifyPrivate,
  };

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleFocused = state == AppLifecycleState.resumed;
    _cancelSelectedNotificationIfFocused();
  }

  void _onWindowFocusChanged() {
    _cancelSelectedNotificationIfFocused();
  }

  void _cancelSelectedNotificationIfFocused() {
    if (!_windowFocused || widget.selectedKey == null) return;
    final sep = widget.selectedKey!.indexOf(':');
    final chatId = sep >= 0
        ? widget.selectedKey!.substring(sep + 1)
        : widget.selectedKey!;
    unawaited(NotificationService.instance.cancelChat(chatId));
  }

  void _onConversationsChanged() {
    final list = widget.home.conversations.value;
    _syncTray();
    if (!_initialized) {
      _snapshot(list);
      return;
    }
    final prefs = widget.app?.preferences ??
        (mounted ? TgPreferences.readOf(context) : const TgPreferencesData());
    final palette = mounted ? TgTheme.readOf(context) : null;
    final s = Strings(widget.app?.locale ?? const Locale('zh'));

    final newlyArrived = <Conversation>[];
    for (final c in list) {
      final key = c.peer.key;
      final ts = c.sentAt.millisecondsSinceEpoch;
      final prev = _seen[key];
      _seen[key] = (unread: c.unread, ts: ts);
      final suppressOpenChat = _windowFocused && key == widget.selectedKey;
      if (c.muted || suppressOpenChat || c.unread <= 0) continue;
      if (!prefs.desktopNotifications || !_scopeAllowed(c.peer.type, prefs)) {
        continue;
      }
      final grew = prev != null && (c.unread > prev.unread || ts > prev.ts);
      if (grew) newlyArrived.add(c);
    }

    if (newlyArrived.isEmpty || !mounted) return;
    newlyArrived.sort(
      (a, b) => a.sentAt.millisecondsSinceEpoch.compareTo(
        b.sentAt.millisecondsSinceEpoch,
      ),
    );
    final toDispatch = newlyArrived.length > prefs.notificationMaxCount
        ? newlyArrived.sublist(newlyArrived.length - prefs.notificationMaxCount)
        : newlyArrived;
    for (final item in toDispatch) {
      final title = prefs.showNotificationName ? item.peer.title : 'Yunhugram';
      final body = prefs.inAppPreview && item.preview.trim().isNotEmpty
          ? item.preview.trim()
          : s('chats');
      unawaited(
        NotificationService.instance.showMessageNotification(
          chatId: item.peer.id,
          chatType: item.peer.type,
          title: title,
          body: body,
          sound: prefs.inAppSounds,
          vibrate: prefs.inAppVibrate,
          useNative: prefs.useNativeNotifications,
          corner: prefs.notificationCorner,
          maxCount: prefs.notificationMaxCount,
          dark: palette?.brightness == Brightness.dark,
          avatarUrl: item.peer.avatar,
          customSoundPath: prefs.customNotificationSound,
          flashTaskbar: prefs.flashTaskbar,
          accentRgb: (palette?.accentText.toARGB32() ?? 0xff229af0) & 0xFFFFFF,
        ),
      );
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    desktopWindowFocused.removeListener(_onWindowFocusChanged);
    widget.home.conversations.removeListener(_onConversationsChanged);
    widget.app?.removeListener(_syncTray);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
