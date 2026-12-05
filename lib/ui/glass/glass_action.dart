import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'glass_surface.dart';
import '../controls/row_interaction.dart';
import '../theme/theme.dart';

/// 供独立场景使用的 Telegram 玻璃圆钮或带标题的胶囊。
class TgGlassAction extends StatefulWidget {
  const TgGlassAction({
    required this.label,
    required this.colors,
    required this.onTap,
    this.icon,
    this.iconSize = 22,
    this.iconColor,
    this.showLabel = false,
    super.key,
  });

  static const diameter = 40.0;
  final String label;
  final String? icon;
  final double iconSize;
  final Color? iconColor;
  final bool showLabel;
  final TgGlassColors colors;
  final VoidCallback? onTap;

  @override
  State<TgGlassAction> createState() => _TgGlassActionState();
}

class _TgGlassActionState extends State<TgGlassAction> {
  final _highlight = ValueNotifier(false);

  @override
  void dispose() {
    _highlight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TgRowInteraction(
    label: widget.label,
    highlight: _highlight,
    onTap: widget.onTap,
    child: TgGlassSurface(
      radius: TgGlassAction.diameter / 2,
      colors: widget.colors,
      child: CustomPaint(
        painter: _ActionInk(_highlight, close: widget.icon == null),
        child: SizedBox(
          height: TgGlassAction.diameter,
          width: widget.showLabel ? null : TgGlassAction.diameter,
          child: widget.icon == null
              ? null
              : ExcludeSemantics(
                  child: widget.showLabel
                      ? Padding(
                          padding: const EdgeInsets.only(left: 12, right: 14),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _icon(),
                              const SizedBox(width: 6),
                              Text(
                                widget.label,
                                style: Tg.text(
                                  14,
                                  color: const Color(0xffffffff),
                                  weight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        )
                      : Center(child: _icon()),
                ),
        ),
      ),
    ),
  );

  Widget _icon() => TgIcon(
    widget.icon!,
    size: widget.iconSize,
    color: widget.iconColor ?? const Color(0xffffffff),
  );
}

class _ActionInk extends CustomPainter {
  _ActionInk(this.highlight, {required this.close}) : super(repaint: highlight);
  final ValueNotifier<bool> highlight;
  final bool close;

  static const _sheen = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [Color(0x24ffffff), Color(0x00ffffff)],
    stops: [0, .58],
  );

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    canvas.drawRect(rect, Paint()..shader = _sheen.createShader(rect));
    if (highlight.value) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = const Color(0x22ffffff),
      );
    }
    if (!close) return;
    final center = size.center(Offset.zero);
    final arm = 8 / math.sqrt2;
    final paint = Paint()
      ..color = const Color(0xffffffff)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2;
    canvas.drawLine(
      center.translate(-arm, -arm),
      center.translate(arm, arm),
      paint,
    );
    canvas.drawLine(
      center.translate(-arm, arm),
      center.translate(arm, -arm),
      paint,
    );
  }

  @override
  bool shouldRepaint(_ActionInk oldDelegate) =>
      close != oldDelegate.close || highlight != oldDelegate.highlight;
}
