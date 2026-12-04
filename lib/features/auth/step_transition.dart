import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../ui/controls/floating_button.dart';
import '../../ui/platform.dart';

/// 登录与注册的表单步骤。返回时按相反方向切换。
enum AuthStep {
  phone,
  email,
  phoneCode,
  registerPhone,
  registerCode;

  bool get code => this == phoneCode || this == registerCode;
  bool get registering => this == registerPhone || this == registerCode;
  bool get phoneEntry => this == phone || this == registerPhone;
}

/// 在视口内平移表单，语言入口与下一步按钮不随表单横向移动。
class AuthStepTransition extends StatefulWidget {
  const AuthStepTransition({
    required this.step,
    required this.form,
    required this.language,
    required this.action,
    super.key,
  });

  static const actionExtent = 56.0;

  final AuthStep step;
  final Widget Function(AuthStep step, bool interactive) form;
  final Widget language;
  final Widget Function(bool interactive) action;

  @override
  State<AuthStepTransition> createState() => _AuthStepTransitionState();
}

class _AuthStepTransitionState extends State<AuthStepTransition>
    with TickerProviderStateMixin {
  static const _buttonCurve = Cubic(.23, 1, .32, 1);
  late final _slide = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 300),
    value: 1,
  )..addStatusListener(_slideStatus);
  late final _button = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 380),
    value: 1,
  )..addStatusListener(_buttonStatus);
  late final _buttonOffset = _button.drive(
    Tween(
      begin: const Offset(0, 40 / AuthStepTransition.actionExtent),
      end: Offset.zero,
    ),
  );
  late final _buttonScale = _button.drive(Tween(begin: .4, end: 1.0));
  AuthStep? _previous;
  double _direction = 1;
  bool _animate = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _animate =
        (defaultTargetPlatform == TargetPlatform.android ||
            tgIsDesktopLayout(context)) &&
        !MediaQuery.disableAnimationsOf(context);
    if (!_animate) {
      _previous = null;
      _slide.value = 1;
      _button.value = 1;
    }
  }

  @override
  void didUpdateWidget(AuthStepTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_animate || widget.step == oldWidget.step) return;
    _previous = oldWidget.step;
    _direction = widget.step.index > oldWidget.step.index ? 1 : -1;
    _slide.forward(from: 0);
    _button.animateBack(0, curve: _buttonCurve);
  }

  void _slideStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || _previous == null) return;
    setState(() => _previous = null);
    _button.animateTo(1, curve: _buttonCurve);
  }

  void _buttonStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) setState(() {});
  }

  Widget _page(AuthStep step, {required bool leaving}) {
    final interactive = !leaving && _previous == null;
    final position = _previous == null
        ? const AlwaysStoppedAnimation(Offset.zero)
        : _slide
              .drive(CurveTween(curve: const _StepCurve()))
              .drive(
                Tween(
                  begin: leaving ? Offset.zero : Offset(_direction, 0),
                  end: leaving ? Offset(-_direction, 0) : Offset.zero,
                ),
              );
    return SlideTransition(
      key: ValueKey(step),
      position: position,
      child: IgnorePointer(
        ignoring: !interactive,
        child: ExcludeFocus(
          excluding: !interactive,
          child: ExcludeSemantics(
            excluding: !interactive,
            child: widget.form(step, interactive),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final actionEnabled = _previous == null && _button.isCompleted;
    return Stack(
      children: [
        Positioned.fill(
          child: ClipRect(
            child: AutofillGroup(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (_previous case final step?) _page(step, leaving: true),
                  _page(widget.step, leaving: false),
                ],
              ),
            ),
          ),
        ),
        PositionedDirectional(top: 0, end: 0, child: widget.language),
        PositionedDirectional(
          end: TgFloatingButton.endMargin,
          bottom: TgFloatingButton.bottomMargin,
          child: SlideTransition(
            position: _buttonOffset,
            child: ScaleTransition(
              scale: _buttonScale,
              child: FadeTransition(
                opacity: _button,
                child: ExcludeSemantics(
                  excluding: !actionEnabled,
                  child: widget.action(actionEnabled),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _slide.dispose();
    _button.dispose();
    super.dispose();
  }
}

/// 对应原版的余弦进度，起点和终点速度为零。
class _StepCurve extends Curve {
  const _StepCurve();

  @override
  double transformInternal(double t) => (1 - math.cos(math.pi * t)) / 2;
}
