import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';

import 'painting/text_layout.dart';
import 'theme.dart';

const _badgeSize = 28.0;
const _glyphSize = 24.0;
const _titleStart = 65.0;
const _verticalOffset = 1.0;
const _glyphPadding = (_badgeSize - _glyphSize) / 2;
final _titleStyle = Tg.text(16);

/// 按原版 `TextCell` 绘制彩色图标操作行。文字和反馈共用画布。
class TgColorIconRow extends StatefulWidget {
  const TgColorIconRow({
    required this.title,
    required this.glyph,
    required this.badgeColors,
    required this.onTap,
    super.key,
  });

  final String title;
  final BytesLoader glyph;
  final (Color, Color) badgeColors;
  final VoidCallback onTap;

  @override
  State<TgColorIconRow> createState() => _TgColorIconRowState();
}

class _TgColorIconRowState extends State<TgColorIconRow> {
  final _titleLayout = TgTextLayout();
  final _highlight = ValueNotifier(false);
  bool _pressed = false, _focused = false;

  void _press(bool pressed) {
    _pressed = pressed;
    _highlight.value = _pressed || _focused;
  }

  void _focus(bool focused) {
    _focused = focused;
    _highlight.value = _pressed || _focused;
  }

  @override
  void dispose() {
    _highlight.dispose();
    _titleLayout.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    final scale = MediaQuery.textScalerOf(context);
    final env = (
      scale: scale,
      direction: direction,
      locale: Localizations.maybeLocaleOf(context),
    );
    final badgeStart = direction == TextDirection.ltr ? 18.0 : 21.0;
    return Semantics(
      button: true,
      label: widget.title,
      onTap: widget.onTap,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowFocusHighlight: _focus,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        child: GestureDetector(
          excludeFromSemantics: true,
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: (_) => _press(true),
          onTapUp: (_) => _press(false),
          onTapCancel: () => _press(false),
          child: SizedBox(
            height: math.max(50, scale.scale(16) + 26),
            child: CustomPaint(
              painter: _ColorIconRowPainter(
                title: widget.title,
                badgeStart: badgeStart,
                colors: widget.badgeColors,
                highlighted: _highlight,
                titleLayout: _titleLayout,
                env: env,
              ),
              child: Padding(
                padding: EdgeInsetsDirectional.only(
                  start: badgeStart + _glyphPadding,
                  top: _verticalOffset * 2,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: VectorGraphic(
                    loader: widget.glyph,
                    width: _glyphSize,
                    height: _glyphSize,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ColorIconRowPainter extends CustomPainter {
  _ColorIconRowPainter({
    required this.title,
    required this.badgeStart,
    required this.colors,
    required this.highlighted,
    required this.titleLayout,
    required this.env,
  }) : super(repaint: highlighted);

  final String title;
  final double badgeStart;
  final (Color, Color) colors;
  final ValueNotifier<bool> highlighted;
  final TgTextLayout titleLayout;
  final CellEnvironment env;
  final _badgePaint = Paint();
  Rect? _badgeBounds;

  @override
  void paint(Canvas canvas, Size size) {
    if (highlighted.value) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = const Color(0x0f000000),
      );
    }
    final isLtr = env.direction == TextDirection.ltr;
    final badge = Rect.fromLTWH(
      isLtr ? badgeStart : size.width - badgeStart - _badgeSize,
      (size.height - _badgeSize) / 2 + _verticalOffset,
      _badgeSize,
      _badgeSize,
    );
    // 按压只改变底色，图标位置不变时沿用同一渐变。
    if (_badgeBounds != badge) {
      _badgeBounds = badge;
      _badgePaint.shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [colors.$1, colors.$2],
      ).createShader(badge);
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(badge, const Radius.circular(10)),
      _badgePaint,
    );
    titleLayout.layout(title, _titleStyle, env, size.width - _titleStart - 20);
    titleLayout.paint(
      canvas,
      Offset(
        isLtr ? _titleStart : size.width - _titleStart - titleLayout.width,
        (size.height - titleLayout.height) / 2 + _verticalOffset,
      ),
    );
  }

  @override
  bool shouldRepaint(covariant _ColorIconRowPainter oldDelegate) =>
      oldDelegate.title != title ||
      oldDelegate.badgeStart != badgeStart ||
      oldDelegate.colors != colors ||
      oldDelegate.env != env;
}
