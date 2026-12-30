import 'dart:math' as math;
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart' show PredictiveBackEvent, SwipeEdge;
import 'package:flutter/widgets.dart';
import '../../core/system_ui.dart';
import '../../ui/motion.dart';
import '../../ui/page_route.dart';
import '../../ui/platform.dart';
import 'desktop_sidebar.dart';
import '../../ui/theme/theme.dart';

/// 栏宽和双栏切换条件取自桌面版 Telegram 的 `window.style` 和 `core_settings.h`。
class HomeAdaptive extends StatefulWidget {
  const HomeAdaptive({
    required this.left,
    required this.details,
    required this.placeholder,
    required this.selected,
    required this.searching,
    required this.onBack,
    this.detailsUseWindowInsets = false,
    this.detailTopBar,
    super.key,
  });
  final Widget left, placeholder;
  final Widget? detailTopBar;
  final Widget Function(bool back) details;
  final bool selected, searching, detailsUseWindowInsets;
  final VoidCallback onBack;
  static double leftMinimumFor({required bool desktop}) =>
      desktop ? 260.0 + DesktopSidebar.width : 260.0;
  static const _mainMinimum = 380.0;
  static bool isWide(double width, {required bool desktop}) =>
      desktop && width >= leftMinimumFor(desktop: true) + _mainMinimum;

  @override
  State<HomeAdaptive> createState() => _HomeAdaptiveState();
}

