import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../features/home/models.dart';
import '../desktop/desktop_drop.dart';
import 'theme.dart';

const _channel = MethodChannel('yunhugram/window');
(bool, int, int)? _lastApplied;
String? _lastWindowTitle;
bool _handlerBound = false;

/// 桌面主窗口是否处于最大化状态，供自绘标题栏切换最大化/还原图标。
final ValueNotifier<bool> desktopWindowMaximized = ValueNotifier<bool>(false);

/// 桌面主窗口当前是否处于前台活跃聚焦状态，用于切回窗口时恢复快捷键焦点与后台消息提醒。
final ValueNotifier<bool> desktopWindowFocused = ValueNotifier<bool>(true);

/// 当前桌面窗口标题（含未读消息数），同步给自定义标题栏与系统任务栏标题。
final ValueNotifier<String> desktopWindowTitle = ValueNotifier<String>(
  'Yunhugram',
);

/// 独立会话窗口启动参数（仅含目标会话与非敏感本地配置快照，不含登录凭据）。
typedef DetachedChatLaunch = ({
  Peer peer,
  String? locale,
  String? theme,
  String? themeStyle,
  String? accent,
  String? prefsJson,
  String? deviceId,
  String? cacheDir,
  String? accountId,
  String? userName,
  String? userAvatar,
});

void _ensureChannelHandler() {
  if (_handlerBound || !Platform.isWindows) return;
  _handlerBound = true;
  _channel.setMethodCallHandler((call) async {
    switch (call.method) {
      case 'maximizedChanged' when call.arguments is bool:
        desktopWindowMaximized.value = call.arguments as bool;
      case 'focusChanged' when call.arguments is bool:
        desktopWindowFocused.value = call.arguments as bool;
      case 'filesDragEnter':
        final count = call.arguments is int ? call.arguments as int : 1;
        DesktopFileDrop.instance.handleDragEnter(count);
      case 'filesDragLeave':
        DesktopFileDrop.instance.handleDragLeave();
      case 'filesDropped' when call.arguments is List:
        final paths = (call.arguments as List)
            .whereType<String>()
            .where((p) => p.isNotEmpty)
            .toList(growable: false);
        DesktopFileDrop.instance.handleDropped(paths);
    }
  });
  _channel
      .invokeMethod<bool>('isMaximized')
      .then((value) {
        if (value != null) desktopWindowMaximized.value = value;
      })
      .catchError((_) {});
  _channel
      .invokeMethod<bool>('isFocused')
      .then((value) {
        if (value != null) desktopWindowFocused.value = value;
      })
      .catchError((_) {});
}

/// 桌面自定义标题栏在不同主题下的底色、文字与底线配色（对照 Telegram Desktop）。
({Color background, Color border, Color ink, Color hover})
desktopWindowTitleColors(TgPalette palette) {
  if (palette.brightness == Brightness.light) {
    return (
      background: const Color(0xffefefef),
      border: const Color(0xffdcdcdc),
      ink: const Color(0xff6b6b6b),
      hover: const Color(0xffe0e0e0),
    );
  }
  // 区分深色（Tinted #17212b）与夜间（AMOLED Night #000000）。
  if (palette.isAmoledNight) {
    return (
      background: const Color(0xff000000),
      border: const Color(0xff161616),
      ink: const Color(0xff8e8e93),
      hover: const Color(0xff1c1c1e),
    );
  }
  final tinted = palette.surface.toARGB32() == 0xff17212b;
  if (tinted) {
    return (
      background: const Color(0xff242f3d),
      border: const Color(0xff101921),
      ink: const Color(0xff8c98a4),
      hover: const Color(0xff2e3b4c),
    );
  }
  return (
    background: const Color(0xff1f1f1f),
    border: const Color(0xff121212),
    ink: const Color(0xff8e8e93),
    hover: const Color(0xff2c2c2e),
  );
}

/// 同步 Windows 桌面端原生窗口边框与标题栏配色至当前主题。
void syncDesktopWindowChrome(TgPalette palette) {
  if (!Platform.isWindows) return;
  _ensureChannelHandler();
  final dark = palette.brightness == Brightness.dark;
  final colors = desktopWindowTitleColors(palette);
  final caption = colors.background.toARGB32() & 0x00ffffff;
  final text = colors.ink.toARGB32() & 0x00ffffff;
  final key = (dark, caption, text);
  if (_lastApplied == key) return;
  _lastApplied = key;
  _channel
      .invokeMethod<void>('setTitleBar', {
        'dark': dark,
        'caption': caption,
        'text': text,
      })
      .catchError((_) {});
}

