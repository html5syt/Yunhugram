import 'dart:io';

import 'package:flutter/services.dart';

import 'theme.dart';

const _channel = MethodChannel('yunhugram/window');
(bool, int, int)? _lastApplied;

/// 同步 Windows 桌面端原生标题栏配色至当前主题（对照 Telegram Desktop 标题栏样式）。
void syncDesktopWindowChrome(TgPalette palette) {
  if (!Platform.isWindows) return;
  final dark = palette.brightness == Brightness.dark;
  final captionColor = dark
      ? palette.desktopHeader.surface
      : palette.bar.surface;
  final textColor = dark
      ? const Color(0xff9aa6b2)
      : palette.bar.title;
  final caption = captionColor.toARGB32() & 0x00ffffff;
  final text = textColor.toARGB32() & 0x00ffffff;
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
