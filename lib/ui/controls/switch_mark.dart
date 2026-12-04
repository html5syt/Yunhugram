import 'package:flutter/widgets.dart';

import '../theme/theme.dart';

/// Telegram 开关的轨道和滑钮；外层操作行负责交互。
class TgSwitchMark extends StatelessWidget {
  const TgSwitchMark({required this.checked, super.key});

  final bool checked;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: checked ? 1 : 0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 200),
      curve: Curves.easeInOut,
      builder: (_, progress, _) => CustomPaint(
        size: const Size(37, 20),
        painter: _SwitchPainter(
          progress,
          Color.lerp(palette.secondaryText, palette.accentText, progress)!,
          palette.surface,
          Directionality.of(context),
        ),
      ),
    );
  }
}

class _SwitchPainter extends CustomPainter {
  const _SwitchPainter(this.progress, this.track, this.thumb, this.direction);

  final double progress;
  final Color track, thumb;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    final t = direction == TextDirection.ltr ? progress : 1 - progress;
    final center = Offset(10 + 17 * t, size.height / 2);
    final paint = Paint()..color = track;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: size.center(Offset.zero),
          width: 31,
          height: 14,
        ),
        const Radius.circular(7),
      ),
      paint,
    );
    canvas.drawCircle(center, 10, paint);
    canvas.drawCircle(center, 8, paint..color = thumb);
  }

  @override
  bool shouldRepaint(_SwitchPainter old) =>
      old.progress != progress ||
      old.track != track ||
      old.thumb != thumb ||
      old.direction != direction;
}
