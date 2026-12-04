import 'package:flutter/widgets.dart';

import 'glass_surface.dart';
import '../controls/row_interaction.dart';
import '../theme/theme.dart';

/// 玻璃圆面内自绘返回箭头，触摸范围覆盖顶栏的完整高度。
class TgGlassBackButton extends StatefulWidget {
  const TgGlassBackButton({
    required this.label,
    required this.onTap,
    required this.colors,
    super.key,
  });

  static const diameter = 46.0;
  final String label;
  final VoidCallback onTap;
  final TgGlassColors colors;

  @override
  State<TgGlassBackButton> createState() => _TgGlassBackButtonState();
}

class _TgGlassBackButtonState extends State<TgGlassBackButton> {
  final _highlight = ValueNotifier(false);

  @override
  void dispose() {
    _highlight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bar = TgTheme.of(context).bar;
    return TgRowInteraction(
      label: widget.label,
      onTap: widget.onTap,
      highlight: _highlight,
      child: Align(
        alignment: const Alignment(.5, 0),
        child: SizedBox.square(
          dimension: TgGlassBackButton.diameter,
          child: TgGlassSurface(
            radius: TgGlassBackButton.diameter / 2,
            rimWidth: .55,
            colors: widget.colors,
            solid: TgGlassSurface.prefersSolidOf(context),
            child: CustomPaint(
              painter: _BackArrow(
                bar.icon,
                bar.selector,
                MediaQuery.devicePixelRatioOf(context),
                _highlight,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BackArrow extends CustomPainter {
  _BackArrow(this.ink, this.selector, this.density, this.highlight)
    : super(repaint: highlight);

  final Color ink, selector;
  final double density;
  final ValueNotifier<bool> highlight;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    if (highlight.value) {
      canvas.drawCircle(center, 20, _paint..color = selector);
    }
    // 按 BackDrawable 的静止几何绘制，并保留原版物理像素取整。
    double dp(double n) => (n * density).ceil() / density;
    final origin = center.translate(dp(1) - dp(.66), 0);
    final stroke = dp(2);
    final tipX = dp(-7.25), tipY = dp(-.25), endY = dp(7) - stroke / 4;
    _paint
      ..color = ink
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(
      origin.translate(dp(-6.75), 0),
      origin.translate(dp(8) - stroke / 2, 0),
      _paint,
    );
    canvas.drawLine(
      origin.translate(tipX, -tipY),
      origin.translate(0, -endY),
      _paint,
    );
    canvas.drawLine(
      origin.translate(tipX, tipY),
      origin.translate(0, endY),
      _paint,
    );
  }

  @override
  bool shouldRepaint(covariant _BackArrow oldDelegate) =>
      ink != oldDelegate.ink ||
      selector != oldDelegate.selector ||
      density != oldDelegate.density ||
      highlight != oldDelegate.highlight;
}
