import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart' show PredictiveBackEvent, SwipeEdge;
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
  bool _predictiveCommitting = false;

  void _setPredictiveCommitting(bool value) {
    _predictiveCommitting = value;
    controller?.reverseDuration = reverseTransitionDuration;
  }

  void _setPredictiveCancelling(bool value) {
    controller?.duration = value
        ? (enter == Duration.zero ? Duration.zero : TgMotion.predictiveBackCancel)
        : enter;
  }

  @override
  final bool maintainState = true;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  Duration get transitionDuration => enter;

  @override
  Duration get reverseTransitionDuration => _predictiveCommitting
      ? (exit == Duration.zero ? Duration.zero : TgMotion.predictiveBackCommit)
      : exit;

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
    if (tgIsDesktopLayout(context)) {
      return TgPageMotion(
        animation: animation,
        secondaryAnimation: secondaryAnimation,
        interactiveListenable: navigator?.userGestureInProgressNotifier,
        child: child,
      );
    }
    return _TgPredictiveBackScope<T>(
      route: this,
      animation: animation,
      secondaryAnimation: secondaryAnimation,
      child: _TgEdgeSwipeBack<T>(route: this, child: child),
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
      _predictiveBackActive,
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
            final predictiveBelow =
                secondary != null && _predictiveBackActive.value;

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
            final outShift = secondary == null || predictiveBelow
                ? 0.0
                : -sign * (isInteractive ? width * 0.25 : 16.0) * secT;
            final scrimAlpha = secondary == null || predictiveBelow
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
        !route.popGestureInProgress &&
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
    final gestureInsets = MediaQuery.systemGestureInsetsOf(context);
    final edgeInset = rtl ? gestureInsets.right : gestureInsets.left;
    final disableEdgeSwipe = edgeInset > 0;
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
              width: disableEdgeSwipe ? 0 : 24,
              child: IgnorePointer(
                ignoring: disableEdgeSwipe,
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
            ),
          ],
        );
      },
    );
  }
}

enum TgPredictivePhase { idle, started, dragging, committing, cancelling }

final ValueNotifier<bool> _predictiveBackActive = ValueNotifier<bool>(false);

/// Telegram Android `LaunchActivity` + `ActionBarLayout` 预见性返回视觉参数。
/// 纯数值计算，供固定深度的共享包装树直接消费，避免手势起止时子树拓扑变化导致页面重载。
class TgPredictiveMetrics {
  const TgPredictiveMetrics({
    required this.scale,
    required this.slideX,
    required this.scrimAlpha,
    required this.radius,
    required this.shadowStrength,
    required this.alignment,
  });

  final double scale;
  final double slideX;
  final double scrimAlpha;
  final double radius;
  final double shadowStrength;
  final Alignment alignment;

  static const lazyStart = 0.015;
  static const _maxDragDx = 56.0;
  static const _pivotInset = 82.0;
  static const _cornerRadius = 28.0;

  /// Android `BackEvent.getTouchY()` 上报的是物理像素，需除以设备像素比换算为逻辑 dp。
  /// 同时过滤 NaN / 非有限值，避免污染缩放枢轴 Alignment 导致渲染异常。
  static double? logicalTouchY(
    double devicePixelRatio,
    PredictiveBackEvent event,
  ) {
    final offset = event.touchOffset;
    if (offset == null ||
        !offset.dy.isFinite ||
        (offset == Offset.zero && event.progress <= 0.0)) {
      return null;
    }
    return devicePixelRatio > 0 ? offset.dy / devicePixelRatio : offset.dy;
  }

  static double dragFactor(double rawProgress) {
    final fixed = ((rawProgress - lazyStart) / (1.0 - lazyStart)).clamp(
      0.0,
      1.0,
    );
    return TgMotion.standardDecelerate.transform(fixed);
  }

