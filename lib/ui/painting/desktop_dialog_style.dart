import 'package:flutter/painting.dart';

/// 会话行标题旁的群聊和机器人标记，尺寸与偏移来自桌面原版。
enum DesktopDialogKind {
  person(null, 0, 0),
  group('dialogs_chat', 4, 10),
  bot('dialogs_bot', 3, 11);

  const DesktopDialogKind(this._asset, this.top, this.height);

  static const iconWidth = 16.0;
  static const leading = 1.0;
  static const gap = 3.0;

  final String? _asset;
  final double top, height;

  AssetImage? get image =>
      _asset == null ? null : AssetImage('assets/telegram/$_asset.png');

  double get space => _asset == null ? 0 : leading + iconWidth + gap;
}

/// 桌面原版浅色主题的会话配色，活动会话在悬停时保持活动配色。
enum DesktopDialogPalette {
  normal(Color(0xffffffff), Color(0xff222222), Color(0xff999999)),
  hover(Color(0xfff1f1f1), Color(0xff222222), Color(0xff919191)),
  active(Color(0xff419fd9), Color(0xffffffff), Color(0xffffffff));

  const DesktopDialogPalette(this.background, this.title, this.detail);

  static const blue = Color(0xff40a7e3);

  final Color background, title, detail;

  Color get badgeText => this == active ? background : const Color(0xffffffff);
  Color get mention => this == active ? title : blue;

  Color badge(bool muted) => switch ((this == active, muted)) {
    (true, true) => const Color(0xffc6e1f7),
    (true, false) => const Color(0xffffffff),
    (false, true) => const Color(0xffbbbbbb),
    (false, false) => blue,
  };
}

TextStyle desktopDialogText(
  double size,
  Color color, {
  bool semibold = false,
}) => TextStyle(
  fontFamily: 'TelegramDesktop',
  fontSize: size,
  fontWeight: semibold ? FontWeight.w600 : FontWeight.normal,
  color: color,
);
