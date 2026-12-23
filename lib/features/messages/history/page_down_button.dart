import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../ui/button.dart';
import '../../../ui/motion.dart';
import '../../../ui/painting/desktop_text.dart';
import '../../../ui/theme/theme.dart';

/// 复刻 Telegram `ChatActivity.pagedownButton`：向上浏览历史时在右下角显示回到底部圆钮与动态滚动未读角标。
class ChatPageDownButton extends StatelessWidget {
  const ChatPageDownButton({
    required this.visible,
    required this.label,
    required this.desktop,
    required this.onPressed,
    this.unreadCount = 0,
    super.key,
  });

  final bool visible;
  final String label;
  final bool desktop;
  final int unreadCount;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : TgMotion.control;
    final dark = palette.brightness == Brightness.dark;
    final fill = desktop
        ? (dark ? const Color(0xff1d2b3a) : const Color(0xffffffff))
        : palette.chat.composer.glass.solid.withValues(alpha: 0.92);
    final iconColor = desktop
        ? (dark ? const Color(0xffadb4ba) : const Color(0xff808384))
        : palette.chat.composer.hint;
    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1 : 0,
        duration: duration,
        curve: TgMotion.easeOutQuint,
        child: AnimatedScale(
          scale: visible ? 1 : 0.72,
          duration: duration,
          curve: TgMotion.easeOutQuint,
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: fill,
                  shape: BoxShape.circle,
                  border: Border.all(color: palette.divider, width: 0.5),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x24000000),
                      blurRadius: 6,
                      offset: Offset(0, 2),
                    ),
                  ],
                ),
                child: SizedBox.square(
                  dimension: 42,
                  child: TgButton(
                    label: label,
                    radius: 21,
                    padding: EdgeInsets.zero,
                    onPressed: onPressed,
                    child: Center(
                      child: CustomPaint(
                        size: const Size.square(18),
                        painter: _DownChevronPainter(iconColor),
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                top: -12,
                child: IgnorePointer(
                  child: _AnimatedUnreadBadge(
                    count: unreadCount,
                    desktop: desktop,
                    backgroundColor: palette.accentText,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 参照 Telegram `CounterDrawable`（`reverseCounter` 模式）自绘未读角标：
/// - 0 -> N：220ms 回弹缩放淡入；
/// - N -> 0：150ms 缩放淡出；
/// - A -> B：430ms 逐位数字上下滚动过渡（向下滚动未读减少时旧数字向下滚出、新数字从上方滚入，相同前缀数字保持不动，胶囊宽度平滑插值）。
class _AnimatedUnreadBadge extends StatefulWidget {
  const _AnimatedUnreadBadge({
    required this.count,
    required this.desktop,
    required this.backgroundColor,
  });

  final int count;
  final bool desktop;
  final Color backgroundColor;

  @override
  State<_AnimatedUnreadBadge> createState() => _AnimatedUnreadBadgeState();
}

enum _BadgeTransitionKind { none, appear, disappear, rollDown, rollUp }

class _AnimatedUnreadBadgeState extends State<_AnimatedUnreadBadge>
    with SingleTickerProviderStateMixin {
  static const _defaultCurve = Cubic(0.25, 0.1, 0.25, 1.0);

  late final AnimationController _controller = AnimationController(vsync: this);
  int _fromCount = 0;
  int _toCount = 0;
  _BadgeTransitionKind _kind = _BadgeTransitionKind.none;

  @override
  void initState() {
    super.initState();
    _fromCount = widget.count;
    _toCount = widget.count;
    _controller.value = 1.0;
  }

  @override
  void didUpdateWidget(covariant _AnimatedUnreadBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.count == widget.count) return;
    final prev = _toCount;
    final next = widget.count;
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced || (prev > 0 && next > 0 && (next - prev).abs() > 99)) {
      _fromCount = next;
      _toCount = next;
      _kind = _BadgeTransitionKind.none;
      _controller.value = 1.0;
      return;
    }

    _fromCount = prev;
    _toCount = next;
    if (prev <= 0 && next > 0) {
      _kind = _BadgeTransitionKind.appear;
      _controller.duration = const Duration(milliseconds: 220);
    } else if (prev > 0 && next <= 0) {
      _kind = _BadgeTransitionKind.disappear;
      _controller.duration = const Duration(milliseconds: 150);
    } else if (next < prev) {
      _kind = _BadgeTransitionKind.rollDown;
      _controller.duration = const Duration(milliseconds: 430);
    } else {
      _kind = _BadgeTransitionKind.rollUp;
      _controller.duration = const Duration(milliseconds: 430);
    }
    _controller.forward(from: 0.0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  TextStyle _textStyle() => widget.desktop
      ? tgDesktopText(11, const Color(0xffffffff), semibold: true)
      : Tg.text(11, color: const Color(0xffffffff), weight: FontWeight.w600);

  double _measurePillWidth(int count, TextStyle style) {
    if (count <= 0) return 0;
    final tp = TextPainter(
      text: TextSpan(text: '$count', style: style),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    return math.max(22.0, tp.width + 12.0);
  }

  @override
  Widget build(BuildContext context) {
    final style = _textStyle();
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final rawT = _controller.value.clamp(0.0, 1.0);
        if (_toCount <= 0 && (rawT >= 1.0 || _fromCount <= 0)) {
          return const SizedBox.shrink();
        }
        final fromW = _measurePillWidth(_fromCount, style);
        final toW = _measurePillWidth(_toCount, style);
        final width = switch (_kind) {
          _BadgeTransitionKind.appear => toW,
          _BadgeTransitionKind.disappear => fromW,
          _ => ui.lerpDouble(
              fromW > 0 ? fromW : toW,
              toW > 0 ? toW : fromW,
              _defaultCurve.transform(rawT),
            )!,
        };
        if (width <= 0) return const SizedBox.shrink();
        return Semantics(
          key: const ValueKey('page_down_unread_badge'),
          label: '${_toCount > 0 ? _toCount : _fromCount}',
          child: CustomPaint(
            size: Size(width, 20),
            painter: _UnreadCounterPainter(
              fromCount: _fromCount,
              toCount: _toCount,
              progress: rawT,
              kind: _kind,
              style: style,
              backgroundColor: widget.backgroundColor,
              curve: _defaultCurve,
            ),
          ),
        );
      },
    );
  }
}

class _UnreadCounterPainter extends CustomPainter {
  const _UnreadCounterPainter({
    required this.fromCount,
    required this.toCount,
    required this.progress,
    required this.kind,
    required this.style,
    required this.backgroundColor,
    required this.curve,
  });

  final int fromCount;
  final int toCount;
  final double progress;
  final _BadgeTransitionKind kind;
  final TextStyle style;
  final Color backgroundColor;
  final Curve curve;

  TextPainter _layout(String text, {double opacity = 1.0}) {
    final baseColor = style.color ?? const Color(0xffffffff);
    return TextPainter(
      text: TextSpan(
        text: text,
        style: style.copyWith(
          color: baseColor.withValues(alpha: opacity.clamp(0.0, 1.0)),
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
  }

  @override
  void paint(Canvas canvas, Size size) {
    var scale = 1.0;
    var badgeAlpha = 1.0;
    if (kind == _BadgeTransitionKind.appear) {
      scale = Curves.easeOutBack.transform(progress).clamp(0.0, 1.25);
      badgeAlpha = (progress * 1.4).clamp(0.0, 1.0);
    } else if (kind == _BadgeTransitionKind.disappear) {
      final eased = curve.transform(progress);
      scale = (1.0 - eased).clamp(0.0, 1.0);
      badgeAlpha = scale;
    } else if (kind == _BadgeTransitionKind.rollUp && progress < 1.0) {
      // 新消息到达递增时附带 Telegram 同款轻微弹性脉冲。
      scale = 1.0 + 0.1 * math.sin(progress * math.pi);
    }
    if (badgeAlpha <= 0.01 || scale <= 0.01) return;

    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.scale(scale, scale);
    canvas.translate(-size.width / 2, -size.height / 2);

    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      const Radius.circular(10),
    );
    canvas.drawRRect(
      rrect,
      Paint()..color = backgroundColor.withValues(alpha: badgeAlpha),
    );
    canvas.clipRRect(rrect);

    final isRolling =
        (kind == _BadgeTransitionKind.rollDown ||
            kind == _BadgeTransitionKind.rollUp) &&
        progress < 1.0 &&
        fromCount > 0 &&
        toCount > 0;

    if (!isRolling) {
      final active = toCount > 0 ? toCount : fromCount;
      final tp = _layout('$active', opacity: badgeAlpha);
      tp.paint(
        canvas,
        Offset((size.width - tp.width) / 2, (size.height - tp.height) / 2),
      );
      canvas.restore();
      return;
    }

    final fromStr = '$fromCount';
    final toStr = '$toCount';
    var commonLen = 0;
    if (fromStr.length == toStr.length) {
      while (commonLen < fromStr.length &&
          fromStr.codeUnitAt(commonLen) == toStr.codeUnitAt(commonLen)) {
        commonLen++;
      }
    }

    final prefix = fromStr.substring(0, commonLen);
    final oldSuffix = fromStr.substring(commonLen);
    final newSuffix = toStr.substring(commonLen);

    final eased = curve.transform(progress);
    final halfT = (eased * 2.0).clamp(0.0, 1.0);
    // reverseCounter：减少时旧数字向下移出、新数字从上方移入；增加时方向相反。
    final dir = kind == _BadgeTransitionKind.rollDown ? 1.0 : -1.0;
    const travel = 13.0;

    final prefixTp = prefix.isNotEmpty ? _layout(prefix) : null;
    final oldTp = _layout(oldSuffix, opacity: 1.0 - halfT);
    final newTp = _layout(newSuffix, opacity: halfT);

    final oldTotalW = (prefixTp?.width ?? 0) + oldTp.width;
    final newTotalW = (prefixTp?.width ?? 0) + newTp.width;
    final curTotalW = ui.lerpDouble(oldTotalW, newTotalW, eased)!;
    final startX = (size.width - curTotalW) / 2;

    if (prefixTp != null) {
      prefixTp.paint(
        canvas,
        Offset(startX, (size.height - prefixTp.height) / 2),
      );
    }
    final suffixX = startX + (prefixTp?.width ?? 0);
    if (1.0 - halfT > 0.01) {
      oldTp.paint(
        canvas,
        Offset(
          suffixX,
          (size.height - oldTp.height) / 2 + dir * travel * halfT,
        ),
      );
    }
    if (halfT > 0.01) {
      newTp.paint(
        canvas,
        Offset(
          suffixX,
          (size.height - newTp.height) / 2 - dir * travel * (1.0 - halfT),
        ),
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(_UnreadCounterPainter old) =>
      old.fromCount != fromCount ||
      old.toCount != toCount ||
      old.progress != progress ||
      old.kind != kind ||
      old.backgroundColor != backgroundColor ||
      old.style != style;
}

class _DownChevronPainter extends CustomPainter {
  const _DownChevronPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = Path()
      ..moveTo(size.width * 0.22, size.height * 0.36)
      ..lineTo(size.width * 0.50, size.height * 0.66)
      ..lineTo(size.width * 0.78, size.height * 0.36);
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_DownChevronPainter old) => old.color != color;
}
