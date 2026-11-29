import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// 只记录当前页和目标页，点按跨页时不经过中间入口。
class HomeTabFrame {
  const HomeTabFrame(this.from, this.to, this.factor, this.byDrag);

  final int from, to;
  final double factor;
  final bool byDrag;

  double get position => from + (to - from) * factor;
}

/// 每帧只移动已排版的两页及更新底栏绘制。
class HomeMobileTabs extends StatefulWidget {
  const HomeMobileTabs({
    required this.index,
    required this.onChanged,
    required this.pages,
    required this.layer,
    this.layoutInactive = true,
    super.key,
  });

  final bool layoutInactive;
  final int index;
  final ValueChanged<int> onChanged;
  final List<Widget> pages;
  final Widget Function(
    Widget viewport,
    ValueListenable<HomeTabFrame> motion,
    ValueChanged<int> onTap,
  )
  layer;

  @override
  State<HomeMobileTabs> createState() => _HomeMobileTabsState();
}

class _HomeMobileTabsState extends State<HomeMobileTabs>
    with SingleTickerProviderStateMixin {
  static const _tapCurve = Cubic(.23, 1, .32, 1);
  late int _from = widget.index, _to = widget.index;
  late final ValueNotifier<HomeTabFrame> _motion;
  late final AnimationController _factor;
  late final ValueNotifier<(int, int)> _visible;
  double? _width;
  double _distance = 0;
  bool _byDrag = false;
  int? _pendingTap;

  @override
  void initState() {
    super.initState();
    _motion = ValueNotifier(HomeTabFrame(_from, _to, 0, false));
    _factor = AnimationController(vsync: this)..addListener(_publish);
    _visible = ValueNotifier((_from, _to));
  }

  bool get _reduced =>
      MediaQuery.disableAnimationsOf(context) ||
      MediaQuery.accessibleNavigationOf(context);
  double get _forward =>
      Directionality.of(context) == TextDirection.ltr ? -1 : 1;
  bool get _busy => _factor.isAnimating || _width != null;

  void _publish() {
    _visible.value = (_from, _to);
    _motion.value = HomeTabFrame(_from, _to, _factor.value, _byDrag);
  }

  @override
  void didUpdateWidget(HomeMobileTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index && _from != widget.index) {
      _width = null;
      _from = oldWidget.index;
      _to = widget.index;
      _byDrag = false;
      _factor.value = 0;
      _settle(
        commit: true,
        duration: const Duration(milliseconds: 320),
        curve: _tapCurve,
      );
    }
  }

  void _tap(int index) {
    if (_busy) {
      _pendingTap = index;
    } else if (index != widget.index) {
      widget.onChanged(index);
    }
  }

  void _start(DragStartDetails details) {
    if (_busy) return;
    _width = context.size?.width;
    _distance = 0;
    _byDrag = true;
  }

  void _drag(DragUpdateDetails details) {
    final width = _width;
    if (width == null || width == 0) return;
    _distance = (_distance + _forward * details.primaryDelta!).clamp(
      _from == 0 ? 0.0 : -width,
      _from == widget.pages.length - 1 ? 0.0 : width,
    );
    _to = _from + _distance.sign.toInt();
    _factor.value = _distance.abs() / width;
  }

  void _release(double velocity, {bool cancelled = false}) {
    final width = _width;
    if (width == null) return;
    _width = null;
    final commit =
        !cancelled &&
        _to != _from &&
        (_factor.value >= 1 / 3 || velocity * _forward * (_to - _from) >= 3500);
    final left = commit ? 1 - _factor.value : _factor.value;
    final speed = velocity.abs();
    final distance = width / 2 * (1 + math.sin((left - .5) * .47123894));
    final milliseconds =
        (speed > 0
                ? 4 * (1000 * distance / speed).round()
                : ((left + 1) * 100).round())
            .clamp(150, 600);
    _settle(
      commit: commit,
      duration: Duration(milliseconds: milliseconds),
      curve: const _SwipeSettleCurve(),
    );
  }

  Future<void> _settle({
    required bool commit,
    required Duration duration,
    required Curve curve,
  }) async {
    try {
      await _factor
          .animateTo(
            commit ? 1 : 0,
            duration: _reduced ? Duration.zero : duration,
            curve: curve,
          )
          .orCancel;
    } on TickerCanceled {
      return;
    }
    final changed = commit && _byDrag;
    if (commit) _from = _to;
    _to = _from;
    _byDrag = false;
    _factor.value = 0;
    if (changed) widget.onChanged(_from);
    final next = _pendingTap;
    _pendingTap = null;
    if (next != null && next != _from) widget.onChanged(next);
  }

  @override
  Widget build(BuildContext context) => _DragScope(
    state: this,
    child: widget.layer(
      Flow(
        delegate: _PageFlow(_motion, _forward),
        children: [
          for (var i = 0; i < widget.pages.length; i++)
            ValueListenableBuilder(
              valueListenable: _visible,
              child: widget.pages[i],
              builder: (_, pages, page) {
                final visible = i == pages.$1 || i == pages.$2;
                if (!visible && !widget.layoutInactive) {
                  return const SizedBox.shrink();
                }
                return Offstage(
                  offstage: !visible,
                  child: TickerMode(
                    enabled: visible,
                    child: IgnorePointer(
                      ignoring: i != widget.index,
                      child: ExcludeSemantics(
                        excluding: i != widget.index,
                        child: ExcludeFocus(
                          excluding: i != widget.index,
                          child: page!,
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
      _motion,
      _tap,
    ),
  );

  @override
  void dispose() {
    _factor.dispose();
    _motion.dispose();
    _visible.dispose();
    super.dispose();
  }
}

/// 原版手势收尾使用五次方减速，而不是点按切页的贝塞尔曲线。
class _SwipeSettleCurve extends Curve {
  const _SwipeSettleCurve();

  @override
  double transformInternal(double t) {
    final left = 1 - t;
    return 1 - left * left * left * left * left;
  }
}

/// 顶栏和允许横滑的页面区域共用同一次切页手势。
class HomeTabDragRegion extends StatelessWidget {
  const HomeTabDragRegion({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final drag = context
        .dependOnInheritedWidgetOfExactType<_DragScope>()!
        .state;
    return Listener(
      // 拖动已开始时，手势识别器会把指针取消报告为拖动结束。
      onPointerCancel: (_) => drag._release(0, cancelled: true),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: drag._start,
        onHorizontalDragUpdate: drag._drag,
        onHorizontalDragEnd: (d) => drag._release(d.primaryVelocity!),
        child: child,
      ),
    );
  }
}

class _DragScope extends InheritedWidget {
  const _DragScope({required this.state, required super.child});

  final _HomeMobileTabsState state;

  @override
  bool updateShouldNotify(_DragScope oldWidget) => state != oldWidget.state;
}

class _PageFlow extends FlowDelegate {
  _PageFlow(this.motion, this.forward) : super(repaint: motion);

  final ValueListenable<HomeTabFrame> motion;
  final double forward;

  @override
  void paintChildren(FlowPaintingContext context) {
    final frame = motion.value;
    final width = (frame.to - frame.from).sign * forward * context.size.width;
    if (frame.factor < 1 || frame.from == frame.to) {
      context.paintChild(
        frame.from,
        transform: Matrix4.translationValues(width * frame.factor, 0, 0),
      );
    }
    if (frame.from != frame.to && frame.factor > 0) {
      context.paintChild(
        frame.to,
        transform: Matrix4.translationValues(width * (frame.factor - 1), 0, 0),
      );
    }
  }

  @override
  bool shouldRepaint(_PageFlow oldDelegate) =>
      oldDelegate.motion != motion || oldDelegate.forward != forward;
}
