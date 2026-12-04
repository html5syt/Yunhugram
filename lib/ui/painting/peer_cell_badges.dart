import 'dart:math' as math;

import 'package:flutter/painting.dart';

import '../theme/theme.dart';
import 'cell_image.dart';
import 'desktop_dialog_style.dart';
import 'desktop_text.dart';
import 'desktop_mention_path.dart';
import 'peer_cell_style.dart';
import 'text_layout.dart';

/// 共用行尾空间，分别按移动端和桌面端样式绘制未读计数与提及。
class PeerCellBadges {
  PeerCellBadges(VoidCallback repaint) : mentionImage = TgCellImage(repaint);

  final TgTextLayout _count = TgTextLayout();
  final TgCellImage mentionImage;
  static const _gap = 5.0;
  static const _desktopMentionSize = 18.0;
  late TextDirection _direction;
  late bool _mentioned;
  late double _trailing, _edgeTop, _countTextTop;
  double _width = 0, _height = 0, _mentionSize = 0, _reserved = 0;

  double get reservedWidth => _reserved;

  void layout({
    required int unread,
    required bool mentioned,
    required PeerCellStyle style,
    required CellEnvironment env,
    required double availableWidth,
  }) {
    _direction = env.direction;
    _mentioned = mentioned;
    _trailing = style.trailing;
    _edgeTop = style.badgeY + style.extra(env.scale);
    final desktop = style == PeerCellStyle.desktopDialog;
    _count.layout(
      unread > 0 ? '$unread' : '',
      desktop
          ? tgDesktopText(
              12,
              DesktopDialogPalette.normal.badgeText,
              semibold: true,
            )
          : Tg.text(
              style == PeerCellStyle.desktopPeer ? 12 : 13,
              color: Tg.background,
              weight: FontWeight.w500,
            ),
      env,
      availableWidth,
    );
    if (desktop) {
      _height = math.max(style.badgeHeight, _count.height);
      _width = unread > 0
          ? math.max(_height, _count.width.round() + style.badgePadding * 2)
          : 0;
    } else {
      _height = math.max(style.badgeHeight, _count.height + 3);
      _width = unread > 0
          ? math.max(8, _count.width.ceilToDouble()) + style.badgePadding * 2
          : 0;
    }
    _mentionSize = desktop ? _desktopMentionSize : _height;
    _reserved =
        (_width > 0 ? _width + (desktop ? _gap : 7) : 0) +
        (mentioned ? _mentionSize + _gap : 0);
    _countTextTop = desktop
        ? ((_height - _count.height.round()) ~/ 2).toDouble()
        : (_height - _count.height) / 2;
  }

  /// 桌面未读数字与摘要共用基线，移动端按固定位置绘制。
  void alignToSubtitle(double baseline) {
    _edgeTop +=
        baseline.round() - _count.alphabeticBaseline.round() - _countTextTop;
  }

  void paint(
    Canvas canvas,
    Paint paint, {
    required double rowWidth,
    required bool muted,
    required DesktopDialogPalette? desktop,
    required TgDialogRowColors dialog,
  }) {
    if (_reserved == 0) return;
    final y = _edgeTop;
    var right = rowWidth - _trailing;
    if (_width > 0) {
      right -= _width;
      final rect = _rect(rowWidth, right, y, _width, _height);
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(_height / 2)),
        paint
          ..color =
              desktop?.badge(muted) ??
              (muted ? dialog.mutedUnread : dialog.unread),
      );
      _count.paint(
        canvas,
        Offset(rect.center.dx - _count.width / 2, rect.top + _countTextTop),
        color: desktop?.badgeText,
      );
      right -= _gap;
    }
    if (!_mentioned) return;
    final rect = _rect(
      rowWidth,
      right - _mentionSize,
      y,
      _mentionSize,
      _mentionSize,
    );
    if (desktop != null) {
      canvas.save();
      canvas.translate(rect.left, rect.top);
      canvas.drawPath(desktopMentionPath, paint..color = desktop.mention);
      canvas.restore();
    } else {
      canvas.drawCircle(rect.center, _height / 2, paint..color = dialog.unread);
      mentionImage.paint(
        canvas,
        Rect.fromCenter(center: rect.center, width: 16, height: 16),
        tint: Tg.background,
      );
    }
  }

  Rect _rect(
    double rowWidth,
    double start,
    double y,
    double width,
    double height,
  ) => Rect.fromLTWH(
    _direction == TextDirection.ltr ? start : rowWidth - start - width,
    y,
    width,
    height,
  );

  void dispose() => _count.dispose();
}
