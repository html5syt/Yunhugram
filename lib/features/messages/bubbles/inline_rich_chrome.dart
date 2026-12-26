import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../ui/painting/desktop_text.dart';
import '../../../ui/theme/theme.dart';
import '../info/group_roles.dart';
import 'bubble_outline.dart';
import 'desktop_bubble_tail.dart';

/// 按 Telegram 原版轮廓绘制内联 A2UI 与 HTML 消息气泡的背景、尾尖、阴影与撤回描边。
class InlineBubbleBackgroundPainter extends CustomPainter {
  InlineBubbleBackgroundPainter({
    required this.desktop,
    required this.outgoing,
    required this.right,
    required this.joinAbove,
    required this.joinBelow,
    required this.cornerRadius,
    required this.colors,
    required this.dark,
    required this.recalled,
    required this.recalledBorder,
    this.desktopShadow,
    this.tail,
  }) : super(repaint: tail);

  final bool desktop;
  final bool outgoing;
  final bool right;
  final bool joinAbove;
  final bool joinBelow;
  final double cornerRadius;
  final TgBubbleColors colors;
  final bool dark;
  final bool recalled;
  final Color recalledBorder;
  final Color? desktopShadow;
  final DesktopBubbleTail? tail;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final rect = Offset.zero & size;
    final paint = Paint()..isAntiAlias = true;

    if (desktop) {
      final large = Radius.circular(cornerRadius);
      final small = Radius.circular(math.min(6.0, cornerRadius));
      final top = joinAbove ? small : large;
      final lower = joinBelow ? small : Radius.zero;
      final outline = RRect.fromRectAndCorners(
        rect,
        topLeft: right ? large : top,
        topRight: right ? top : large,
        bottomLeft: right ? large : lower,
        bottomRight: right ? lower : large,
      ).scaleRadii();
      final fill = recalled
          ? Color.alphaBlend(
              recalledBorder.withValues(alpha: dark ? 0.14 : 0.08),
              colors.fill,
            )
          : colors.fill;
      paintDesktopBubble(
        canvas,
        outline,
        paint,
        fill: fill,
        shadow: desktopShadow ?? const Color(0x00000000),
        joinedBelow: joinBelow,
        right: right,
        tail: joinBelow ? null : tail,
        borderColor: recalled ? recalledBorder.withValues(alpha: 0.72) : null,
        borderWidth: recalled ? 1.35 : 0,
      );
      return;
    }

    final path = bubbleOutline(
      rect,
      outgoing: outgoing,
      joinedAbove: joinAbove,
      joinedBelow: joinBelow,
      cornerRadius: cornerRadius + 1.0,
    );
    if (colors.gradient case final stops? when stops.length >= 2) {
      paint.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: stops,
      ).createShader(rect);
      canvas.drawPath(path, paint);
    } else {
      canvas.drawPath(path, paint..color = colors.fill);
    }
    if (recalled) {
      canvas.drawPath(
        path,
        Paint()
          ..isAntiAlias = true
          ..color = recalledBorder.withValues(alpha: dark ? 0.16 : 0.09),
      );
      canvas.drawPath(
        path,
        Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.35
          ..color = recalledBorder.withValues(alpha: 0.72),
      );
    }
  }

  @override
  bool shouldRepaint(covariant InlineBubbleBackgroundPainter oldDelegate) =>
      desktop != oldDelegate.desktop ||
      outgoing != oldDelegate.outgoing ||
      right != oldDelegate.right ||
      joinAbove != oldDelegate.joinAbove ||
      joinBelow != oldDelegate.joinBelow ||
      cornerRadius != oldDelegate.cornerRadius ||
      colors != oldDelegate.colors ||
      dark != oldDelegate.dark ||
      recalled != oldDelegate.recalled ||
      recalledBorder != oldDelegate.recalledBorder ||
      desktopShadow != oldDelegate.desktopShadow ||
      tail != oldDelegate.tail;
}

/// 群聊发送者名称与头衔徽章，对齐 Telegram 普通气泡的字号与胶囊样式。
class InlineBubbleHeader extends StatelessWidget {
  const InlineBubbleHeader({
    required this.sender,
    required this.senderColor,
    required this.desktop,
    required this.role,
    required this.roleKind,
    required this.dimmedColor,
    this.roleColor,
    this.onRole,
    super.key,
  });

