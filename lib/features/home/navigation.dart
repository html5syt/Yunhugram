import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/widgets.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/theme.dart';
import 'tab_icon.dart';

const homeTabs = ['chats', 'contacts', 'community', 'discover', 'profile'];

/// 按 Android 的 `MainTabsLayout` 绘制浮动底栏和选中背景。
/// 待实现：对照原版的取样方式绘制液态折射和边缘高光。
class HomeNavigation extends StatelessWidget {
  const HomeNavigation({
    required this.index,
    required this.onChanged,
    required this.strings,
    required this.profile,
    super.key,
  });

  static const height = 56.0, margin = 8.0;
  static const clearance = height + margin * 2;
  static const _inset = 4.0, _maxWidth = 328.0;
  final int index;
  final ValueChanged<int> onChanged;
  final Strings strings;
  final Widget profile;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final compactEffects =
        media.disableAnimations || media.accessibleNavigation;
    final duration = compactEffects ? Duration.zero : Tg.duration;
    final labels = homeTabs.map(strings.call).toList(growable: false);
    final direction = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = math.min(_maxWidth, constraints.maxWidth - margin * 2);
        if (width <= _inset * 2) return const SizedBox.shrink();
        final (fontSize, widths) = _measureTabs(
          labels,
          width - _inset * 2,
          media.textScaler,
          direction,
          locale,
        );
        final rtl = direction == TextDirection.rtl;
        final start = widths.take(index).fold<double>(_inset, (a, b) => a + b);
        final left = rtl ? width - start - widths[index] : start;
        return Center(
          heightFactor: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(height / 2),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x21000000),
                  blurRadius: 8,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(height / 2),
              child: SizedBox(
                width: width,
                height: height,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: _TabBackground(solid: compactEffects),
                    ),
                    AnimatedPositioned(
                      duration: duration,
                      curve: Curves.easeOutCubic,
                      left: left,
                      top: _inset,
                      bottom: _inset,
                      width: widths[index],
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          color: Color(0x171a91e6),
                          borderRadius: BorderRadius.all(
                            Radius.circular(height / 2),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(_inset),
                      child: Row(
                        children: [
                          for (var i = 0; i < labels.length; i++)
                            SizedBox(
                              width: widths[i],
                              height: height - 2 * _inset,
                              child: Semantics(
                                selected: index == i,
                                child: TgButton(
                                  key: ValueKey('nav_${homeTabs[i]}'),
                                  onPressed: () => onChanged(i),
                                  padding: EdgeInsets.zero,
                                  child: Stack(
                                    alignment: Alignment.topCenter,
                                    children: [
                                      Positioned(
                                        top: i == 4 ? 5 : 4,
                                        child: i == 4
                                            ? profile
                                            : HomeTabIcon(
                                                index: i,
                                                selected: index == i,
                                                animate: !compactEffects,
                                              ),
                                      ),
                                      Positioned(
                                        top: 28.33,
                                        bottom: 1,
                                        left: 1,
                                        right: 1,
                                        child: Align(
                                          alignment: Alignment.topCenter,
                                          child: FittedBox(
                                            fit: BoxFit.scaleDown,
                                            child: Text(
                                              labels[i],
                                              maxLines: 1,
                                              style: _labelStyle(
                                                fontSize,
                                                index == i,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

TextStyle _labelStyle(double size, bool selected) => Tg.text(
  size,
  color: selected ? const Color(0xff0d7fcf) : Tg.foreground,
  weight: FontWeight.w500,
);

/// 先用 `MainTabsLayout` 的 12sp 字号和 16dp 边距。空间不足时先缩边距，再缩字号。
(double, List<double>) _measureTabs(
  List<String> labels,
  double available,
  TextScaler scale,
  TextDirection direction,
  Locale? locale,
) {
  final painter = TextPainter(
    textScaler: scale,
    textDirection: direction,
    locale: locale,
  );
  late List<double> widths;
  late double fontSize, total;
  for (final (size, padding) in [(12.0, 16.0), (12.0, 8.0), (10.0, 4.0)]) {
    fontSize = size;
    widths = labels
        .map((label) {
          painter.text = TextSpan(text: label, style: _labelStyle(size, false));
          painter.layout();
          return painter.width.ceilToDouble() + padding * 2;
        })
        .toList(growable: false);
    total = widths.fold(0.0, (a, b) => a + b);
    if (total <= available) break;
  }
  painter.dispose();
  if (total > available) {
    for (var i = 0; i < widths.length; i++) {
      widths[i] *= available / total;
    }
  } else {
    final base = available / widths.length;
    final small = [
      for (var i = 0; i < widths.length; i++)
        if (widths[i] <= base) i,
    ];
    final grow = (available - total) / small.length;
    for (final i in small) {
      widths[i] += grow;
    }
  }
  return (fontSize, widths);
}

/// 只模糊底栏覆盖的区域，列表行不单独应用滤镜。
class _TabBackground extends StatelessWidget {
  const _TabBackground({required this.solid});
  final bool solid;
  static final _filter = ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12);
  @override
  Widget build(BuildContext context) => solid
      ? const ColoredBox(color: Tg.background)
      : BackdropFilter(
          filter: _filter,
          child: const ColoredBox(color: Color(0xdfffffff)),
        );
}
