import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../theme/theme.dart';

part 'floating_button_paint.dart';

/// 在按钮中心绘制图案，使用传入颜色的透明度。
typedef TgFloatingGlyph =
    void Function(Canvas canvas, Offset center, Color color);

/// 登录、联系人共用的圆形按钮。触摸、键盘和读屏不参与绘制。
class TgFloatingButton extends StatefulWidget {
  const TgFloatingButton({
    required this.glyph,
    required this.label,
    required this.onPressed,
    this.diameter = 48,
    this.loading = false,
    super.key,
  });

  static const endMargin = 20.0, bottomMargin = 14.0;
  final TgFloatingGlyph? glyph;
  final String label;
  final VoidCallback? onPressed;
  final double diameter;
  final bool loading;

  @override
  State<TgFloatingButton> createState() => _TgFloatingButtonState();
}

class _TgFloatingButtonState extends State<TgFloatingButton>
    with TickerProviderStateMixin {
  static const _fadeDuration = Duration(milliseconds: 380);
  static const _fadeCurve = Cubic(.23, 1, .32, 1);
  late final _progress =
      AnimationController(
        vsync: this,
        duration: _fadeDuration,
        value: widget.loading ? 1 : 0,
      )..addStatusListener((status) {
        if (status == AnimationStatus.dismissed) _rotation.stop();
      });
  late final _rotation = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 4),
  );
  late final _scale = AnimationController.unbounded(vsync: this, value: 1);
  final _pressed = ValueNotifier(false), _focused = ValueNotifier(false);
  late final _repaint = Listenable.merge([
    _progress,
    _rotation,
    _scale,
    _pressed,
    _focused,
  ]);
  bool? _previousReduceMotion;
  bool get _reduceMotion => _previousReduceMotion ?? false;
  VoidCallback? get _onTap => widget.loading ? null : widget.onPressed;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_previousReduceMotion == reduceMotion) return;
    _previousReduceMotion = reduceMotion;
    _scale.value = _pressed.value && !reduceMotion ? .9 : 1;
    _syncProgress(animate: false);
  }

  @override
  void didUpdateWidget(TgFloatingButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_onTap == null) _setPressed(false);
    if (oldWidget.loading != widget.loading) _syncProgress(animate: true);
  }

  /// 请求结束后，等圆弧淡出再停止计时。
  void _syncProgress({required bool animate}) {
    final target = widget.loading ? 1.0 : 0.0;
    if (_reduceMotion || !animate) {
      _progress.value = target;
    } else if (widget.loading) {
      _progress.animateTo(1, duration: _fadeDuration, curve: _fadeCurve);
    } else {
      _progress.animateBack(0, duration: _fadeDuration, curve: _fadeCurve);
    }
    if (_reduceMotion || (!widget.loading && _progress.value == 0)) {
      _rotation.stop();
    } else if (!_rotation.isAnimating) {
      _rotation.repeat();
    }
  }

  void _setPressed(bool value) {
    if (_pressed.value == value) return;
    _pressed.value = value;
    if (!_reduceMotion) {
      _scale.animateTo(
        value ? .9 : 1,
        duration: Duration(milliseconds: value ? 80 : 350),
        curve: value ? Curves.easeInOutSine : const _ReleaseCurve(),
      );
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    _rotation.dispose();
    _scale.dispose();
    _pressed.dispose();
    _focused.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final onTap = _onTap;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: widget.label,
      onTap: onTap,
      child: FocusableActionDetector(
        enabled: onTap != null,
        mouseCursor: onTap != null
            ? SystemMouseCursors.click
            : SystemMouseCursors.basic,
        onShowFocusHighlight: (focused) => _focused.value = focused,
        actions: {
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) => _onTap?.call(),
          ),
        },
        child: GestureDetector(
          excludeFromSemantics: true,
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          onTapDown: onTap != null ? (_) => _setPressed(true) : null,
          onTapUp: onTap != null ? (_) => _setPressed(false) : null,
          onTapCancel: onTap != null ? () => _setPressed(false) : null,
          child: RepaintBoundary(
            child: CustomPaint(
              size: Size.square(widget.diameter),
              painter: _FloatingButtonPainter(
                this,
                widget.glyph,
                _reduceMotion,
                TgTheme.of(context).floating,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// 按钮松手后稍微放大，再回到原尺寸。
class _ReleaseCurve extends Curve {
  const _ReleaseCurve();

  @override
  double transformInternal(double t) {
    final x = t - 1;
    return x * x * (2.5 * x + 1.5) + 1;
  }
}
