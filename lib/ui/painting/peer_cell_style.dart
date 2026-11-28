import 'dart:math' as math;
import 'package:flutter/painting.dart';

/// 行尺寸和内容位置分别取自 Android 的 `DialogCell`、`UserCell` 以及桌面版的 `defaultDialogRow`、`contactsWithStories`。
enum PeerCellStyle {
  dialog(70, 11, 9, 52, 76, 14, 39, 16, 17, 16, 38, 20.666, 15.666, 6.333, 72),
  contact(58, 7, 6, 46, 64, 10, 32, 16, 16, 15, 38, 20.666, 15.666, 6.333, 68),
  desktopDialog(62, 10, 8, 46, 68, 10, 34, 10, 13, 13, 34, 19, 10, 5, 0),
  desktopPeer(52, 18, 5, 42, 70, 7, 27, 7, 13, 13, 34, 19, 18, 5, 0);

  const PeerCellStyle(
    this.height,
    this.avatarX,
    this.avatarY,
    this.avatarSize,
    this.textX,
    this.titleY,
    this.subtitleY,
    this.timeY,
    this.titleSize,
    this.subtitleSize,
    this.badgeY,
    this.badgeHeight,
    this.trailing,
    this.badgePadding,
    this.dividerX,
  );

  final double height,
      avatarX,
      avatarY,
      avatarSize,
      textX,
      titleY,
      subtitleY,
      timeY,
      titleSize,
      subtitleSize,
      badgeY,
      badgeHeight,
      trailing,
      badgePadding,
      dividerX;

  double extra(TextScaler scale) =>
      math.max(0, scale.scale(titleSize) - titleSize);
  double extent(TextScaler scale) => height + extra(scale) * 2;
}
