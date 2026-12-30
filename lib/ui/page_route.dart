import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart' show PredictiveBackEvent, SwipeEdge;
import 'package:flutter/widgets.dart';

import '../core/system_ui.dart';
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

enum TgPredictivePhase { idle, dragging, committing, cancelling }

enum TgPredictiveBackPriority { paneProjection, route }

/// 单一返回参与方，由 [TgPredictiveBackCoordinator] 统一仲裁。
class TgPredictiveBackParticipant {
  TgPredictiveBackParticipant({
    required this.priority,
    required this.canResume,
    required this.canClaim,
    required this.onStart,
    required this.onUpdate,
    required this.onCommit,
    required this.onCancel,
    required this.onForceCancel,
  });

  final TgPredictiveBackPriority priority;
  final bool Function(PredictiveBackEvent event) canResume;
  final bool Function(PredictiveBackEvent event) canClaim;
  final bool Function(PredictiveBackEvent event) onStart;
  final void Function(PredictiveBackEvent event) onUpdate;
  final VoidCallback onCommit;
  final VoidCallback onCancel;
  final VoidCallback onForceCancel;
}

/// 全局唯一的 Android 预见性返回仲裁器（全应用仅注册 1 份 [WidgetsBindingObserver]）。
///
/// 对齐 FluxDO：按优先级与注册倒序（LIFO）单认领并短路；支持部分机型（如 OriginOS）
/// 在同一次按压内重复派发 `startBackGesture` 而不补发 `cancel` 的重入场景，并在
/// App 退后台/锁屏时自动强制复位。
class TgPredictiveBackCoordinator with WidgetsBindingObserver {
  TgPredictiveBackCoordinator._();

  static final TgPredictiveBackCoordinator instance =
      TgPredictiveBackCoordinator._();

  final List<TgPredictiveBackParticipant> _participants = [];
  TgPredictiveBackParticipant? _active;
  bool _attached = false;

  void register(TgPredictiveBackParticipant participant) {
    if (_participants.contains(participant)) return;
    _participants.add(participant);
    if (!_attached) {
      WidgetsBinding.instance.addObserver(this);
      _attached = true;
    }
  }

  void unregister(TgPredictiveBackParticipant participant) {
    if (identical(_active, participant)) {
      _active = null;
    }
    _participants.remove(participant);
    if (_participants.isEmpty && _attached) {
      WidgetsBinding.instance.removeObserver(this);
      _attached = false;
    }
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent) {
      _forceCancelActive();
      return false;
    }

    // 1. 同一次按压重发 startBackGesture 时延续当前认领者，防止引擎清空 observer。
    final current = _active;
    if (current != null) {
      if (_participants.contains(current) &&
          current.canResume(backEvent) &&
          current.onStart(backEvent)) {
        return true;
      }
      _forceCancelActive();
    }

    // 2. 按 priority 高 -> 注册倒序（LIFO）择优认领。
    final ordered = [
      for (var i = 0; i < _participants.length; i++) (i, _participants[i]),
    ]..sort((a, b) {
        final byPriority = b.$2.priority.index.compareTo(a.$2.priority.index);
        return byPriority != 0 ? byPriority : b.$1.compareTo(a.$1);
      });

    for (final (_, candidate) in ordered) {
      if (!_participants.contains(candidate)) continue;
      if (!candidate.canResume(backEvent) && !candidate.canClaim(backEvent)) {
        continue;
      }
      if (candidate.onStart(backEvent)) {
        _active = candidate;
        return true;
      }
    }
    return false;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    final active = _active;
    if (active == null || !_participants.contains(active)) return;
    active.onUpdate(backEvent);
  }

  @override
  void handleCommitBackGesture() {
    final active = _active;
    if (active == null) return;
    _active = null;
    if (_participants.contains(active)) {
      active.onCommit();
    }
  }

  @override
  void handleCancelBackGesture() {
    final active = _active;
    if (active == null) return;
    _active = null;
    if (_participants.contains(active)) {
      active.onCancel();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _forceCancelActive();
    }
  }

  void _forceCancelActive() {
    final active = _active;
    if (active == null) return;
    _active = null;
    if (_participants.contains(active)) {
      active.onForceCancel();
    }
  }
}

final ValueNotifier<bool> _predictiveBackActive = ValueNotifier<bool>(false);

