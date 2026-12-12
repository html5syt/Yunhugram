import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/widgets.dart';

import 'motion.dart';
import 'platform.dart';
import 'theme/theme.dart';

typedef TgPageTransition = ({
  Duration enter,
  Duration exit,
  RouteTransitionsBuilder build,
});

/// 对照 Telegram `ActionBarLayout` 的标准切页时长与缓动曲线（EASE_OUT_QUINT）。
const tgPageDuration = TgMotion.mobilePageEnter;
const tgPageReverseDuration = TgMotion.mobilePageExit;
const tgPageCurve = TgMotion.easeOutQuint;

/// 打开独立页面，复刻 Telegram `ActionBarLayout` 前后页协同视差、遮罩与移动端左边缘侧滑返回。
Future<T?> pushTgPage<T>(
  BuildContext context,
  WidgetBuilder builder, {
  TgPageTransition? motion,
}) {
  final reduce = MediaQuery.disableAnimationsOf(context);
  return Navigator.of(context).push<T>(
    _TgPageRoute<T>(
      builder: builder,
      motion: motion,
      enter: reduce ? Duration.zero : (motion?.enter ?? tgPageDuration),
      exit: reduce ? Duration.zero : (motion?.exit ?? tgPageReverseDuration),
    ),
  );
}

class _TgPageRoute<T> extends PageRoute<T> {
  _TgPageRoute({
    required this.builder,
    required this.enter,
    required this.exit,
    this.motion,
  });

  final WidgetBuilder builder;
  final Duration enter, exit;
  final TgPageTransition? motion;

  @override
  final bool maintainState = true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  Duration get transitionDuration => enter;

  @override
  Duration get reverseTransitionDuration => exit;

  AnimationController? get _anim => controller;

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => builder(context);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final custom = motion?.build;
    if (custom != null) {
      return custom(context, animation, secondaryAnimation, child);
    }
    final wrapped = tgIsDesktopLayout(context)
        ? child
        : _TgEdgeSwipeBack<T>(route: this, child: child);
    return TgPageMotion(
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      interactiveListenable: navigator?.userGestureInProgressNotifier,
      child: wrapped,
    );
  }
}

/// 复刻 Telegram `ActionBarLayout`：
/// - 标准点击换页：48 dp 入场平移淡入 + 底层页面视差与柔和压暗；
/// - 交互式侧滑返回：全宽跟手位移 + 20 dp 左边缘渐变阴影 + 底层页面 25% 视差与压暗（最大 96/255）。
class TgPageMotion extends StatelessWidget {
  const TgPageMotion({
    required this.animation,
    required this.child,
    this.secondaryAnimation,
    this.interactive = false,
    this.interactiveListenable,
    super.key,
  });