class _HomeAdaptiveState extends State<HomeAdaptive> {
  double _ratio = 5 / 14;
  double? _dragStartX;
  double? _dragStartLeft;
  @override
  Widget build(BuildContext context) {
    final desktop = tgIsDesktopLayout(context);
    final divider = TgTheme.of(context).divider;
    return SafeArea(
      top: false,
      bottom: false,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final wide = HomeAdaptive.isWide(width, desktop: desktop);
          final list = _HomeInsets(bottom: wide, child: widget.left);
          final detail = widget.selected ? widget.details(!wide) : null;
          final pane = detail == null
              ? null
              : widget.detailsUseWindowInsets
              ? detail
              : _HomeInsets(key: detail.key, bottom: true, child: detail);
          return PopScope(
            canPop: !widget.searching && (wide || !widget.selected),
            onPopInvokedWithResult: (popped, result) {
              if (!popped) widget.onBack();
            },
            child: wide
                ? KeyedSubtree(
                    key: const ValueKey('home_layout_split'),
                    child: _split(width, desktop, list, pane, divider),
                  )
                : _SingleColumn(
                    key: const ValueKey('home_layout_single'),
                    list: list,
                    detail: pane,
                    onBack: widget.onBack,
                  ),
          );
        },
      ),
    );
  }

  Widget _split(
    double width,
    bool desktop,
    Widget list,
    Widget? pane,
    Color divider,
  ) {
    final leftMin = HomeAdaptive.leftMinimumFor(desktop: desktop);
    final left = math
        .max(leftMin, width * _ratio)
        .clamp(leftMin, width - HomeAdaptive._mainMinimum)
        .toDouble();
    return Stack(
      children: [
        Row(
          children: [
            SizedBox(width: left, child: list),
            Expanded(
              child: Column(
                children: [
                  if (widget.detailTopBar != null) widget.detailTopBar!,
                  Expanded(
                    child:
                        pane ??
                        _HomeInsets(bottom: true, child: widget.placeholder),
                  ),
                ],
              ),
            ),
          ],
        ),
        Positioned(
          left: left - 3,
          top: 0,
          bottom: 0,
          width: 6,
          child: MouseRegion(
            cursor: SystemMouseCursors.resizeColumn,
            child: GestureDetector(
              key: const ValueKey('home_split_divider'),
              behavior: HitTestBehavior.opaque,
              onHorizontalDragStart: (d) {
                _dragStartX = d.globalPosition.dx;
                _dragStartLeft = left;
              },
              onHorizontalDragUpdate: (d) {
                final startX = _dragStartX;
                final startLeft = _dragStartLeft;
                if (startX == null || startLeft == null) return;
                final nextLeft = (startLeft + (d.globalPosition.dx - startX))
                    .clamp(leftMin, width - HomeAdaptive._mainMinimum);
                setState(() => _ratio = nextLeft / width);
              },
              onHorizontalDragEnd: (_) {
                _dragStartX = null;
                _dragStartLeft = null;
              },
              onHorizontalDragCancel: () {
                _dragStartX = null;
                _dragStartLeft = null;
              },
              child: Align(
                alignment: Alignment.center,
                child: SizedBox(
                  width: 1,
                  height: double.infinity,
                  child: ColoredBox(color: divider),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// 列表和设置自行避开系统栏，聊天可在窗口边缘单独绘制壁纸。
class _HomeInsets extends StatelessWidget {
  const _HomeInsets({required this.bottom, required this.child, super.key});
  final bool bottom;
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
    left: false,
    right: false,
    bottom: bottom,
    child: Builder(
      builder: (inner) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(inner).bottom,
        ),
        child: MediaQuery.removeViewInsets(
          context: inner,
          removeBottom: true,
          child: child,
        ),
      ),
    ),
  );
}

/// 移动端单栏主页与聊天/设置切换容器：保留会话列表滚动位置，提供 Telegram 协同视差、压暗与左边缘侧滑返回。
class _SingleColumn extends StatefulWidget {
  const _SingleColumn({
    required this.list,
    required this.onBack,
    this.detail,
    super.key,
  });

  final Widget list;
  final Widget? detail;
  final VoidCallback onBack;

  @override
  State<_SingleColumn> createState() => _SingleColumnState();
}

class _SingleColumnState extends State<_SingleColumn>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress = AnimationController(
    vsync: this,
    value: widget.detail == null ? 0.0 : 1.0,
    duration: tgPageDuration,
    reverseDuration: tgPageReverseDuration,
  )..addStatusListener(_onStatus);

  Widget? _displayed;
  bool _dragging = false;
  double _lastGlobalX = 0;

  TgPredictivePhase _predictivePhase = TgPredictivePhase.idle;
  bool _predictiveSwipeLeft = true;
  double? _predictiveTouchY;
  double _predictiveCommittedDragT = 0.0;
  double _predictiveCommitStartValue = 1.0;
  bool _desktopLayout = false;
  double _devicePixelRatio = 1.0;
  bool _isCurrentRoute = true;

  late final TgPredictiveBackParticipant _participant =
      TgPredictiveBackParticipant(
        priority: TgPredictiveBackPriority.paneProjection,
        canResume: _canResumePredictiveBack,
        canClaim: _canClaimPredictiveBack,
        onStart: _handleStartBackGesture,
        onUpdate: _handleUpdateBackGestureProgress,
        onCommit: _handleCommitBackGesture,
        onCancel: _handleCancelBackGesture,
        onForceCancel: _handleCancelBackGesture,
      );

  @override
  void initState() {
    super.initState();
    _displayed = widget.detail;
    TgPredictiveBackCoordinator.instance.register(_participant);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _desktopLayout = tgIsDesktopLayout(context);
    _devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
    _isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? true;
  }

  @override
  void didUpdateWidget(_SingleColumn oldWidget) {
    super.didUpdateWidget(oldWidget);
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (widget.detail != null) {
      _displayed = widget.detail;
      if (!_dragging && _predictivePhase == TgPredictivePhase.idle) {
        if (reduced) {
          _progress.value = 1.0;
        } else if (oldWidget.detail == null) {
          _progress.forward(from: 0.0);
        } else if (_progress.value < 1.0) {
          _progress.forward();
        }
      }
    } else if (oldWidget.detail != null) {
      _dragging = false;
      _predictivePhase = TgPredictivePhase.idle;
      if (reduced || _progress.value <= 0.001) {
        _progress.value = 0.0;
        _displayed = null;
      } else {
        _progress.reverse();
      }
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.dismissed &&
        widget.detail == null &&
        _displayed != null) {
      setState(() => _displayed = null);
    }
  }

  @override
  void dispose() {
    TgPredictiveBackCoordinator.instance.unregister(_participant);
    _progress.dispose();
    super.dispose();
  }

  bool get _hasActiveDetail =>
      mounted &&
      widget.detail != null &&
      _displayed != null &&
      !_desktopLayout &&
      _isCurrentRoute;

  bool _canResumePredictiveBack(PredictiveBackEvent backEvent) =>
      !backEvent.isButtonEvent &&
      _hasActiveDetail &&
      (_predictivePhase == TgPredictivePhase.dragging ||
          _predictivePhase == TgPredictivePhase.cancelling);

  bool _canClaimPredictiveBack(PredictiveBackEvent backEvent) =>
      !backEvent.isButtonEvent &&
      _hasActiveDetail &&
      _predictivePhase == TgPredictivePhase.idle;

  bool _handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent || !_hasActiveDetail) return false;
    final progress = (1.0 - backEvent.progress).clamp(0.0, 1.0);
    if (_predictivePhase == TgPredictivePhase.dragging) {
      _predictiveSwipeLeft = backEvent.swipeEdge == SwipeEdge.left;
      if (backEvent.touchOffset != null) {
        _predictiveTouchY = backEvent.touchOffset!.dy / _devicePixelRatio;
      }
      _progress.value = progress;
      return true;
    }
    if (_predictivePhase == TgPredictivePhase.cancelling) {
      _progress.stop();
      _predictiveSwipeLeft = backEvent.swipeEdge == SwipeEdge.left;
      if (backEvent.touchOffset != null) {
        _predictiveTouchY = backEvent.touchOffset!.dy / _devicePixelRatio;
      }
      _progress.value = progress;
      setState(() => _predictivePhase = TgPredictivePhase.dragging);
      return true;
    }
    if (_predictivePhase != TgPredictivePhase.idle) return false;
    _dragging = false;
    FocusManager.instance.primaryFocus?.unfocus();
    _predictiveSwipeLeft = backEvent.swipeEdge == SwipeEdge.left;
    _predictiveTouchY = backEvent.touchOffset!.dy / _devicePixelRatio;
    _predictiveCommittedDragT = 0.0;
    _predictiveCommitStartValue = 1.0;
    _progress.stop();
    _progress.value = progress;
    setState(() => _predictivePhase = TgPredictivePhase.dragging);
    return true;
  }

  void _handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    if (!mounted || _predictivePhase != TgPredictivePhase.dragging) return;
    _predictiveSwipeLeft = backEvent.swipeEdge == SwipeEdge.left;
    if (backEvent.touchOffset != null) {
      _predictiveTouchY = backEvent.touchOffset!.dy / _devicePixelRatio;
    }
    _progress.value = (1.0 - backEvent.progress).clamp(0.0, 1.0);
  }

  void _handleCommitBackGesture() {
    if (!mounted || _predictivePhase != TgPredictivePhase.dragging) return;
    final currentValue = _progress.value.clamp(0.001, 1.0);
    final rawProgress = (1.0 - currentValue).clamp(0.0, 1.0);
    _predictiveCommitStartValue = currentValue;
    _predictiveCommittedDragT = TgPredictiveMetrics.dragFactor(rawProgress);
    if (MediaQuery.disableAnimationsOf(context)) {
      _progress.value = 0.0;
      setState(() => _predictivePhase = TgPredictivePhase.idle);
      if (widget.detail != null) widget.onBack();
      return;
    }
    setState(() => _predictivePhase = TgPredictivePhase.committing);
    _progress
        .animateTo(
          0.0,
          duration: TgMotion.predictiveBackCommit,
          curve: Curves.linear,
        )
        .whenComplete(() {
          if (!mounted || _predictivePhase != TgPredictivePhase.committing) {
            return;
          }
          setState(() => _predictivePhase = TgPredictivePhase.idle);
          if (widget.detail != null) widget.onBack();
        });
  }

  void _handleCancelBackGesture() {
    if (!mounted || _predictivePhase != TgPredictivePhase.dragging) return;
    if (MediaQuery.disableAnimationsOf(context) || _progress.value >= 0.999) {
      _progress.value = 1.0;
      setState(() => _predictivePhase = TgPredictivePhase.idle);
      return;
    }
    setState(() => _predictivePhase = TgPredictivePhase.cancelling);
    _progress
        .animateTo(
          1.0,
          duration: TgMotion.predictiveBackCancel,
          curve: TgMotion.easeOutQuint,
        )
        .whenComplete(() {
          if (mounted && _predictivePhase == TgPredictivePhase.cancelling) {
            setState(() => _predictivePhase = TgPredictivePhase.idle);
          }
        });
  }

  void _onDragStart(DragStartDetails details) {
    if (widget.detail == null || _predictivePhase != TgPredictivePhase.idle) {
      return;
    }
    _dragging = true;
    _lastGlobalX = details.globalPosition.dx;
    _progress.stop();
  }

  void _onDragUpdate(DragUpdateDetails details, double width, bool rtl) {
    if (!_dragging || width <= 0) return;
    final x = details.globalPosition.dx;
    final delta = (x - _lastGlobalX) * (rtl ? -1.0 : 1.0);
    _lastGlobalX = x;
    _progress.value = (_progress.value - delta / width).clamp(0.0, 1.0);
  }

  void _onDragEnd(DragEndDetails details, double width, bool rtl) {
    if (!_dragging) return;
    _dragging = false;
    final velocity = (details.primaryVelocity ?? 0) * (rtl ? -1.0 : 1.0);
    final dragged = 1.0 - _progress.value;
    final shouldPop = velocity >= 800.0 || (velocity >= -200.0 && dragged > 1 / 3);
    if (shouldPop) {
      final ms = math.max(140, (200 * _progress.value).round());
      _progress
          .animateTo(
            0.0,
            duration: Duration(milliseconds: ms),
            curve: tgPageCurve,
          )
          .whenComplete(() {
            if (mounted && widget.detail != null) widget.onBack();
          });
    } else {
      final ms = math.max(120, (240 * (1.0 - _progress.value)).round());
      _progress.animateTo(
        1.0,
        duration: Duration(milliseconds: ms),
        curve: tgPageCurve,
      );
    }
  }

  void _onDragCancel() {
    if (!_dragging) return;
    _dragging = false;
    _progress.animateTo(
      1.0,
      duration: const Duration(milliseconds: 160),
      curve: tgPageCurve,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final sign = rtl ? -1.0 : 1.0;
    final topInset = MediaQuery.paddingOf(context).top + Tg.barHeight;
    final gestureInsets = MediaQuery.systemGestureInsetsOf(context);
    final edgeInset = rtl ? gestureInsets.right : gestureInsets.left;
    final disableEdgeSwipe = edgeInset > 0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final height =
            constraints.maxHeight.isFinite && constraints.maxHeight > 0
            ? constraints.maxHeight
            : MediaQuery.sizeOf(context).height;
        return AnimatedBuilder(
          animation: _progress,
          builder: (context, _) {
            final p = _progress.value;
            final predictive =
                _predictivePhase == TgPredictivePhase.dragging ||
                _predictivePhase == TgPredictivePhase.committing ||
                _predictivePhase == TgPredictivePhase.cancelling;
            final active = _displayed != null && (predictive || p > 0.001);
            final covered =
                widget.detail != null &&
                p >= 0.999 &&
                !_dragging &&
                !predictive;

            final double backShift;
            final double scrimAlpha;
            final double frontShift;
            final double frontScale;
            final Alignment frontAlignment;
            final double frontOpacity;
            final double frontRadius;
            final double frontShadowStrength;
            final double edgeShadowAlpha;

            if (predictive) {
              final rawProgress = (1.0 - p).clamp(0.0, 1.0);
              final commitProgress =
                  _predictivePhase == TgPredictivePhase.committing
                  ? (1.0 - (p / _predictiveCommitStartValue)).clamp(0.0, 1.0)
                  : 0.0;
              final m = TgPredictiveMetrics.compute(
                width: width,
                height: height,
                committing: _predictivePhase == TgPredictivePhase.committing,
                rawProgress: rawProgress,
                commitProgress: commitProgress,
                committedDragT: _predictiveCommittedDragT,
                swipeLeft: _predictiveSwipeLeft,
                touchY: _predictiveTouchY,
                cornerRadius: TgSystemUi.screenCornerRadius,
              );
              backShift = 0.0;
              scrimAlpha = m.scrimAlpha;
              frontShift = m.slideX;
              frontScale = m.scale;
              frontAlignment = m.alignment;
              frontOpacity = 1.0;
              frontRadius = m.radius;
              frontShadowStrength = m.shadowStrength;
              edgeShadowAlpha = 0.0;
            } else {
              final t = _dragging
                  ? p
                  : (_progress.status == AnimationStatus.reverse
                        ? Curves.easeInCubic.transform(p)
                        : tgPageCurve.transform(p));
              backShift = -sign * (_dragging ? width * 0.25 : 18.0) * t;
              scrimAlpha = _dragging
                  ? (t.clamp(0.0, 0.8) * (120.0 / 255.0))
                  : (t * 0.14);
              frontShift = _dragging
                  ? sign * width * (1.0 - p)
                  : sign * 48.0 * (1.0 - t);
              frontScale = 1.0;
              frontAlignment = Alignment.center;
              frontOpacity = _dragging ? 1.0 : t.clamp(0.0, 1.0);
              frontRadius = 0.0;
              frontShadowStrength = 0.0;
              edgeShadowAlpha = _dragging
                  ? ((width * (1.0 - p)) / 20.0).clamp(0.0, 1.0)
                  : 0.0;
            }

            final borderRadius = frontRadius > 0.01
                ? BorderRadius.circular(frontRadius)
                : BorderRadius.zero;
            final showEdgeDetector =
                widget.detail != null && !predictive && !disableEdgeSwipe;

            return Stack(
              fit: StackFit.expand,
              children: [
                IgnorePointer(
                  ignoring: widget.detail != null,
                  child: ExcludeSemantics(
                    excluding: widget.detail != null,
                    child: ExcludeFocus(
                      excluding: widget.detail != null,
                      child: TickerMode(
                        enabled: !covered,
                        child: Transform.translate(
                          offset: Offset(backShift, 0),
                          child: RepaintBoundary(child: widget.list),
                        ),
                      ),
                    ),
                  ),
                ),
                IgnorePointer(
                  child: ColoredBox(
                    color: scrimAlpha > 0.002
                        ? Color.fromRGBO(0, 0, 0, scrimAlpha)
                        : const Color(0x00000000),
                  ),
                ),
                if (active)
                  Transform.translate(
                    offset: Offset(frontShift, 0),
                    child: Transform.scale(
                      scale: frontScale,
                      alignment: frontAlignment,
                      child: Opacity(
                        opacity: frontOpacity,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: borderRadius,
                            boxShadow: frontShadowStrength > 0.01
                                ? [
                                    BoxShadow(
                                      color: Color.fromRGBO(
                                        0,
                                        0,
                                        0,
                                        0.24 * frontShadowStrength,
                                      ),
                                      blurRadius: 24 * frontShadowStrength,
                                    ),
                                  ]
                                : null,
                          ),
                          child: ClipRRect(
                            clipBehavior: frontRadius > 0.01
                                ? Clip.antiAlias
                                : Clip.none,
                            borderRadius: borderRadius,
                            child: Stack(
                              clipBehavior: Clip.none,
                              fit: StackFit.expand,
                              children: [
                                IgnorePointer(
                                  ignoring: widget.detail == null || predictive,
                                  child: ExcludeSemantics(
                                    excluding: widget.detail == null,
                                    child: ExcludeFocus(
                                      excluding: widget.detail == null,
                                      child: RepaintBoundary(
                                        child: _displayed!,
                                      ),
                                    ),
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
                                PositionedDirectional(
                                  start: 0,
                                  top: topInset,
                                  bottom: 0,
                                  width: showEdgeDetector ? 24 : 0,
                                  child: IgnorePointer(
                                    ignoring: !showEdgeDetector,
                                    child: GestureDetector(
                                      behavior: HitTestBehavior.translucent,
                                      dragStartBehavior: DragStartBehavior.down,
                                      onHorizontalDragStart: _onDragStart,
                                      onHorizontalDragUpdate: (d) =>
                                          _onDragUpdate(d, width, rtl),
                                      onHorizontalDragEnd: (d) =>
                                          _onDragEnd(d, width, rtl),
                                      onHorizontalDragCancel: _onDragCancel,
                                      child: const SizedBox.expand(),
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