void setDesktopWindowTitle(String title) {
  if (desktopWindowTitle.value != title) {
    final phase = SchedulerBinding.instance.schedulerPhase;
    if (phase == SchedulerPhase.persistentCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks) {
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (desktopWindowTitle.value != title) {
          desktopWindowTitle.value = title;
        }
      });
    } else {
      desktopWindowTitle.value = title;
    }
  }
  if (!Platform.isWindows || _lastWindowTitle == title) return;
  _lastWindowTitle = title;
  _channel.invokeMethod<void>('setTitle', title).catchError((_) {});
}

void startDesktopWindowDrag() {
  if (!Platform.isWindows) return;
  _channel.invokeMethod<void>('startDrag').catchError((_) {});
}

void minimizeDesktopWindow() {
  if (!Platform.isWindows) return;
  _channel.invokeMethod<void>('minimize').catchError((_) {});
}

void toggleDesktopWindowMaximize() {
  if (!Platform.isWindows) return;
  _channel.invokeMethod<void>('toggleMaximize').catchError((_) {});
}

void closeDesktopWindow() {
  if (!Platform.isWindows) return;
  _channel.invokeMethod<void>('close').catchError((_) {});
}

/// 在 Windows 上拉起独立原生对话窗口；若平台不支持则返回 false 以回退到内置浮动窗口。
Future<bool> openNativeChatWindow(
  Peer peer, {
  String? locale,
  String? theme,
  String? themeStyle,
  String? accent,
  String? prefsJson,
  String? deviceId,
  String? cacheDir,
  String? accountId,
  String? userName,
  String? userAvatar,
}) async {
  if (!Platform.isWindows) return false;
  try {
    final payload = base64Url.encode(
      utf8.encode(
        jsonEncode({
          'id': peer.id,
          'type': peer.type,
          'name': peer.name,
          'remark': peer.remark,
          'avatar': peer.avatar,
          'locale': ?locale,
          'theme': ?theme,
          'themeStyle': ?themeStyle,
          'accent': ?accent,
          'prefs': ?prefsJson,
          'deviceId': ?deviceId,
          'cacheDir': ?cacheDir,
          'accountId': ?accountId,
          'userName': ?userName,
          'userAvatar': ?userAvatar,
        }),
      ),
    );
    final ok = await _channel.invokeMethod<bool>('openChatWindow', payload);
    return ok == true;
  } catch (_) {
    return false;
  }
}