  final Animation<double> animation;
  final Animation<double>? secondaryAnimation;
  final bool interactive;
  final ValueListenable<bool>? interactiveListenable;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final sign = rtl ? -1.0 : 1.0;
    final secondary = secondaryAnimation;
    final listenable = Listenable.merge([
      animation,
      ?secondary,
      ?interactiveListenable,
    ]);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        return AnimatedBuilder(
          animation: listenable,
          child: child,
          builder: (context, child) {
            final p = animation.value;
            final sec = secondary?.value ?? 0.0;

            final isInteractive =
                interactive || (interactiveListenable?.value == true);
            final double enterShift;
            final double enterOpacity;
            final double edgeShadowAlpha;
            if (isInteractive) {
              enterShift = sign * width * (1.0 - p);
              enterOpacity = 1.0;
              edgeShadowAlpha = ((width * (1.0 - p)) / 20.0).clamp(0.0, 1.0);
            } else {
              final t = animation.status == AnimationStatus.reverse
                  ? Curves.easeInCubic.transform(p)
                  : tgPageCurve.transform(p);
              enterShift = sign * 48.0 * (1.0 - t);
              enterOpacity = t.clamp(0.0, 1.0);
              edgeShadowAlpha = 0.0;
            }

            final secT = isInteractive ? sec : tgPageCurve.transform(sec);
            final outShift = secondary == null
                ? 0.0
                : -sign * (isInteractive ? width * 0.25 : 16.0) * secT;
            final scrimAlpha = secondary == null
                ? 0.0
                : isInteractive
                ? (secT.clamp(0.0, 0.8) * (120.0 / 255.0))
                : (secT * 0.12);

            return Opacity(
              opacity: enterOpacity,
              child: Transform.translate(
                offset: Offset(enterShift + outShift, 0),
                child: Stack(
                  clipBehavior: Clip.none,
                  fit: StackFit.expand,
                  children: [
                    child!,
                    IgnorePointer(
                      child: ColoredBox(
                        color: Color.fromRGBO(0, 0, 0, scrimAlpha),
                      ),
                    ),
                    PositionedDirectional(
                      start: -20,
                      top: 0,
                      bottom: 0,
                      width: 20,
                      child: IgnorePointer(
                        child: edgeShadowAlpha <= 0.005
                            ? const SizedBox.shrink()
                            : DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: rtl
                                        ? Alignment.centerLeft
                                        : Alignment.centerRight,
                                    end: rtl
                                        ? Alignment.centerRight
                                        : Alignment.centerLeft,
                                    colors: [
                                      Color.fromRGBO(
                                        0,
                                        0,
                                        0,
                                        0.20 * edgeShadowAlpha,
                                      ),
                                      const Color(0x00000000),
                                    ],
                                  ),
                                ),
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// 移动端左侧 24 dp 边缘右滑返回手势，对照 `ActionBarLayout.onTouchEvent` 的 1/3 宽度与速度阈值。
class _TgEdgeSwipeBack<T> extends StatefulWidget {
  const _TgEdgeSwipeBack({required this.route, required this.child});

  final _TgPageRoute<T> route;
  final Widget child;

  @override
  State<_TgEdgeSwipeBack<T>> createState() => _TgEdgeSwipeBackState<T>();
}

class _TgEdgeSwipeBackState<T> extends State<_TgEdgeSwipeBack<T>> {
  bool _dragging = false;
  double _lastGlobalX = 0;

  bool get _enabled {
    final route = widget.route;
    return route.isCurrent &&
        !route.isFirst &&
        route.popDisposition != RoutePopDisposition.doNotPop &&
        route._anim != null;
  }

  void _start(DragStartDetails details) {
    if (!_enabled) return;
    final nav = widget.route.navigator;
    if (nav == null) return;
    _dragging = true;
    _lastGlobalX = details.globalPosition.dx;
    nav.didStartUserGesture();
  }

  void _update(DragUpdateDetails details, double width, bool rtl) {
    if (!_dragging || width <= 0) return;
    final ctrl = widget.route._anim;
    if (ctrl == null) return;
    final x = details.globalPosition.dx;
    final delta = (x - _lastGlobalX) * (rtl ? -1.0 : 1.0);
    _lastGlobalX = x;
    ctrl.value = (ctrl.value - delta / width).clamp(0.0, 1.0);
  }

  void _end(DragEndDetails details, double width, bool rtl) {
    if (!_dragging) return;
    _dragging = false;
    final ctrl = widget.route._anim;
    final nav = widget.route.navigator;
    if (ctrl == null || nav == null) return;
    final velocity = (details.primaryVelocity ?? 0) * (rtl ? -1.0 : 1.0);
    final dragged = 1.0 - ctrl.value;
    final shouldPop = velocity >= 800.0 || (velocity >= -200.0 && dragged > 1 / 3);
    if (shouldPop) {
      final ms = math.max(140, (200 * ctrl.value).round());
      final current = ctrl.value;
      if (widget.route.isCurrent) nav.pop();
      if (current > 0) {
        ctrl
            .animateBack(
              0.0,
              duration: Duration(milliseconds: ms),
              curve: tgPageCurve,
            )
            .whenComplete(nav.didStopUserGesture);
      } else {
        nav.didStopUserGesture();
      }
    } else {
      final ms = math.max(120, (240 * (1.0 - ctrl.value)).round());
      ctrl
          .animateTo(
            1.0,
            duration: Duration(milliseconds: ms),
            curve: tgPageCurve,
          )
          .whenComplete(nav.didStopUserGesture);
    }
  }

  void _cancel() {
    if (!_dragging) return;
    _dragging = false;
    final ctrl = widget.route._anim;
    final nav = widget.route.navigator;
    if (ctrl == null || nav == null) return;
    ctrl
        .animateTo(
          1.0,
          duration: const Duration(milliseconds: 160),
          curve: tgPageCurve,
        )
        .whenComplete(nav.didStopUserGesture);
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final topInset = MediaQuery.paddingOf(context).top + Tg.barHeight;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return Stack(
          fit: StackFit.expand,
          children: [
            widget.child,
            PositionedDirectional(
              start: 0,
              top: topInset,
              bottom: 0,
              width: 24,
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                dragStartBehavior: DragStartBehavior.down,
                onHorizontalDragStart: _start,
                onHorizontalDragUpdate: (d) => _update(d, width, rtl),
                onHorizontalDragEnd: (d) => _end(d, width, rtl),
                onHorizontalDragCancel: _cancel,
                child: const SizedBox.expand(),
              ),
            ),
          ],
        );
      },
    );
  }
}
