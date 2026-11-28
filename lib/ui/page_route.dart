import 'package:flutter/widgets.dart';

const tgPageDuration = Duration(milliseconds: 150);

/// 打开独立页面，使用与聊天详情相同的平移和淡入动画。
Future<T?> pushTgPage<T>(BuildContext context, WidgetBuilder builder) {
  final duration = MediaQuery.disableAnimationsOf(context)
      ? Duration.zero
      : tgPageDuration;
  return Navigator.of(context).push<T>(
    PageRouteBuilder<T>(
      transitionDuration: duration,
      reverseTransitionDuration: duration,
      pageBuilder: (context, _, _) => builder(context),
      transitionsBuilder: (_, animation, _, child) =>
          TgPageMotion(animation: animation, child: child),
    ),
  );
}

/// 采用 ActionBarLayout 的 48dp 位移以及普通页面的减速曲线。
class TgPageMotion extends StatelessWidget {
  const TgPageMotion({required this.animation, required this.child, super.key});
  final Animation<double> animation;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final distance = Directionality.of(context) == TextDirection.rtl
        ? -48.0
        : 48.0;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final p = animation.value;
        final left = 1 - p;
        final t = animation.status == AnimationStatus.reverse
            ? p * p * p
            : 1 - left * left * left;
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(distance * (1 - t), 0),
            child: child,
          ),
        );
      },
    );
  }
}
