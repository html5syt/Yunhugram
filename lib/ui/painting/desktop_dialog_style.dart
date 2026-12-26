import 'dart:ui' show Brightness;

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

const _white = Color(0xffffffff);
const _dayAccent = Color(0xff40a7e3);
const _nightAccent = Color(0xff4082bc);
const _nightMention = Color(0xff6ab3f3);

/// 桌面版浅色和夜间会话配色。活动状态优先于悬停状态。
enum DesktopDialogPalette {
  normal(
    background: _white,
    title: Color(0xff222222),
    detail: Color(0xff999999),
    date: Color(0xff999999),
    unread: _dayAccent,
    mutedUnread: Color(0xffbbbbbb),
    badgeText: _white,
    mention: _dayAccent,
  ),
  hover(
    background: Color(0xfff1f1f1),
    title: Color(0xff222222),
    detail: Color(0xff919191),
    date: Color(0xff919191),
    unread: _dayAccent,
    mutedUnread: Color(0xffbbbbbb),
    badgeText: _white,
    mention: _dayAccent,
  ),
  active(
    background: Color(0xff419fd9),
    title: _white,
    detail: _white,
    date: _white,
    unread: _white,
    mutedUnread: Color(0xffc6e1f7),
    badgeText: Color(0xff419fd9),
    mention: _white,
  ),
  night(
    background: Color(0xff17212b),
    title: Color(0xfff5f5f5),
    detail: Color(0xff7f91a4),
    date: Color(0xff8696a8),
    unread: _nightAccent,
    mutedUnread: Color(0xff3e546a),
    badgeText: _white,
    mention: _nightMention,
  ),
  nightHover(
    background: Color(0xff202b36),
    title: Color(0xffe9e9e9),
    detail: Color(0xff91a3b5),
    date: Color(0xff8495a9),
    unread: _nightAccent,
    mutedUnread: Color(0xff4d5762),
    badgeText: _white,
    mention: _nightMention,
  ),
  nightActive(
    background: Color(0xff2b5278),
    title: _white,
    detail: _white,
    date: _white,
    unread: _white,
    mutedUnread: Color(0xff7aa3ca),
    badgeText: Color(0xff2a5378),
    mention: _white,
  ),
  amoled(
    background: Color(0xff000000),
    title: Color(0xfff5f5f5),
    detail: Color(0xff828282),
    date: Color(0xff787878),
    unread: _nightAccent,
    mutedUnread: Color(0xff454545),
    badgeText: _white,
    mention: _nightMention,
  ),
  amoledHover(
    background: Color(0xff141414),
    title: Color(0xfff5f5f5),
    detail: Color(0xff9a9a9a),
    date: Color(0xff888888),
    unread: _nightAccent,
    mutedUnread: Color(0xff525252),
    badgeText: _white,
    mention: _nightMention,
  ),
  amoledActive(
    background: Color(0xff1e3a56),
    title: _white,
    detail: _white,
    date: _white,
    unread: _white,
    mutedUnread: Color(0xff7aa3ca),
    badgeText: Color(0xff1e3a56),
    mention: _white,
  );

  const DesktopDialogPalette({
    required this.background,
    required this.title,
    required this.detail,
    required this.date,
    required this.unread,
    required this.mutedUnread,
    required this.badgeText,
    required this.mention,
  });

  final Color background,
      title,
      detail,
      date,
      unread,
      mutedUnread,
      badgeText,
      mention;

  Color badge(bool muted) => muted ? mutedUnread : unread;

  static DesktopDialogPalette resolve(
    Brightness brightness, {
    bool selected = false,
    bool hovered = false,
    bool amoled = false,
  }) => switch (brightness) {
    Brightness.light => selected ? active : (hovered ? hover : normal),
    Brightness.dark => amoled
        ? (selected
              ? amoledActive
              : (hovered ? amoledHover : DesktopDialogPalette.amoled))
        : (selected ? nightActive : (hovered ? nightHover : night)),
  };
}
