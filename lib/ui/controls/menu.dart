import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../button.dart';
import '../desktop/desktop_action_row.dart';
import '../painting/desktop_text.dart';
import '../platform.dart';
import '../theme/theme.dart';
import 'menu_glyphs.dart';

export 'menu_glyphs.dart';

part 'desktop_menu.dart';

/// 同一条操作按平台选用原版图标。
class TgMenuItem {
  const TgMenuItem(
    this.key,
    this.title,
    this.icon, {
    this.desktopIcon,
    this.glyph,
    this.leading,
    this.selected = false,
    this.groupStart = false,
    this.destructive = false,
  });
  final String key, title, icon;
  final String? desktopIcon;
  final TgMenuGlyph? glyph;
  final Widget? leading;
  final bool selected, groupStart, destructive;
}

const _rim = 6.0, _rowHeight = 44.0, _groupGap = 6.0, _minimumWidth = 196.0;

/// 在按钮同侧或指针位置打开当前平台的弹出菜单。空间不足时限制菜单尺寸。
Future<String?> showTgMenu(
  BuildContext anchorContext,
  List<TgMenuItem> items, {
  required String label,
  Color dimColor = const Color(0x00000000),
  double minimumWidth = _minimumWidth,
  TgMenuColors? colors,
  Offset? position,
}) {
  final nav = Navigator.of(anchorContext, rootNavigator: true);
  final overlay = nav.overlay!.context.findRenderObject()! as RenderBox;
  final Rect anchor;
  if (position != null) {
    final local = overlay.globalToLocal(position);
    anchor = Rect.fromLTWH(local.dx, local.dy, 1, 1);
  } else {
    final box = anchorContext.findRenderObject()! as RenderBox;
    anchor = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
  }
  final direction = Directionality.of(anchorContext);
  final textScaler = MediaQuery.textScalerOf(anchorContext);
  final reduced = MediaQuery.disableAnimationsOf(anchorContext);
  if (items.isEmpty) return Future.value();
  final theme = InheritedTheme.capture(from: anchorContext, to: nav.context);
  if (tgIsDesktopLayout(anchorContext) &&
      !items.any((item) => item.leading != null)) {
    return nav.push<String>(
      _DesktopMenuRoute(
        label,
        reduced,
        (context, animation, _) => theme.wrap(
          _DesktopMenuOverlay(
            anchor: anchor,
            items: items,
            animation: animation,
            atPointer: position != null,
          ),
        ),
      ),
    );
  }
  final painter = TextPainter(textDirection: direction, textScaler: textScaler);
  var width = minimumWidth;
  for (final item in items) {
    painter.text = TextSpan(text: item.title, style: Tg.text(15));
    painter.layout();
    width = math.max(width, painter.width.ceilToDouble() + 16 * 2 + 38);
  }
  painter.dispose();
  final groups = items.skip(1).where((item) => item.groupStart).length;
  final motion = _MenuTiming(items.length);
  return nav.push<String>(
    _MenuRoute(
      label: label,
      barrierColor: dimColor,
      reduced: reduced,
      motion: motion,
      pageBuilder: (context, animation, _) => theme.wrap(
        LayoutBuilder(
          builder: (context, constraints) {
            final media = MediaQuery.of(context);
            final start = media.padding.left + 8;
            final end = constraints.maxWidth - media.padding.right - 8;
            final topEdge = media.padding.top + 8;
            final bottomEdge =
                constraints.maxHeight -
                math.max(media.padding.bottom, media.viewInsets.bottom) -
                8;
            final w = math.min(width, end - start);
            final totalH =
                items.length * _rowHeight + groups * _groupGap + 2 * _rim;
            final h = math.min(totalH, bottomEdge - topEdge);
            if (w < 32 || h < 32) return const SizedBox.shrink();
            final rawLeft = position != null
                ? (anchor.left + w <= end ? anchor.left : anchor.left - w)
                : (direction == TextDirection.rtl
                      ? anchor.left
                      : anchor.right - w);
            final left = rawLeft.clamp(start, end - w).toDouble();
            final rawTop = position != null &&
                    anchor.top + h > bottomEdge &&
                    anchor.top - h >= topEdge
                ? anchor.top - h
                : anchor.top;
            final top = rawTop.clamp(topEdge, bottomEdge - h).toDouble();
            return Stack(
              children: [
                Positioned(
                  left: left,
                  top: top,
                  width: w,
                  height: h,
                  child: _MenuSurface(
                    animation: animation,
                    items: items,
                    timing: motion,
                    colors: colors,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _MenuRoute extends RawDialogRoute<String> {
  _MenuRoute({
    required String label,
    required bool reduced,
    required _MenuTiming motion,
    required super.pageBuilder,
    required super.barrierColor,
  }) : reverseTransitionDuration = reduced
           ? Duration.zero
           : const Duration(milliseconds: 150),
       super(
         barrierLabel: label,
         transitionDuration: reduced ? Duration.zero : motion.duration,
         transitionBuilder: (_, _, _, child) => child,
       );

  @override
  final Duration reverseTransitionDuration;
}

/// 底图展开到对应行的中线后，该行再单独淡入和下移。
class _MenuTiming {
  _MenuTiming(this.rows);
  final int rows;
  static const _rowMillis = 160;
  int get _backgroundMillis => 140 + 14 * rows;
  double _rowStart(int index) {
    final height = rows * _rowHeight + 2 * _rim;
    final threshold = ((index + .5) * _rowHeight) / height;
    return _backgroundMillis * math.acos(1 - 2 * threshold) / math.pi;
  }

  late final duration = Duration(
    milliseconds: math.max(
      _backgroundMillis,
      (_rowStart(rows - 1) + _rowMillis).ceil(),
    ),
  );

  double background(double elapsed) =>
      Curves.easeInOutSine.transform((elapsed / _backgroundMillis).clamp(0, 1));

  double row(double elapsed, double start) {
    final t = ((elapsed - start) / _rowMillis).clamp(0.0, 1.0);
    return t * (2 - t);
  }
}

class _MenuSurface extends StatefulWidget {
  const _MenuSurface({
    required this.items,
    required this.animation,
    required this.timing,
    required this.colors,
  });

  final TgMenuColors? colors;
  final List<TgMenuItem> items;
  final Animation<double> animation;
  final _MenuTiming timing;

  @override
  State<_MenuSurface> createState() => _MenuSurfaceState();
}

class _MenuSurfaceState extends State<_MenuSurface> {
  double _closeFrom = 1;

  @override
  void initState() {
    super.initState();
    widget.animation.addStatusListener(_statusChanged);
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_statusChanged);
    super.dispose();
  }

  void _statusChanged(AnimationStatus status) {
    if (status == AnimationStatus.reverse) _closeFrom = widget.animation.value;
  }

  bool get _closing => widget.animation.status == AnimationStatus.reverse;
  double get _elapsed =>
      (_closing ? _closeFrom : widget.animation.value) *
      widget.timing.duration.inMilliseconds;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final colors = widget.colors ?? palette.menu;
    final dark = palette.brightness == Brightness.dark;
    final borderColor = dark
        ? const Color(0x1fffffff)
        : const Color(0x14000000);
    final sectionColor = dark
        ? const Color(0x38000000)
        : const Color(0x0f000000);
    const radius = BorderRadius.all(Radius.circular(12));
    return AnimatedBuilder(
      animation: widget.animation,
      child: AnimatedBuilder(
        animation: widget.animation,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.fill,
            borderRadius: radius,
            border: Border.all(color: borderColor, width: 0.6),
            boxShadow: const [
              BoxShadow(
                color: Color(0x38000000),
                blurRadius: 16,
                offset: Offset(0, 4),
              ),
              BoxShadow(
                color: Color(0x18000000),
                blurRadius: 4,
                offset: Offset(0, 1),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(vertical: _rim),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, item) in widget.items.indexed) ...[
                    if (index > 0 && item.groupStart)
                      ColoredBox(
                        color: sectionColor,
                        child: const SizedBox(height: _groupGap),
                      ),
                    _MobileMenuRow(
                      item: item,
                      index: index,
                      animation: widget.animation,
                      timing: widget.timing,
                      elapsed: () => _elapsed,
                      colors: colors,
                      errorColor: palette.errorText,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        builder: (_, child) {
          final factor = widget.timing.background(_elapsed);
          return Opacity(
            opacity: factor,
            child: ClipRect(clipper: _MenuReveal(factor), child: child),
          );
        },
      ),
      builder: (_, child) {
        // 关闭时整个菜单一起向上淡出，不倒放各选项的入场动作。
        final factor = !_closing || _closeFrom == 0
            ? 1.0
            : Curves.easeInOutSine.transform(
                (widget.animation.value / _closeFrom).clamp(0.0, 1.0),
              );
        return IgnorePointer(
          ignoring: _closing,
          child: Opacity(
            opacity: factor,
            child: Transform.translate(
              offset: Offset(0, -5 * (1 - factor)),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

class _MobileMenuRow extends StatelessWidget {
  const _MobileMenuRow({
    required this.item,
    required this.index,
    required this.animation,
    required this.timing,
    required this.elapsed,
    required this.colors,
    required this.errorColor,
  });

  final TgMenuItem item;
  final int index;
  final Animation<double> animation;
  final _MenuTiming timing;
  final double Function() elapsed;
  final TgMenuColors colors;
  final Color errorColor;

  @override
  Widget build(BuildContext context) {
    final start = timing._rowStart(index);
    final iconColor = item.destructive ? errorColor : colors.icon;
    final textColor = item.destructive ? errorColor : colors.ink;
    return AnimatedBuilder(
      animation: animation,
      child: SizedBox(
        height: _rowHeight,
        child: Semantics(
          selected: item.selected ? true : null,
          child: TgButton(
            padding: EdgeInsets.symmetric(
              horizontal: item.leading == null ? 16 : 12,
            ),
            onPressed: item.selected
                ? null
                : () => Navigator.pop(context, item.key),
            highlightColor: colors.selector,
            child: Row(
              children: [
                item.leading ??
                    (() {
                      final resolved =
                          item.glyph ??
                          tgMenuGlyphForIcon(item.icon, key: item.key);
                      return resolved != null
                          ? TgMenuGlyphIcon(
                              resolved,
                              size: 22,
                              color: iconColor,
                            )
                          : TgIcon(item.icon, size: 22, color: iconColor);
                    })(),
                SizedBox(width: item.leading == null ? 14 : 12),
                Expanded(
                  child: Text(
                    item.title,
                    style: Tg.text(15, color: textColor),
                    maxLines: item.leading == null ? 1 : 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      builder: (_, child) {
        final factor = timing.row(elapsed(), start);
        return IgnorePointer(
          ignoring: factor < 1,
          child: Opacity(
            opacity: factor,
            child: Transform.translate(
              offset: Offset(0, -5 * (1 - factor)),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

class _MenuReveal extends CustomClipper<Rect> {
  const _MenuReveal(this.progress);
  final double progress;
  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width, size.height * progress);
  @override
  bool shouldReclip(_MenuReveal oldClipper) => oldClipper.progress != progress;
}