  static TgPredictiveMetrics compute({
    required double width,
    required double height,
    required bool committing,
    required double rawProgress,
    required double commitProgress,
    required double committedDragT,
    required bool swipeLeft,
    required double? touchY,
  }) {
    final double t56;
    final double scale;
    final double slideX;
    final double scrimAlpha;

    if (committing) {
      final commitT = TgMotion.easeOutQuint.transform(
        commitProgress.clamp(0.0, 1.0),
      );
      t56 = committedDragT;
      scale = lerpDouble(1.0, lerpDouble(0.90, 0.85, commitT)!, t56)!;
      final slideDir = swipeLeft ? 1.0 : -1.0;
      slideX = slideDir * (width + _maxDragDx) * commitT;
      scrimAlpha = (120.0 / 255.0) * 0.8 * t56 * (1.0 - commitT);
    } else {
      t56 = dragFactor(rawProgress);
      scale = lerpDouble(1.0, 0.90, t56)!;
      slideX = 0.0;
      scrimAlpha = (120.0 / 255.0) * 0.8 * t56;
    }

    final radius = _cornerRadius * t56;
    final pivotX = swipeLeft
        ? math.max(0.0, width - _pivotInset)
        : math.min(width, _pivotInset);
    final pivotY = (touchY ?? (height * 0.5)).clamp(0.0, height);
    final alignX = width > 0 ? (pivotX / width) * 2.0 - 1.0 : 0.0;
    final alignY = height > 0 ? (pivotY / height) * 2.0 - 1.0 : 0.0;

    return TgPredictiveMetrics(
      scale: scale,
      slideX: slideX,
      scrimAlpha: scrimAlpha,
      radius: radius,
      shadowStrength: t56,
      alignment: Alignment(alignX, alignY),
    );
  }
}

/// Android 14+ 预见性返回手势宿主，用于独立推入的 `_TgPageRoute` 页面。
/// 始终保持固定深度的渲染树，手势起手/拖拽/取消/提交全程仅变更变换参数，绝不重建子页面状态。
class _TgPredictiveBackScope<T> extends StatefulWidget {
  const _TgPredictiveBackScope({
    required this.route,
    required this.animation,
    required this.secondaryAnimation,
    required this.child,
  });

  final _TgPageRoute<T> route;
  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final Widget child;

  @override
  State<_TgPredictiveBackScope<T>> createState() =>
      _TgPredictiveBackScopeState<T>();
}

