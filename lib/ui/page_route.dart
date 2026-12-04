import 'package:flutter/widgets.dart';

typedef TgPageTransition = ({
  Duration enter,
  Duration exit,
  RouteTransitionsBuilder build,
});

/// 对照 Telegram `ActionBarLayout` 的标准切页时长与缓动曲线。
const tgPageDuration = Duration(milliseconds: 220);
const tgPageCurve = Cubic(0.23, 1.0, 0.32, 1.0);

/// 打开独立页面，复刻 Telegram 前后页协同视差平移与淡入过渡。
Future<T?> pushTgPage<T>(
  BuildContext context,
  WidgetBuilder builder, {
  TgPageTransition? motion,
}) {
  final reduce = MediaQuery.disableAnimationsOf(context);
  return Navigator.of(context).push<T>(
    PageRouteBuilder<T>(
      transitionDuration: reduce
          ? Duration.zero
          : (motion?.enter ?? tgPageDuration),
      reverseTransitionDuration: reduce
          ? Duration.zero
          : (motion?.exit ?? const Duration(milliseconds: 190)),
      pageBuilder: (context, _, _) => builder(context),
      transitionsBuilder:
          motion?.build ??
          (_, animation, secondary, child) => TgPageMotion(
            animation: animation,
            secondaryAnimation: secondary,
            child: child,
          ),
    ),
  );
}

/// 复刻 `ActionBarLayout` 的 48 dp 入场平移及底层页面轻微左移视差效果。
class TgPageMotion extends StatelessWidget {
  const TgPageMotion({
    required this.animation,
    required this.child,
    this.secondaryAnimation,
    super.key,
  });

  final Animation<double> animation;
  final Animation<double>? secondaryAnimation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final distance = rtl ? -48.0 : 48.0;
    final secondary = secondaryAnimation;
    final listenable = secondary == null
        ? animation
        : Listenable.merge([animation, secondary]);
    return AnimatedBuilder(
      animation: listenable,
      child: child,
      builder: (context, child) {
        final p = animation.value;
        final t = animation.status == AnimationStatus.reverse
            ? Curves.easeInCubic.transform(p)
            : tgPageCurve.transform(p);
        final outShift = secondary == null
            ? 0.0
            : -distance * 0.32 * tgPageCurve.transform(secondary.value);
        return Opacity(
          opacity: t.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(distance * (1 - t) + outShift, 0),
            child: child,
          ),
        );
      },
    );
  }
}
