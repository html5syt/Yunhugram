import 'package:flutter/widgets.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/theme.dart';

/// 横向配色选择器，按照原版绘制色块与 200 毫秒选中动画。
class AccentPicker extends StatelessWidget {
  const AccentPicker({
    required this.selected,
    required this.strings,
    this.onChanged,
    super.key,
  });
  final TgAccent selected;
  final Strings strings;
  final ValueChanged<TgAccent>? onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    return ColoredBox(
      color: palette.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(18, 13, 18, 0),
            child: Text(
              strings('accentColor'),
              style: Tg.text(
                14,
                color: palette.accentText,
                weight: FontWeight.w500,
              ),
            ),
          ),
          SizedBox(
            height: 62,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 5),
              itemExtent: 62,
              itemCount: TgAccent.values.length,
              itemBuilder: (context, index) {
                final accent = TgAccent.values[index];
                final active = accent == selected;
                final color = accent.color(palette.brightness);
                return Semantics(
                  selected: active,
                  child: TgButton(
                    padding: EdgeInsets.zero,
                    label: strings('accent_${accent.name}'),
                    onPressed: onChanged == null
                        ? null
                        : () => onChanged!(accent),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: active ? 1 : 0),
                      duration: duration,
                      curve: Curves.easeInOutSine,
                      builder: (_, progress, _) => CustomPaint(
                        size: const Size.square(62),
                        painter: _Swatch(color, progress),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Swatch extends CustomPainter {
  const _Swatch(this.color, this.progress);
  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final paint = Paint()..color = color;
    canvas.drawCircle(center, 20 - 5 * progress, paint);
    if (progress == 0) return;
    paint
      ..color = color.withValues(alpha: progress)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    canvas.drawCircle(center, 18.5, paint);
    paint
      ..style = PaintingStyle.fill
      ..color = const Color(0xffffffff).withValues(alpha: progress);
    canvas.drawCircle(center, 2, paint);
    canvas.drawCircle(center.translate(-7 * progress, 0), 2, paint);
    canvas.drawCircle(center.translate(7 * progress, 0), 2, paint);
  }

  @override
  bool shouldRepaint(_Swatch oldDelegate) =>
      oldDelegate.color != color || oldDelegate.progress != progress;
}
