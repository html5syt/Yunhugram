import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import '../../ui/theme/theme.dart';
import 'chats.dart';
import 'mobile_tabs.dart';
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
    this.motion,
    super.key,
  });

  final double position, inset;
  final ValueListenable<HomeTabFrame>? motion;

  @override
  Widget build(BuildContext context) {
    final colors = TgTheme.of(context);
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      height: HomeNavigation.clearance + inset,
      child: CustomPaint(
        key: const ValueKey('home_bottom_fade'),
        painter: _BottomFadePainter(
          position,
          inset,
          motion,
          chatsSurface(context, colors),
          colors.groupedSurface,
        ),
      ),
    );
  }
}

class _BottomFadePainter extends CustomPainter {
  _BottomFadePainter(
    this.position,
    this.inset,
    this.motion,
    this.chats,
    this.grouped,
  ) : super(repaint: motion);

  final double position, inset;
  final ValueListenable<HomeTabFrame>? motion;
  final Color chats, grouped;
  final Paint _paint = Paint();
  (Color, double)? _gradient;

  @override
  void paint(Canvas canvas, Size size) {
    final page = motion?.value.position ?? position;
    final profile = 1 - (homeTabs.length - 1 - page).abs().clamp(0.0, 1.0);
    final systemBar = ((inset - _navigationThreshold) / _navigationFadeRange)
        .clamp(0.0, 1.0);
    final opacity = 1 - profile * (1 - systemBar);
    if (opacity == 0) return;
    final color = Color.lerp(grouped, chats, 1 - page.abs().clamp(0.0, 1.0))!;
    if (_gradient != (color, opacity)) {
      _gradient = (color, opacity);
      _paint.shader = ui.Gradient.linear(
        Offset.zero,
        const Offset(0, _fadeHeight),
        [
          for (final alpha in const [0, 0x60, 0xb0, 0xe8])
            color.withAlpha(((alpha * 255 ~/ 285) * opacity).round()),
        ],
        const [0, 1 / 3, 2 / 3, 1],
      );
    }
    final top = profile * _profileShift;
    canvas.save();
    canvas.translate(0, top);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height - top), _paint);
    canvas.restore();
  }

  @override
  bool hitTest(Offset position) => false;

  @override
  bool shouldRepaint(_BottomFadePainter oldDelegate) =>
      position != oldDelegate.position ||
      inset != oldDelegate.inset ||
      motion != oldDelegate.motion ||
      chats != oldDelegate.chats ||
      grouped != oldDelegate.grouped;
}