class _TgPredictiveBackScopeState<T> extends State<_TgPredictiveBackScope<T>>
    with WidgetsBindingObserver {
  TgPredictivePhase _phase = TgPredictivePhase.idle;
  bool _swipeLeft = true;
  double? _touchY;
  double _committedDragT = 0.0;
  bool _ownsPredictiveFlag = false;
  bool _desktopLayout = false;
  double _devicePixelRatio = 1.0;

  void _setPredictiveFlag(bool active) {
    if (_ownsPredictiveFlag == active) return;
    _ownsPredictiveFlag = active;
    _predictiveBackActive.value = active;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.animation.addStatusListener(_onStatusChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _desktopLayout = tgIsDesktopLayout(context);
    _devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
  }

  @override
  void didUpdateWidget(covariant _TgPredictiveBackScope<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      oldWidget.animation.removeStatusListener(_onStatusChanged);
      widget.animation.addStatusListener(_onStatusChanged);
    }
  }

  @override
  void dispose() {
    _setPredictiveFlag(false);
    widget.animation.removeStatusListener(_onStatusChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _onStatusChanged(AnimationStatus status) {
    if (_phase == TgPredictivePhase.cancelling &&
        status == AnimationStatus.completed) {
      widget.route._setPredictiveCancelling(false);
      _setPredictiveFlag(false);
      if (mounted) {
        setState(() => _phase = TgPredictivePhase.idle);
      }
    } else if (_phase == TgPredictivePhase.committing &&
        status == AnimationStatus.dismissed) {
      widget.route._setPredictiveCommitting(false);
      _setPredictiveFlag(false);
    }
  }

  bool get _routeAllowsPopGesture {
    final route = widget.route;
    if (route.isFirst ||
        route.willHandlePopInternally ||
        route.popDisposition == RoutePopDisposition.doNotPop) {
      return false;
    }
    return _phase == TgPredictivePhase.cancelling ||
        (route.animation?.isCompleted ?? false);
  }

  bool get _enabled =>
      mounted &&
      widget.route.isCurrent &&
      _routeAllowsPopGesture &&
      (_phase == TgPredictivePhase.idle ||
          _phase == TgPredictivePhase.cancelling) &&
      !_desktopLayout;

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (!_enabled) return false;
    // 复刻 Telegram `LaunchActivity.onBackStarted`：先进入待激活态，
    // 不在起手阶段因部分 Android 15/16 ROM 上报 Offset.zero 而拒收后续进度事件。
    widget.route._setPredictiveCommitting(false);
    widget.route._setPredictiveCancelling(false);
    _swipeLeft = backEvent.swipeEdge == SwipeEdge.left;
    _touchY = TgPredictiveMetrics.logicalTouchY(_devicePixelRatio, backEvent);
    _committedDragT = 0.0;
    if (backEvent.progress > TgPredictiveMetrics.lazyStart) {
      FocusManager.instance.primaryFocus?.unfocus();
      _setPredictiveFlag(true);
      widget.route.handleStartBackGesture(progress: 1.0 - backEvent.progress);
      setState(() => _phase = TgPredictivePhase.dragging);
    } else {
      _phase = TgPredictivePhase.started;
    }
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    if (!mounted) return;
    if (_phase != TgPredictivePhase.started &&
        _phase != TgPredictivePhase.dragging) {
      return;
    }
    _swipeLeft = backEvent.swipeEdge == SwipeEdge.left;
    final y = TgPredictiveMetrics.logicalTouchY(_devicePixelRatio, backEvent);
    if (y != null) _touchY = y;
    final progress = (1.0 - backEvent.progress).clamp(0.0, 1.0);
    if (_phase == TgPredictivePhase.started) {
      if (backEvent.progress <= TgPredictiveMetrics.lazyStart) return;
      FocusManager.instance.primaryFocus?.unfocus();
      _setPredictiveFlag(true);
      widget.route.handleStartBackGesture(progress: progress);
      setState(() => _phase = TgPredictivePhase.dragging);
      return;
    }
    widget.route.handleUpdateBackGestureProgress(progress: progress);
    setState(() {});
  }

  @override
  void handleCommitBackGesture() {
    if (!mounted) return;
    if (_phase == TgPredictivePhase.started) {
      _phase = TgPredictivePhase.idle;
      widget.route.navigator?.maybePop();
      return;
    }
    if (_phase != TgPredictivePhase.dragging) return;
    final currentValue = widget.animation.value.clamp(0.001, 1.0);
    final rawProgress = (1.0 - currentValue).clamp(0.0, 1.0);
    _committedDragT = math.max(
      0.25,
      TgPredictiveMetrics.dragFactor(rawProgress),
    );
    widget.route._setPredictiveCommitting(true);
    setState(() => _phase = TgPredictivePhase.committing);
    widget.route.handleCommitBackGesture();
  }

  @override
  void handleCancelBackGesture() {
    if (!mounted) return;
    if (_phase == TgPredictivePhase.started) {
      _phase = TgPredictivePhase.idle;
      return;
    }
    if (_phase != TgPredictivePhase.dragging) return;
    widget.route._setPredictiveCommitting(false);
    widget.route._setPredictiveCancelling(true);
    setState(() => _phase = TgPredictivePhase.cancelling);
    widget.route.handleCancelBackGesture();
    if (widget.animation.status == AnimationStatus.completed) {
      widget.route._setPredictiveCancelling(false);
      _setPredictiveFlag(false);
      setState(() => _phase = TgPredictivePhase.idle);
    }
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final sign = rtl ? -1.0 : 1.0;
    final interactiveListenable =
        widget.route.navigator?.userGestureInProgressNotifier;
    final listenable = Listenable.merge([
      widget.animation,
      widget.secondaryAnimation,
      ?interactiveListenable,
      _predictiveBackActive,
    ]);

    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth.isFinite && constraints.maxWidth > 0
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final height =
            constraints.maxHeight.isFinite && constraints.maxHeight > 0
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;
        return AnimatedBuilder(
          animation: listenable,
          child: widget.child,
          builder: (context, child) {
            final predictive =
                _phase == TgPredictivePhase.dragging ||
                _phase == TgPredictivePhase.committing ||
                _phase == TgPredictivePhase.cancelling;
            final double shiftX;
            final double scale;
            final Alignment alignment;
            final double opacity;
            final double radius;
            final double shadowStrength;
            final double backScrimAlpha;
            final double frontScrimAlpha;
            final double edgeShadowAlpha;

            if (predictive) {
              final animValue = widget.animation.value.clamp(0.0, 1.0);
              final rawProgress = (1.0 - animValue).clamp(0.0, 1.0);
              // `TransitionRoute.handleCommitBackGesture` 内部以 `reverse(from: 1.0)` 驱动退场，
              // 因此提交阶段进度直接为 `1.0 - animValue`，不会卡死在起手位置。
              final commitProgress = _phase == TgPredictivePhase.committing
                  ? (1.0 - animValue).clamp(0.0, 1.0)
                  : 0.0;
              final m = TgPredictiveMetrics.compute(
                width: width,
                height: height,
                committing: _phase == TgPredictivePhase.committing,
                rawProgress: rawProgress,
                commitProgress: commitProgress,
                committedDragT: _committedDragT,
                swipeLeft: _swipeLeft,
                touchY: _touchY,
              );
              shiftX = m.slideX;
              scale = m.scale;
              alignment = m.alignment;
              opacity = 1.0;
              radius = m.radius;
              shadowStrength = m.shadowStrength;
              backScrimAlpha = m.scrimAlpha;
              frontScrimAlpha = 0.0;
              edgeShadowAlpha = 0.0;
            } else {
              final p = widget.animation.value;
              final sec = widget.secondaryAnimation.value;
              final predictiveBelow = _predictiveBackActive.value;
              final isInteractive = interactiveListenable?.value == true;

              final double enterShift;
              if (isInteractive) {
                enterShift = sign * width * (1.0 - p);
                opacity = 1.0;
                edgeShadowAlpha = ((width * (1.0 - p)) / 20.0).clamp(0.0, 1.0);
              } else {
                final t = widget.animation.status == AnimationStatus.reverse
                    ? Curves.easeInCubic.transform(p)
                    : tgPageCurve.transform(p);
                enterShift = sign * 48.0 * (1.0 - t);
                opacity = t.clamp(0.0, 1.0);
                edgeShadowAlpha = 0.0;
              }

              final secT = isInteractive ? sec : tgPageCurve.transform(sec);
              final outShift = predictiveBelow
                  ? 0.0
                  : -sign * (isInteractive ? width * 0.25 : 16.0) * secT;
              shiftX = enterShift + outShift;
              scale = 1.0;
              alignment = Alignment.center;
              radius = 0.0;
              shadowStrength = 0.0;
              backScrimAlpha = 0.0;
              frontScrimAlpha = predictiveBelow
                  ? 0.0
                  : isInteractive
                  ? (secT.clamp(0.0, 0.8) * (120.0 / 255.0))
                  : (secT * 0.12);
            }

            final borderRadius = radius > 0.01
                ? BorderRadius.circular(radius)
                : BorderRadius.zero;

            return Stack(
              fit: StackFit.expand,
              clipBehavior: Clip.none,
              children: [
                IgnorePointer(
                  child: ColoredBox(
                    color: backScrimAlpha > 0.002
                        ? Color.fromRGBO(0, 0, 0, backScrimAlpha)
                        : const Color(0x00000000),
                  ),
                ),
                Opacity(
                  opacity: opacity,
                  child: Transform.translate(
                    offset: Offset(shiftX, 0),
                    child: Transform.scale(
                      scale: scale,
                      alignment: alignment,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: borderRadius,
                          boxShadow: shadowStrength > 0.01
                              ? [
                                  BoxShadow(
                                    color: Color.fromRGBO(
                                      0,
                                      0,
                                      0,
                                      0.24 * shadowStrength,
                                    ),
                                    blurRadius: 24 * shadowStrength,
                                  ),
                                ]
                              : null,
                        ),
                        child: ClipRRect(
                          clipBehavior: radius > 0.01
                              ? Clip.antiAlias
                              : Clip.none,
                          borderRadius: borderRadius,
                          child: Stack(
                            clipBehavior: Clip.none,
                            fit: StackFit.expand,
                            children: [
                              child!,
                              IgnorePointer(
                                child: ColoredBox(
                                  color: frontScrimAlpha > 0.002
                                      ? Color.fromRGBO(0, 0, 0, frontScrimAlpha)
                                      : const Color(0x00000000),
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
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }
}
