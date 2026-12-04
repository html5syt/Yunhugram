import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/theme/theme.dart';
import 'card.dart';

/// 横向主题色选择器，按 Telegram `ThemeActivity` 绘制 62 dp 高度色块与 200 毫秒选中动效。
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
    return SettingsSectionCard(
      header: strings('accentColor'),
      dividerIndent: 0,
      children: [
        SizedBox(
          height: 62,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 11),
            children: [
              for (final accent in TgAccent.values)
                Semantics(
                  selected: accent == selected,
                  child: SizedBox(
                    width: 48,
                    height: 62,
                    child: TgButton(
                      label: strings('accent_${accent.name}'),
                      padding: EdgeInsets.zero,
                      radius: 24,
                      onPressed: onChanged == null
                          ? null
                          : () => onChanged!(accent),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: accent == selected ? 1 : 0),
                        duration: duration,
                        curve: Curves.easeOutCubic,
                        builder: (context, progress, _) => CustomPaint(
                          painter: _Swatch(
                            accent.color(palette.brightness),
                            progress,
                          ),
                          child: const SizedBox.expand(),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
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
