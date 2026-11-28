import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../ui/button.dart';
import '../../ui/theme.dart';

const _selectedIcon = Color(0xff1a91e6);
const _selectedText = Color(0xff0d7fcf);

TextStyle homeTabLabel(
  double size, {
  bool selected = false,
  Color color = Tg.foreground,
}) => Tg.text(
  size,
  color: color,
  weight: FontWeight.w500,
).copyWith(
  fontFamily: selected ? 'TelegramExtraBold' : 'TelegramMedium',
  fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
);

/// 绘制单个入口的选中背景，并保留按钮的键盘和触摸操作。
class HomeTabItem extends StatefulWidget {
  const HomeTabItem({
    required this.id,
    required this.label,
    required this.fontSize,
    required this.selected,
    required this.animate,
    required this.onPressed,
    required this.avatar,
    required this.icon,
    super.key,
  });

  final String id, label;
  final double fontSize;
  final bool selected, animate, avatar;
  final VoidCallback onPressed;
  final Widget icon;

  @override
  State<HomeTabItem> createState() => _HomeTabItemState();
}

class _HomeTabItemState extends State<HomeTabItem>
    with SingleTickerProviderStateMixin {
  static const _decelerate = _TabDeceleration();
  late final _selection = AnimationController(
    vsync: this,
    value: widget.selected ? 1 : 0,
    duration: const Duration(milliseconds: 320),
  );
  late final _painter = _SelectionPainter(_selection);

  @override
  void didUpdateWidget(covariant HomeTabItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected == oldWidget.selected &&
        widget.animate == oldWidget.animate) {
      return;
    }
    final target = widget.selected ? 1.0 : 0.0;
    if (widget.animate) {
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
  Widget build(BuildContext context) => Semantics(
    selected: widget.selected,
    child: TgButton(
      key: ValueKey('nav_${widget.id}'),
      onPressed: widget.onPressed,
      label: widget.label,
      padding: EdgeInsets.zero,
      child: ExcludeSemantics(
        child: CustomPaint(
          key: const ValueKey('tab_selection'),
          painter: _painter,
          child: Stack(
            alignment: Alignment.topCenter,
            children: [
              Positioned(
                top: widget.avatar ? 5 : 4,
                child: widget.avatar
                    ? widget.icon
                    : AnimatedBuilder(
                        animation: _selection,
                        child: widget.icon,
                        builder: (_, icon) => ColorFiltered(
                          colorFilter: ColorFilter.mode(
                            Color.lerp(
                              Tg.foreground,
                              _selectedIcon,
                              _selection.value,
                            )!,
                            BlendMode.srcIn,
                          ),
                          child: icon!,
                        ),
                      ),
              ),
              Positioned(
                top: 28.33,
                left: 1,
                right: 1,
                child: AnimatedBuilder(
                  animation: _selection,
                  builder: (_, _) => Text(
                    widget.label,
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: homeTabLabel(
                      widget.fontSize,
                      selected: widget.selected,
                      color: Color.lerp(
                        Tg.foreground,
                        _selectedText,
                        _selection.value,
                      )!,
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

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }
}

/// 选中背景以入口自身为中心缩放，不经过其他入口。
class _SelectionPainter extends CustomPainter {
  _SelectionPainter(this.selection) : super(repaint: selection);

  final Animation<double> selection;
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
    _paint.color = _selectedIcon.withValues(
      alpha: .09 * _HomeTabItemState._decelerate.transform(factor),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, Radius.circular(rect.shortestSide / 2)),
      _paint,
    );
  }

  @override
  bool shouldRepaint(covariant _SelectionPainter oldDelegate) =>
      selection != oldDelegate.selection;
}

class _TabDeceleration extends Curve {
  const _TabDeceleration();

  @override
  double transformInternal(double t) => t * (2 - t);
}