/// Telegram Android `LaunchActivity` + `ActionBarLayout` 预见性返回视觉参数。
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

  static const _lazyStartThreshold = 0.015;
  static const _maxDragDx = 56.0;
  static const _pivotInset = 82.0;
  static const _defaultCornerRadius = 28.0;

  /// 对照 Telegram `LaunchActivity.LAZY_START` (1.5%) 与 `StandardDecelerate(0, 0, 0, 1)`。
  static double dragFactor(double rawProgress) {
    final normalized =
        ((rawProgress - _lazyStartThreshold) / (1.0 - _lazyStartThreshold))
            .clamp(0.0, 1.0);
    return TgMotion.standardDecelerate.transform(normalized);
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
    double? cornerRadius,
  }) {
    final double translation;
    final double inner;
    final double shadowStrength;

    if (committing) {
      final commitT = TgMotion.easeOutQuint.transform(
        commitProgress.clamp(0.0, 1.0),
      );
      final from = _maxDragDx * committedDragT.clamp(0.0, 1.0);
      translation = lerpDouble(from, width + _maxDragDx, commitT)!;
      inner = lerpDouble(from, width, commitT)!;
      shadowStrength = ((inner / _maxDragDx).clamp(0.0, 1.0)) * (1.0 - commitT);
    } else {
      final t56 = dragFactor(rawProgress);
      translation = _maxDragDx * t56;
      inner = translation;
      shadowStrength = t56;
    }

    final innerRatio = (inner / _maxDragDx).clamp(0.0, 1.0);
    final scale = 1.0 - 0.1 * innerRatio;
    final slideDir = swipeLeft ? 1.0 : -1.0;
    final slideX =
        slideDir * math.max(0.0, translation - inner.clamp(0.0, _maxDragDx));
    final scrimAlpha = (committing || inner > 0.001) && width > 0
        ? (120.0 / 255.0) * ((width - inner) / width).clamp(0.0, 0.8)
        : 0.0;
    final baseCorner = cornerRadius ?? _defaultCornerRadius;
    final radius = (committing || inner > 0.001) ? baseCorner : 0.0;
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
      shadowStrength: shadowStrength,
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

class _TgPredictiveBackScopeState<T>
    extends State<_TgPredictiveBackScope<T>> {
  TgPredictivePhase _phase = TgPredictivePhase.idle;
  bool _swipeLeft = true;
  double? _touchY;
  double _committedDragT = 0.0;
  double _commitStartValue = 1.0;
  bool _desktopLayout = false;
  double _devicePixelRatio = 1.0;
  NavigatorState? _gestureNavigator;

  late final TgPredictiveBackParticipant _participant =
      TgPredictiveBackParticipant(
        priority: TgPredictiveBackPriority.route,
        canResume: _canResume,
        canClaim: _canClaim,
        onStart: _handleStartBackGesture,
        onUpdate: _handleUpdateBackGestureProgress,
        onCommit: _handleCommitBackGesture,
        onCancel: _handleCancelBackGesture,
        onForceCancel: _handleCancelBackGesture,
      );

  bool get _isDragging => _phase == TgPredictivePhase.dragging;

  bool _canResume(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent || _desktopLayout) return false;
    final route = widget.route;
    if (_isDragging) return route.isCurrent;
    if (_phase == TgPredictivePhase.cancelling && _gestureNavigator != null) {
      return route.isCurrent &&
          !route.isFirst &&
          !route.willHandlePopInternally &&
          route.popDisposition != RoutePopDisposition.doNotPop;
    }
    return false;
  }

  bool _canClaim(PredictiveBackEvent backEvent) =>
      !backEvent.isButtonEvent &&
      !_desktopLayout &&
      widget.route.isCurrent &&
      widget.route.popGestureEnabled;

  @override
  void initState() {
    super.initState();
    TgPredictiveBackCoordinator.instance.register(_participant);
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
    TgPredictiveBackCoordinator.instance.unregister(_participant);
    if (_phase != TgPredictivePhase.idle) {
      _predictiveBackActive.value = false;
    }
    _finishUserGesture(deferred: true);
    widget.animation.removeStatusListener(_onStatusChanged);
    super.dispose();
  }

  void _onStatusChanged(AnimationStatus status) {
    if (_phase == TgPredictivePhase.idle) return;
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      _predictiveBackActive.value = false;
      _finishUserGesture();
      if (mounted) setState(() => _phase = TgPredictivePhase.idle);
    }
  }

  void _finishUserGesture({bool deferred = false}) {
    final nav = _gestureNavigator;
    if (nav == null) return;
    _gestureNavigator = null;
    void stop() {
      if (nav.mounted) nav.didStopUserGesture();
    }

    if (deferred) {
      Future.microtask(stop);
    } else {
      stop();
    }
  }

  bool _handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent || _desktopLayout) return false;
    final route = widget.route;
    final progress = (1.0 - backEvent.progress).clamp(0.001, 0.9999);

    if (_isDragging) {
      if (!route.isCurrent) return false;
      _swipeLeft = backEvent.swipeEdge == SwipeEdge.left;
      if (backEvent.touchOffset != null) {
        _touchY = backEvent.touchOffset!.dy / _devicePixelRatio;
      }
      route.handleUpdateBackGestureProgress(progress: progress);
      return true;
    }

    if (_phase == TgPredictivePhase.cancelling && _gestureNavigator != null) {
      route._anim?.stop();
      _swipeLeft = backEvent.swipeEdge == SwipeEdge.left;
      if (backEvent.touchOffset != null) {
        _touchY = backEvent.touchOffset!.dy / _devicePixelRatio;
      }
      route.handleUpdateBackGestureProgress(progress: progress);
      setState(() => _phase = TgPredictivePhase.dragging);
      return true;
    }

    if (!route.isCurrent || !route.popGestureEnabled) return false;
    final nav = route.navigator;
    if (nav == null) return false;

    FocusManager.instance.primaryFocus?.unfocus();
    _swipeLeft = backEvent.swipeEdge == SwipeEdge.left;
    _touchY = backEvent.touchOffset!.dy / _devicePixelRatio;
    _committedDragT = 0.0;
    _commitStartValue = 1.0;
    _gestureNavigator = nav;
    _predictiveBackActive.value = true;
    route.handleStartBackGesture(progress: progress);
    setState(() => _phase = TgPredictivePhase.dragging);
    return true;
  }

  void _handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    if (!mounted || !_isDragging) return;
    _swipeLeft = backEvent.swipeEdge == SwipeEdge.left;
    if (backEvent.touchOffset != null) {
      _touchY = backEvent.touchOffset!.dy / _devicePixelRatio;
    }
    widget.route.handleUpdateBackGestureProgress(
      progress: (1.0 - backEvent.progress).clamp(0.001, 0.9999),
    );
  }

  void _handleCommitBackGesture() {
    if (!mounted || !_isDragging) return;
    final currentValue = widget.animation.value.clamp(0.001, 1.0);
    final rawProgress = (1.0 - currentValue).clamp(0.0, 1.0);
    _commitStartValue = currentValue;
    _committedDragT = TgPredictiveMetrics.dragFactor(rawProgress);
    setState(() => _phase = TgPredictivePhase.committing);

    final route = widget.route;
    final nav = _gestureNavigator;
    if (nav != null && route.isCurrent) {
      nav.pop();
      final ctrl = route._anim;
      if (ctrl != null && ctrl.isAnimating) {
        ctrl.animateBack(
          0.0,
          duration: TgMotion.predictiveBackCommit,
          curve: Curves.linear,
        );
      } else {
        _predictiveBackActive.value = false;
        _finishUserGesture();
        setState(() => _phase = TgPredictivePhase.idle);
      }
    }
  }

  void _handleCancelBackGesture() {
    if (!mounted || !_isDragging) return;
    setState(() => _phase = TgPredictivePhase.cancelling);
    final ctrl = widget.route._anim;
    if (ctrl != null && !ctrl.isCompleted) {
      ctrl.animateTo(
        1.0,
        duration: TgMotion.predictiveBackCancel,
        curve: TgMotion.easeOutQuint,
      );
    } else {
      _predictiveBackActive.value = false;
      _finishUserGesture();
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
            final activePhase = widget.route.popGestureInProgress
                ? _phase
                : TgPredictivePhase.idle;
            final predictive = activePhase != TgPredictivePhase.idle;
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
              final commitProgress = _phase == TgPredictivePhase.committing
                  ? (1.0 - (animValue / _commitStartValue)).clamp(0.0, 1.0)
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
                cornerRadius: TgSystemUi.screenCornerRadius,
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
