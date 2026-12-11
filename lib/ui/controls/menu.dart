import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../button.dart';
import '../desktop/desktop_action_row.dart';
import '../painting/desktop_text.dart';
import '../platform.dart';
import '../theme/theme.dart';

part 'desktop_menu.dart';

/// 同一条操作按平台选用原版图标。
class TgMenuItem {
  const TgMenuItem(
    this.key,
    this.title,
    this.icon, {
    this.desktopIcon,
    this.leading,
    this.selected = false,
    this.groupStart = false,
    this.destructive = false,
  });
  final String key, title, icon;
  final String? desktopIcon;
  final Widget? leading;
  final bool selected, groupStart, destructive;
}

const _rim = 8.0, _rowHeight = 48.0, _minimumWidth = 196.0;

/// 在按钮同侧打开当前平台的弹出菜单。空间不足时限制菜单尺寸。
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
  if (tgIsDesktopLayout(anchorContext) && !items.any((item) => item.leading != null)) {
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
    painter.text = TextSpan(text: item.title, style: Tg.text(16));
    painter.layout();
    width = math.max(width, painter.width.ceilToDouble() + 18 * 2 + 43);
  }
  painter.dispose();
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
            final start = media.padding.left;
            final end = constraints.maxWidth - media.padding.right;
            final topEdge = media.padding.top;
            final bottomEdge =
                constraints.maxHeight -
                math.max(media.padding.bottom, media.viewInsets.bottom);
            final w = math.min(width + 2 * _rim, end - start);
            final h = math.min(
              items.length * _rowHeight + 2 * _rim,
              bottomEdge - topEdge,
            );
            // 空间放不下底图边框时，不显示菜单内容。
            if (w < 32 || h < 32) return const SizedBox.shrink();
            final left =
                (direction == TextDirection.rtl
                        ? anchor.left
                        : anchor.right - w)
                    .clamp(start, end - w)
                    .toDouble();
            final top = anchor.top.clamp(topEdge, bottomEdge - h).toDouble();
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
  static const _rowMillis = 180;
  int get _backgroundMillis => 150 + 16 * rows;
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
    final colors = widget.colors ?? TgTheme.of(context).menu;
    return AnimatedBuilder(
      animation: widget.animation,
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: widget.animation,
            child: DecoratedBox(
              decoration: BoxDecoration(
                image: DecorationImage(
                  image: const AssetImage(
                    'assets/telegram/popup_fixed_alert2.png',
                  ),
                  // 乘色只给底面上色，保留原图的阴影和透明边缘。
                  colorFilter: ColorFilter.mode(
                    colors.fill,
                    BlendMode.modulate,
                  ),
                  centerSlice: const Rect.fromLTRB(16, 14, 48, 18),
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
          Padding(
            padding: const EdgeInsets.all(_rim),
            child: ClipRect(
              child: ListView.builder(
                padding: EdgeInsets.zero,
                itemExtent: _rowHeight,
                itemCount: widget.items.length,
                itemBuilder: (context, index) {
                  final item = widget.items[index];
                  final start = widget.timing._rowStart(index);
                  return AnimatedBuilder(
                    animation: widget.animation,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: item.groupStart
                            ? Border(
                                top: BorderSide(
                                  color: TgTheme.of(context).divider,
                                  width:
                                      1 /
                                      MediaQuery.devicePixelRatioOf(context),
                                ),
                              )
                            : null,
                      ),
                      child: Semantics(
                        selected: item.selected ? true : null,
                        child: TgButton(
                          padding: EdgeInsets.symmetric(
                            horizontal: item.leading == null ? 18 : 12,
                          ),
                          onPressed: item.selected
                              ? null
                              : () => Navigator.pop(context, item.key),
                          highlightColor: colors.selector,
                          child: Row(
                            children: [
                              item.leading ??
                                  TgIcon(
                                    item.icon,
                                    color: item.destructive
                                        ? TgTheme.of(context).errorText
                                        : colors.icon,
                                  ),
                              SizedBox(width: item.leading == null ? 19 : 13),
                              Expanded(
                                child: Text(
                                  item.title,
                                  style: Tg.text(
                                    16,
                                    color: item.destructive
                                        ? TgTheme.of(context).errorText
                                        : colors.ink,
                                  ),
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
                      final factor = widget.timing.row(_elapsed, start);
                      return IgnorePointer(
                        ignoring: factor < 1,
                        child: Opacity(
                          opacity: factor,
                          child: Transform.translate(
                            offset: Offset(0, -6 * (1 - factor)),
                            child: child,
                          ),
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ],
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

class _MenuReveal extends CustomClipper<Rect> {
  const _MenuReveal(this.progress);
  final double progress;
  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width, size.height * progress);
  @override
  bool shouldReclip(_MenuReveal oldClipper) => oldClipper.progress != progress;
}