/// 从启动参数解析 `--chat-window=<base64url>`，用于独立对话窗口启动直达聊天页。
DetachedChatLaunch? parseDetachedChatLaunchArg(List<String> args) {
  const prefix = '--chat-window=';
  for (final arg in args) {
    if (!arg.startsWith(prefix)) continue;
    try {
      final raw = utf8.decode(base64Url.decode(arg.substring(prefix.length)));
      final map = jsonDecode(raw);
      if (map is! Map) continue;
      final id = map['id']?.toString() ?? '';
      final type = (map['type'] as num?)?.toInt() ?? 1;
      if (id.isEmpty) continue;
      return (
        peer: Peer(
          id: id,
          type: type,
          name: map['name']?.toString() ?? '',
          remark: map['remark']?.toString() ?? '',
          avatar: map['avatar']?.toString() ?? '',
        ),
        locale: map['locale'] as String?,
        theme: map['theme'] as String?,
        themeStyle: map['themeStyle'] as String?,
        accent: map['accent'] as String?,
        prefsJson: map['prefs'] as String?,
        deviceId: map['deviceId'] as String?,
        cacheDir: map['cacheDir'] as String?,
        accountId: map['accountId'] as String?,
        userName: map['userName'] as String?,
        userAvatar: map['userAvatar'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
  return null;
}

Peer? parseDetachedChatArg(List<String> args) =>
    parseDetachedChatLaunchArg(args)?.peer;

/// 独立音视频通话窗口启动参数。
typedef DetachedLiveLaunch = ({
  String chatId,
  int chatType,
  String title,
  String roomId,
  String selfId,
  String selfName,
  String selfAvatar,
  List<String> inviteUserIds,
  int ipcPort,
  String? locale,
  String? theme,
  String? themeStyle,
  String? accent,
  String? prefsJson,
  String? deviceId,
  String? cacheDir,
  String? accountId,
});

Future<void> setDesktopWindowFullscreen(bool fullscreen) async {
  if (!Platform.isWindows) return;
  try {
    await _channel.invokeMethod<void>('setFullscreen', fullscreen);
  } catch (_) {}
}

void setDesktopAlwaysOnTop(bool pinned) {
  if (!Platform.isWindows) return;
  _channel.invokeMethod<void>('setAlwaysOnTop', pinned).catchError((_) {});
}

void focusDesktopWindow() {
  if (!Platform.isWindows) return;
  _channel.invokeMethod<void>('focusWindow').catchError((_) {});
}

void resizeDesktopWindow(int width, int height) {
  if (!Platform.isWindows) return;
  _channel
      .invokeMethod<void>('resizeWindow', {'width': width, 'height': height})
      .catchError((_) {});
}

/// 在 Windows 桌面端拉起独立音视频通话窗口（对标 Telegram Desktop `Calls::Group::Panel`）。
Future<bool> openNativeLiveWindow({
  required String chatId,
  required int chatType,
  required String title,
  required String selfId,
  required String selfName,
  required int ipcPort,
  String selfAvatar = '',
  String roomId = '',
  List<String> inviteUserIds = const [],
  String? locale,
  String? theme,
  String? themeStyle,
  String? accent,
  String? prefsJson,
  String? deviceId,
  String? cacheDir,
  String? accountId,
}) async {
  if (!Platform.isWindows) return false;
  try {
    final payload = base64Url.encode(
      utf8.encode(
        jsonEncode({
          'chatId': chatId,
          'chatType': chatType,
          'title': title,
          'roomId': roomId,
          'selfId': selfId,
          'selfName': selfName,
          'selfAvatar': selfAvatar,
          'inviteUserIds': inviteUserIds,
          'ipcPort': ipcPort,
          'locale': ?locale,
          'theme': ?theme,
          'themeStyle': ?themeStyle,
          'accent': ?accent,
          'prefs': ?prefsJson,
          'deviceId': ?deviceId,
          'cacheDir': ?cacheDir,
          'accountId': ?accountId,
        }),
      ),
    );
    final ok = await _channel.invokeMethod<bool>('openLiveWindow', payload);
    return ok == true;
  } catch (_) {
    return false;
  }
}

/// 从启动参数解析 `--live-window=<base64url>`。
DetachedLiveLaunch? parseDetachedLiveLaunchArg(List<String> args) {
  const prefix = '--live-window=';
  for (final arg in args) {
    if (!arg.startsWith(prefix)) continue;
    try {
      final raw = utf8.decode(base64Url.decode(arg.substring(prefix.length)));
      final map = jsonDecode(raw);
      if (map is! Map) continue;
      final chatId = map['chatId']?.toString() ?? '';
      if (chatId.isEmpty) continue;
      return (
        chatId: chatId,
        chatType: (map['chatType'] as num?)?.toInt() ?? 2,
        title: map['title']?.toString() ?? '',
        roomId: map['roomId']?.toString() ?? '',
        selfId: map['selfId']?.toString() ?? '',
        selfName: map['selfName']?.toString() ?? '',
        selfAvatar: map['selfAvatar']?.toString() ?? '',
        inviteUserIds: [
          for (final id in (map['inviteUserIds'] as List? ?? const []))
            if (id != null) id.toString(),
        ],
        ipcPort: (map['ipcPort'] as num?)?.toInt() ?? 0,
        locale: map['locale'] as String?,
        theme: map['theme'] as String?,
        themeStyle: map['themeStyle'] as String?,
        accent: map['accent'] as String?,
        prefsJson: map['prefs'] as String?,
        deviceId: map['deviceId'] as String?,
        cacheDir: map['cacheDir'] as String?,
        accountId: map['accountId'] as String?,
      );
    } catch (_) {
      return null;
    }
  }
  return null;
}
