import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/platform.dart';
import '../../ui/theme/theme.dart';
import 'card.dart';

/// 横向主题色选择器：
/// - 桌面端对照 Telegram Desktop `ColorsPalette`（24px 圆点、选中时 3px 镂空环与 4px 内缩）；
/// - 移动端对照 Telegram Android `ThemeActivity.InnerAccentView`（62dp 单元、40dp 圆点与三点标识）。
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
    final desktop = tgIsDesktopLayout(context);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200);
    if (desktop) {
      return SettingsSectionCard(
        header: strings('accentColor'),
        dividerIndent: 0,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final accent in TgAccent.values)
                  Semantics(
                    selected: accent == selected,
                    child: SizedBox.square(
                      dimension: 28,
                      child: TgButton(
                        label: strings('accent_${accent.name}'),
                        padding: EdgeInsets.zero,
                        radius: 14,
                        onPressed: onChanged == null
                            ? null
                            : () => onChanged!(accent),
                        child: TweenAnimationBuilder<double>(
                          tween: Tween(end: accent == selected ? 1 : 0),
                          duration: duration,
                          curve: Curves.easeOutCubic,
                          builder: (context, progress, _) => CustomPaint(
                            painter: _DesktopSwatch(
                              color: accent.color(palette.brightness),
                              surface: palette.surface,
                              progress: progress,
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
                    width: 62,
                    height: 62,
                    child: TgButton(
                      label: strings('accent_${accent.name}'),
                      padding: EdgeInsets.zero,
                      radius: 31,
                      onPressed: onChanged == null
                          ? null
                          : () => onChanged!(accent),
                      child: TweenAnimationBuilder<double>(
                        tween: Tween(end: accent == selected ? 1 : 0),
                        duration: duration,
                        curve: Curves.easeOutCubic,
                        builder: (context, progress, _) => CustomPaint(
                          painter: _AndroidSwatch(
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

/// 对应 Telegram Desktop `ColorsPalette`：24px 圆点，选中时以底色绘出 3px 内嵌环。
class _DesktopSwatch extends CustomPainter {
  const _DesktopSwatch({
    required this.color,
    required this.surface,
    required this.progress,
  });

  final Color color;
  final Color surface;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    const radius = 12.0; // settingsAccentColorSize = 24px
    final paint = Paint()
      ..isAntiAlias = true
      ..color = color;
    canvas.drawCircle(center, radius, paint);
    if (progress <= 0.001) return;
    // tdesktop: inset interpolates from -1.5px to 4px, strokeWidth = 3px
    final inset = -1.5 + 5.5 * progress;
    final ringRadius = radius - inset;
    if (ringRadius > 0.5) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.0
        ..color = surface.withValues(alpha: progress.clamp(0.0, 1.0));
      canvas.drawCircle(center, ringRadius, paint);
    }
  }

  @override
  bool shouldRepaint(_DesktopSwatch old) =>
      old.color != color || old.surface != surface || old.progress != progress;
}

/// 对应 Telegram Android `ThemeActivity.InnerAccentView`：40dp 圆点与选中外环三点。
class _AndroidSwatch extends CustomPainter {
  const _AndroidSwatch(this.color, this.progress);
  final Color color;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final paint = Paint()
      ..isAntiAlias = true
      ..color = color;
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
  bool shouldRepaint(_AndroidSwatch oldDelegate) =>
      oldDelegate.color != color || oldDelegate.progress != progress;
}