  final String sender;
  final Color senderColor;
  final bool desktop;
  final String role;
  final GroupRoleKind roleKind;
  final Color dimmedColor;
  final Color? roleColor;
  final VoidCallback? onRole;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final dark = palette.brightness == Brightness.dark;
    final nameStyle = desktop
        ? tgDesktopText(13, senderColor, semibold: true)
        : Tg.text(14, color: senderColor, weight: FontWeight.w500);
    final isPill =
        roleKind == GroupRoleKind.owner || roleKind == GroupRoleKind.admin;
    final roleFontSize = desktop ? 11.0 : 12.0;

    Widget? roleWidget;
    if (role.isNotEmpty) {
      if (isPill) {
        final tint = roleKind == GroupRoleKind.owner
            ? (dark ? const Color(0xffb88dff) : const Color(0xff8e44ad))
            : palette.accentText;
        roleWidget = DecoratedBox(
          decoration: BoxDecoration(
            color: tint.withValues(alpha: dark ? 0.20 : 0.14),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
            child: Text(
              role,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Tg.text(
                roleFontSize,
                color: tint,
                weight: FontWeight.w600,
              ),
            ),
          ),
        );
      } else {
        roleWidget = Text(
          role,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Tg.text(
            roleFontSize,
            color: roleColor ?? dimmedColor,
            weight: FontWeight.w500,
          ),
        );
      }
      if (onRole != null) {
        roleWidget = GestureDetector(onTap: onRole, child: roleWidget);
      }
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Flexible(
            child: Text(
              sender,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: nameStyle,
            ),
          ),
          if (roleWidget != null) ...[
            const SizedBox(width: 8),
            roleWidget,
          ],
        ],
      ),
    );
  }
}

/// 气泡内引用条，样式与普通气泡的左侧竖条淡底引用块保持一致。
class InlineBubbleQuote extends StatelessWidget {
  const InlineBubbleQuote({
    required this.quoteText,
    required this.outgoing,
    required this.accentColor,
    required this.textColor,
    this.onTap,
    super.key,
  });

  final String quoteText;
  final bool outgoing;
  final Color accentColor;
  final Color textColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final dark = TgTheme.of(context).brightness == Brightness.dark;
    final accent = outgoing
        ? (dark ? const Color(0xffffffff) : const Color(0xff5ea356))
        : accentColor;
    final bg = accent.withValues(alpha: outgoing && dark ? 0.16 : 0.12);

    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: GestureDetector(
        onTap: onTap,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(5),
          ),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 3,
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(1.5),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(7, 4, 8, 4),
                    child: Text(
                      quoteText.trim(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Tg.text(
                        13,
                        color: textColor.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// 多选模式下的圆形勾选标记，与普通消息气泡绘制效果保持一致。
class InlineBubbleSelectionCheck extends StatelessWidget {
  const InlineBubbleSelectionCheck({
    required this.selected,
    required this.accentColor,
    required this.dimmedColor,
    super.key,
  });

  final bool selected;
  final Color accentColor;
  final Color dimmedColor;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 21,
    height: 21,
    child: CustomPaint(
      painter: _SelectionCheckPainter(
        selected: selected,
        accentColor: accentColor,
        dimmedColor: dimmedColor,
      ),
    ),
  );
}

class _SelectionCheckPainter extends CustomPainter {
  const _SelectionCheckPainter({
    required this.selected,
    required this.accentColor,
    required this.dimmedColor,
  });

  final bool selected;
  final Color accentColor;
  final Color dimmedColor;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const radius = 10.5;
    if (selected) {
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..isAntiAlias = true
          ..color = accentColor,
      );
      final tick = Paint()
        ..isAntiAlias = true
        ..color = const Color(0xffffffff)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round;
      final path = Path()
        ..moveTo(center.dx - 4.2, center.dy + 0.2)
        ..lineTo(center.dx - 1.2, center.dy + 3.2)
        ..lineTo(center.dx + 4.8, center.dy - 3.2);
      canvas.drawPath(path, tick);
    } else {
      canvas.drawCircle(
        center,
        radius - 1,
        Paint()
          ..isAntiAlias = true
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..color = dimmedColor.withValues(alpha: 0.7),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SelectionCheckPainter oldDelegate) =>
      selected != oldDelegate.selected ||
      accentColor != oldDelegate.accentColor ||
      dimmedColor != oldDelegate.dimmedColor;
}
