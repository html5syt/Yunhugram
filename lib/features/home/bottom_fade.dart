import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../ui/theme.dart';
import 'chats.dart';
import 'navigation.dart';

const _fadeHeight = 60.0;
const _profileShift = 48.0;
const _navigationThreshold = 32.0;
const _navigationFadeRange = 16.0;

/// 按 `MainTabsActivity` 的页位置绘制底边渐隐，不挡住列表操作。
class HomeBottomFade extends StatelessWidget {
  const HomeBottomFade({
    required this.position,
    required this.inset,
    super.key,
  });

  final double position;
  final double inset;

  @override
  Widget build(BuildContext context) {
    final profileIndex = homeTabs.length - 1;
    final profile = 1 - (profileIndex - position).abs().clamp(0.0, 1.0);
    final chats = 1 - position.abs().clamp(0.0, 1.0);
    final systemBar = ((inset - _navigationThreshold) / _navigationFadeRange)
        .clamp(0.0, 1.0);
    final opacity = 1 - profile * (1 - systemBar);
    if (opacity == 0) {
      return const Positioned(bottom: 0, child: SizedBox.shrink());
    }

    final colors = TgTheme.of(context);
    final contacts = (1 - (position - 1).abs()).clamp(0.0, 1.0);
    // 其余占位页仍沿用浅色外壳底色。
    final background = Color.lerp(Tg.windowGray, chatsSurface(colors), chats)!;
    final fadeColor = Color.lerp(background, colors.groupedSurface, contacts)!;

    // 资料页向下移。只缩短画布，渐变的色标仍在顶部 60dp 内。
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      height: HomeNavigation.clearance + inset - profile * _profileShift,
      child: CustomPaint(
        key: const ValueKey('home_bottom_fade'),
        painter: _BottomFadePainter(fadeColor, opacity),
      ),
    );
  }
}

class _BottomFadePainter extends CustomPainter {
  _BottomFadePainter(this.color, this.opacity);

  final Color color;
  final double opacity;

  // 原版的四个色标等距分布，超过渐变高度后保持末色。
  late final Paint _paint = Paint()
    ..shader = ui.Gradient.linear(
      Offset.zero,
      const Offset(0, _fadeHeight),
      [
        for (final alpha in const [0, 0x60, 0xb0, 0xe8])
          color.withAlpha(((alpha * 255 ~/ 285) * opacity).round()),
      ],
      const [0, 1 / 3, 2 / 3, 1],
    );

  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawRect(Offset.zero & size, _paint);

  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_BottomFadePainter oldDelegate) =>
      color != oldDelegate.color || opacity != oldDelegate.opacity;
}
