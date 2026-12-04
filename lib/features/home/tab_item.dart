import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import '../../ui/animated_tint.dart';
import '../../ui/button.dart';
import '../../ui/theme/theme.dart';
import 'mobile_tabs.dart';
import 'tab_icon.dart';

TextStyle homeTabLabel(
  double size, {
  bool selected = false,
  Color color = Tg.foreground,
}) => Tg.text(
  size,
  color: color,
  weight: selected ? FontWeight.w800 : FontWeight.w500,
  fontFamily: selected ? 'TelegramExtraBold' : null,
);

/// 绘制单个入口的选中背景，并保留按钮的键盘和触摸操作。
class HomeTabItem extends StatefulWidget {
  const HomeTabItem({
    required this.index,
    required this.id,
    required this.label,
    required this.fontSize,
    required this.selected,
    required this.animate,
    required this.onPressed,
    this.avatar,
    this.motion,
    super.key,
  });

  final int index;
  final String id, label;
  final double fontSize;
  final bool selected, animate;
  final VoidCallback onPressed;
  final Widget? avatar;
  final ValueListenable<HomeTabFrame>? motion;

  @override
  State<HomeTabItem> createState() => _HomeTabItemState();
}

class _HomeTabItemState extends State<HomeTabItem>
    with SingleTickerProviderStateMixin {
  static const _decelerate = _TabDeceleration();
  late bool _selected;
  late final _selection = AnimationController(
    vsync: this,
    value: widget.selected ? 1 : 0,
    duration: const Duration(milliseconds: 320),
  );

  @override
  void initState() {
    super.initState();
    _selected = widget.selected;
    widget.motion?.addListener(_updateDrag);
  }

  // 绘制跟随手势，仅在越过半页时更新标签和图标。
  void _updateDrag() {
    final frame = widget.motion!.value;
    if (!frame.byDrag) return;
    final position = frame.position;
    final progress = 1 - (position - widget.index).abs().clamp(0.0, 1.0);
    if (_selection.value != progress || _selection.isAnimating) {
      _selection.value = progress;
    }
    final selected = position.round() == widget.index;
    if (selected != _selected) setState(() => _selected = selected);
  }

  @override
  void didUpdateWidget(covariant HomeTabItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.motion != oldWidget.motion) {
      oldWidget.motion?.removeListener(_updateDrag);
      widget.motion?.addListener(_updateDrag);
    }
    if (widget.motion?.value.byDrag == true ||
        (widget.selected == oldWidget.selected &&
            widget.animate == oldWidget.animate)) {
      return;
    }
    _selected = widget.selected;
    final target = _selected ? 1.0 : 0.0;
    if (widget.animate && _selection.value != target) {
      _selection.animateTo(
        target,
        duration: _selection.duration,
        curve: _decelerate,
      );
    } else {
      _selection.value = target;
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = TgTheme.of(context).navigation;
    final labelColor = _selected ? colors.label : colors.idle;
    return Semantics(
      selected: _selected,
      child: TgButton(
        key: ValueKey('nav_${widget.id}'),
        onPressed: widget.onPressed,
        label: widget.label,
        padding: EdgeInsets.zero,
        child: ExcludeSemantics(
          child: CustomPaint(
            key: const ValueKey('tab_selection'),
            painter: _SelectionPainter(_selection, colors.icon),
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                Positioned(
                  top: widget.avatar == null ? 4 : 5,
                  child:
                      widget.avatar ??
                      TgAnimatedTint(
                        progress: _selection,
                        from: colors.idle,
                        to: colors.icon,
                        child: HomeTabIcon(
                          index: widget.index,
                          selected: _selected,
                          animate: widget.animate,
                        ),
                      ),
                ),
                Positioned(
                  top: 28.33,
                  left: 1,
                  right: 1,
                  child: TgAnimatedTint(
                    progress: _selection,
                    from: colors.idle,
                    to: colors.label,
                    childColor: labelColor,
                    child: Text(
                      widget.label,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: homeTabLabel(
                        widget.fontSize,
                        selected: _selected,
                        color: labelColor,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    widget.motion?.removeListener(_updateDrag);
    _selection.dispose();
    super.dispose();
  }
}

/// 选中背景以入口自身为中心缩放，不经过其他入口。
class _SelectionPainter extends CustomPainter {
  _SelectionPainter(this.selection, this.color) : super(repaint: selection);

  final Animation<double> selection;
  final Color color;
  final Paint _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final factor = selection.value;
    if (factor == 0) return;
    final scale = ui.lerpDouble(.6, 1, factor)!;
    final rect = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: size.width * scale,
      height: size.height * scale,
    );
    _paint.color = color.withValues(
      alpha: .09 * _HomeTabItemState._decelerate.transform(factor),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(rect.shortestSide / 2)),
      _paint,
    );
  }

  @override
  bool shouldRepaint(covariant _SelectionPainter oldDelegate) =>
      selection != oldDelegate.selection || color != oldDelegate.color;
}

class _TabDeceleration extends Curve {
  const _TabDeceleration();

  @override
  double transformInternal(double t) => t * (2 - t);
}
