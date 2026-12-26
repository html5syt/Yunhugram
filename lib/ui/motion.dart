import 'package:flutter/widgets.dart';

/// 统一对照 Telegram Android (`CubicBezierInterpolator`) 与 Telegram Desktop (`anim::easeOutCirc` / `boxDuration`) 的动效标准。
abstract final class TgMotion {
  /// Android Telegram 标准快出慢停曲线 (`CubicBezierInterpolator.EASE_OUT_QUINT`)。
  static const easeOutQuint = Cubic(0.23, 1.0, 0.32, 1.0);

  /// Android Telegram 柔和减速曲线 (`CubicBezierInterpolator.EASE_OUT`)。
  static const easeOut = Cubic(0.0, 0.0, 0.58, 1.0);

  /// Android Telegram 加速离场曲线 (`CubicBezierInterpolator.EASE_IN`)。
  static const easeIn = Cubic(0.42, 0.0, 1.0, 1.0);

  /// Android Telegram 双向平滑曲线 (`CubicBezierInterpolator.EASE_BOTH`)。
  static const easeBoth = Cubic(0.42, 0.0, 0.58, 1.0);

  /// Android Telegram 轻微回弹曲线 (`CubicBezierInterpolator.EASE_OUT_BACK`)。
  static const easeOutBack = Cubic(0.34, 1.56, 0.64, 1.0);

  /// Telegram Desktop 标准圆弧减速曲线 (`anim::easeOutCirc`)。
  static const desktopEaseOut = Cubic(0.0, 0.55, 0.45, 1.0);

  /// Telegram Desktop 正弦缓入缓出曲线 (`anim::sineInOut`)。
  static const desktopSineInOut = Cubic(0.37, 0.0, 0.63, 1.0);

  /// Android 预见性返回进度减速曲线 (`CubicBezierInterpolator.StandardDecelerate`)。
  static const standardDecelerate = Cubic(0.0, 0.0, 0.0, 1.0);

  /// Android 预见性返回提交/取消收尾时长（对照 `ActionBarLayout.animateBackEndAnimation`）。
  static const predictiveBackCommit = Duration(milliseconds: 380);
  static const predictiveBackCancel = Duration(milliseconds: 320);

  /// 页面切换时长（移动端 250ms / 桌面端 180ms）。
  static const mobilePageEnter = Duration(milliseconds: 250);
  static const mobilePageExit = Duration(milliseconds: 210);
  static const desktopPage = Duration(milliseconds: 180);

  /// 桌面抽屉与侧栏开关时长（180ms）。
  static const drawer = Duration(milliseconds: 180);
  static const sidebar = Duration(milliseconds: 180);

  /// 居中弹窗时长（对照 `lib-ui-layers.style` `boxDuration: 200`）。
  static const modal = Duration(milliseconds: 200);

  /// 弹出菜单与气泡菜单时长。
  static const desktopMenu = Duration(milliseconds: 150);
  static const mobileMenu = Duration(milliseconds: 180);

  /// 开关、单选、复选与选项卡切换时长。
  static const control = Duration(milliseconds: 180);

  /// 桌面悬停高亮与按钮反馈时长。
  static const hover = Duration(milliseconds: 100);

  /// 新消息入场与快捷横幅显隐时长。
  static const messageEntry = Duration(milliseconds: 200);

  /// 遵循「减弱动画」无障碍与设置项，关闭动画时直接返回 0。
  static Duration of(BuildContext context, Duration base) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : base;

  /// 生成 Telegram 风格居中弹层缩放淡入过渡（0.94 -> 1.0）。
  static Widget boxTransition(
    Animation<double> animation,
    Widget child, {
    bool desktop = true,
  }) {
    final curve = CurvedAnimation(
      parent: animation,
      curve: desktop ? desktopEaseOut : easeOutQuint,
      reverseCurve: easeIn,
    );
    return FadeTransition(
      opacity: curve,
      child: ScaleTransition(
        scale: Tween<double>(begin: 0.94, end: 1.0).animate(curve),
        child: child,
      ),
    );
  }
}

/// Telegram 风格水平方向感知切页容器：前进从右滑入，返回从左滑入，并带柔和淡入。
class TgSlideSwitcher extends StatelessWidget {
  const TgSlideSwitcher({
    required this.child,
    this.forward = true,
    this.duration = TgMotion.desktopPage,
    super.key,
  });

  final Widget child;
  final bool forward;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final effective = TgMotion.of(context, duration);
    if (effective == Duration.zero) return child;
    final dir = Directionality.of(context) == TextDirection.rtl ? -1.0 : 1.0;
    final incomingKey = child.key;
    final enterOffset = Offset((forward ? 0.16 : -0.16) * dir, 0);
    final exitOffset = Offset((forward ? -0.12 : 0.12) * dir, 0);
    return AnimatedSwitcher(
      duration: effective,
      reverseDuration: effective,
      switchInCurve: TgMotion.desktopEaseOut,
      switchOutCurve: TgMotion.easeIn,
      transitionBuilder: (item, animation) {
        final isIncoming = item.key == incomingKey;
        final begin = isIncoming ? enterOffset : exitOffset;
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: begin,
              end: Offset.zero,
            ).animate(animation),
            child: item,
          ),
        );
      },
      child: child,
    );
  }
}

/// 桌面右侧栏等面板的平滑展开/收起容器（对照 Telegram Desktop 180ms 圆弧减速滑入）。
class TgAnimatedSidebar extends StatelessWidget {
  const TgAnimatedSidebar({
    required this.visible,
    required this.width,
    required this.child,
    super.key,
  });

  final bool visible;
  final double width;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = TgMotion.of(context, TgMotion.sidebar);
    return ClipRect(
      child: AnimatedContainer(
        duration: duration,
        curve: TgMotion.desktopEaseOut,
        width: visible ? width : 0,
        child: OverflowBox(
          alignment: AlignmentDirectional.centerStart,
          minWidth: width,
          maxWidth: width,
          child: AnimatedOpacity(
            duration: duration,
            curve: TgMotion.desktopEaseOut,
            opacity: visible ? 1.0 : 0.0,
            child: IgnorePointer(ignoring: !visible, child: child),
          ),
        ),
      ),
    );
  }
}
