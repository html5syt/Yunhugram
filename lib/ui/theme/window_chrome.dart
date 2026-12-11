import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../features/home/models.dart';
import 'theme.dart';

const _channel = MethodChannel('yunhugram/window');
(bool, int, int)? _lastApplied;
bool _handlerBound = false;

/// 桌面主窗口是否处于最大化状态，供自绘标题栏切换最大化/还原图标。
final ValueNotifier<bool> desktopWindowMaximized = ValueNotifier<bool>(false);

void _ensureChannelHandler() {
  if (_handlerBound || !Platform.isWindows) return;
  _handlerBound = true;
  _channel.setMethodCallHandler((call) async {
    if (call.method == 'maximizedChanged' && call.arguments is bool) {
      desktopWindowMaximized.value = call.arguments as bool;
    }
  });
  _channel
      .invokeMethod<bool>('isMaximized')
      .then((value) {
        if (value != null) desktopWindowMaximized.value = value;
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
  // 区分深色（Tinted #17212b）与夜间（Night #181819）。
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
  if (!Platform.isWindows) return;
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
Future<bool> openNativeChatWindow(Peer peer) async {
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
Peer? parseDetachedChatArg(List<String> args) {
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
      return Peer(
        id: id,
        type: type,
        name: map['name']?.toString() ?? '',
        remark: map['remark']?.toString() ?? '',
        avatar: map['avatar']?.toString() ?? '',
      );
    } catch (_) {
      return null;
    }
  }
  return null;
}
