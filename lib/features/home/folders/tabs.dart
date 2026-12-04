import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../ui/button.dart';
import '../../../ui/glass/glass_surface.dart';
import '../../../ui/theme/theme.dart';
import '../mobile_tabs.dart';
import 'store.dart';

/// 文件夹条用一张画布画文字、未读标记和跟随分页的选中底板。
class FolderTabs extends StatefulWidget {
  const FolderTabs({
    required this.names,
    required this.rows,
    required this.index,
    required this.motion,
    required this.onTap,
    super.key,
  });
  final List<String> names;
  final List<FolderRows> rows;
  final int index;
  final ValueListenable<HomeTabFrame> motion;
  final ValueChanged<int> onTap;
  static const height = 50.0;

  @override
  State<FolderTabs> createState() => _FolderTabsState();
}

class _FolderTabsState extends State<FolderTabs> {
  final _scroll = ScrollController();
  List<_Tab> _tabs = const [];
  Object? _layoutKey;
  Object? _revealKey;

  void _releaseText() {
    for (final tab in _tabs) {
      tab.title.dispose();
      tab.active.dispose();
      tab.count?.dispose();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _releaseText();
    super.dispose();
  }

  void _reveal(List<double> edges, double width) {
    final index = widget.index;
    final key = (index, width, edges[index], edges[index + 1]);
    if (key == _revealKey) return;
    _revealKey = key;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || key != _revealKey) return;
      final left = edges[index] - 4, right = edges[index + 1] + 4;
      final current = _scroll.offset;
      final target =
          (right - left >= width || left < current
                  ? left
                  : right > current + width
                  ? right - width
                  : current)
              .clamp(0.0, _scroll.position.maxScrollExtent);
      if ((current - target).abs() < .5) return;
      if (MediaQuery.disableAnimationsOf(context)) {
        _scroll.jumpTo(target);
      } else {
        _scroll.animateTo(
          target,
          duration: const Duration(milliseconds: 250),
          curve: const Cubic(.23, 1, .32, 1),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final dir = Directionality.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    TextPainter text(String value, double size, Color color) => TextPainter(
      text: TextSpan(
        text: value,
        style: Tg.text(size, color: color, weight: FontWeight.w500),
      ),
      maxLines: 1,
      textDirection: dir,
      textScaler: scaler,
    )..layout();
    final names = widget.names, rows = widget.rows;
    final motion = widget.motion, index = widget.index;
    final key = (
      dir,
      scaler,
      p,
      names.join('\n'),
      rows.map((r) => r.unread * 2 + (r.activeUnread == 0 ? 0 : 1)).join(','),
    );
    if (key != _layoutKey) {
      _layoutKey = key;
      final previous = _tabs;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        for (final tab in previous) {
          tab.title.dispose();
          tab.active.dispose();
          tab.count?.dispose();
        }
      });
      _tabs = [
        for (var i = 0; i < names.length; i++)
          (
            title: text(names[i], 14, p.secondaryText),
            active: text(names[i], 14, p.accentText),
            count: rows[i].unread == 0
                ? null
                : text('${rows[i].unread}', 11, p.surface),
            muted: rows[i].activeUnread == 0,
          ),
      ];
    }
    final tabs = _tabs;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10.666, 7, 10.666, 7),
      child: TgGlassSurface(
        radius: 18,
        colors: p.mainGlass,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: LayoutBuilder(
            builder: (context, box) {
              final widths = [
                for (final tab in tabs)
                  tab.title.width +
                      24 +
                      (tab.count == null
                          ? 0
                          : 6 + math.max(17.333, tab.count!.width + 10)),
              ];
              final sum = widths.fold<double>(0, (a, b) => a + b);
              final extra = math.max(
                0.0,
                (box.maxWidth - sum - 8) / tabs.length,
              );
              final edges = <double>[4];
              for (final width in widths) {
                edges.add(edges.last + width + extra);
              }
              _reveal(edges, box.maxWidth);
              return SingleChildScrollView(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                child: CustomPaint(
                  painter: _FolderTabsPainter(tabs, edges, p, dir, motion),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      children: [
                        for (var i = 0; i < names.length; i++)
                          SizedBox(
                            width: edges[i + 1] - edges[i],
                            height: 36,
                            child: Semantics(
                              selected: i == index,
                              child: TgButton(
                                key: ValueKey(i),
                                label: names[i],
                                padding: EdgeInsets.zero,
                                radius: 16,
                                onPressed: () => widget.onTap(i),
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

typedef _Tab = ({
  TextPainter title,
  TextPainter active,
  TextPainter? count,
  bool muted,
});

class _FolderTabsPainter extends CustomPainter {
  _FolderTabsPainter(this.tabs, this.edges, this.p, this.direction, this.motion)
    : super(repaint: motion);
  final List<_Tab> tabs;
  final List<double> edges;
  final TgPalette p;
  final TextDirection direction;
  final ValueListenable<HomeTabFrame> motion;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final frame = motion.value;
    final rtl = direction == TextDirection.rtl;
    double x(double start, double end) => rtl ? size.width - end : start;
    final start =
        lerpDouble(edges[frame.from], edges[frame.to], frame.factor)! + 2;
    final end =
        lerpDouble(edges[frame.from + 1], edges[frame.to + 1], frame.factor)! -
        2;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(x(start, end), 4, end - start, 28),
        const Radius.circular(14),
      ),
      _paint..color = p.accentText.withValues(alpha: .12),
    );
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs[i];
      final active = i == frame.to
          ? (frame.to == frame.from ? 1.0 : frame.factor)
          : i == frame.from
          ? 1 - frame.factor
          : 0.0;
      final count = tab.count;
      final badge = count == null ? 0.0 : math.max(17.333, count.width + 10);
      final center = x(edges[i], edges[i + 1]) + (edges[i + 1] - edges[i]) / 2;
      final span = tab.title.width + (badge == 0 ? 0 : badge + 6);
      final titleX = center - span / 2 + (rtl && badge != 0 ? badge + 6 : 0);
      final titleAt = Offset(titleX, (size.height - tab.title.height) / 2);
      if (active < 1) tab.title.paint(canvas, titleAt);
      if (active > 0) {
        if (active < 1) {
          canvas.saveLayer(
            titleAt & tab.active.size,
            _paint..color = const Color(0xffffffff).withValues(alpha: active),
          );
        }
        tab.active.paint(canvas, titleAt);
        if (active < 1) canvas.restore();
      }
      if (count == null) continue;
      final badgeX = rtl ? center - span / 2 : titleX + tab.title.width + 6;
      const h = 17.333;
      final y = (size.height - h) / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(badgeX, y, badge, h),
          const Radius.circular(h / 2),
        ),
        _paint..color = tab.muted ? p.secondaryText : p.accentText,
      );
      count.paint(
        canvas,
        Offset(
          badgeX + (badge - count.width) / 2,
          (size.height - count.height) / 2,
        ),
      );
    }
  }

  @override
  bool shouldRepaint(_FolderTabsPainter old) =>
      tabs != old.tabs ||
      p != old.p ||
      direction != old.direction ||
      motion != old.motion ||
      !listEquals(edges, old.edges);
}
