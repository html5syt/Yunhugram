import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/glass_surface.dart';
import '../../ui/theme.dart';
import 'tab_icon.dart';
import 'tab_item.dart';

const homeTabs = ['chats', 'contacts', 'community', 'discover', 'profile'];

/// 按 `MainTabsLayout` 的尺寸绘制主页底栏。
class HomeNavigation extends StatefulWidget {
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
  State<HomeNavigation> createState() => _HomeNavigationState();
}

typedef _TabConstraints = (double, TextScaler, TextDirection, Locale);

class _HomeNavigationState extends State<HomeNavigation> {
  _TabConstraints? _previous;
  late (double, List<double>) _layout;
  late List<String> _labels;

  @override
  Widget build(BuildContext context) {
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    final palette = TgTheme.of(context);
    final scale = MediaQuery.textScalerOf(context);
    final direction = Directionality.of(context);
    final locale = widget.strings.locale;
    return LayoutBuilder(
      builder: (context, constraints) {
        const inset = HomeNavigation._inset;
        final width = math.min(
          HomeNavigation._maxWidth,
          constraints.maxWidth - 2 * HomeNavigation.margin,
        );
        final available = width - 2 * inset;
        if (available <= 0) return const SizedBox.shrink();
        final current = (available, scale, direction, locale);
        if (current != _previous) {
          _labels = homeTabs.map(widget.strings.call).toList(growable: false);
          _layout = _measureTabs(_labels, current);
          _previous = current;
        }
        final (fontSize, widths) = _layout;
        return Center(
          heightFactor: 1,
          child: SizedBox(
            width: width,
            height: HomeNavigation.height,
            child: TgGlassSurface(
              radius: HomeNavigation.height / 2,
              solid: reduced,
              colors: palette.mainGlass,
              child: Padding(
                padding: const EdgeInsets.all(inset),
                child: Row(
                  children: [
                    for (var i = 0; i < _labels.length; i++)
                      SizedBox(
                        width: widths[i],
                        height: HomeNavigation.height - 2 * inset,
                        child: HomeTabItem(
                          id: homeTabs[i],
                          label: _labels[i],
                          fontSize: fontSize,
                          selected: widget.index == i,
                          animate: !reduced,
                          onPressed: () => widget.onChanged(i),
                          avatar: i == 4,
                          icon: i == 4
                              ? widget.profile
                              : HomeTabIcon(
                                  index: i,
                                  selected: widget.index == i,
                                  animate: !reduced,
                                ),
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

/// 空间不足时先缩小文字两侧间距，再缩小字号。切页时复用测量结果。
(double, List<double>) _measureTabs(
  List<String> labels,
  _TabConstraints input,
) {
  final (available, scale, direction, locale) = input;
  final painter = TextPainter(
    textScaler: scale,
    textDirection: direction,
    locale: locale,
  );
  List<double> measure(double size) => [
    for (final label in labels)
      (() {
        painter.text = TextSpan(text: label, style: homeTabLabel(size));
        painter.layout();
        return painter.width;
      })(),
  ];
  var fontSize = 12.0;
  var measured = measure(fontSize);
  var total = measured.fold(0.0, (a, b) => a + b);
  var padding = 16.0;
  if (total + 2 * padding * labels.length > available) padding = 8;
  if (total + 2 * padding * labels.length > available) {
    fontSize = 10;
    padding = 4;
    measured = measure(fontSize);
    total = measured.fold(0.0, (a, b) => a + b);
  }
  painter.dispose();
  final widths = [for (final value in measured) value + 2 * padding];
  total += 2 * padding * labels.length;
  if (total > available) {
    for (var i = 0; i < widths.length; i++) {
      widths[i] *= available / total;
    }
  } else if (total < available) {
    final base = available / widths.length;
    var grow = [
      for (var i = 0; i < widths.length; i++)
        if (widths[i] <= base) i,
    ];
    if (grow.isEmpty) grow = List.generate(widths.length, (i) => i);
    for (final i in grow) {
      widths[i] += (available - total) / grow.length;
    }
  }
  return (fontSize, widths);
}
