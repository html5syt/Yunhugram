import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../painting/desktop_text.dart';
import '../theme/theme.dart';

/// 接收原生桌面窗口拖放事件，向当前活跃的聊天页广播文件悬停数量与松手路径列表。
class DesktopFileDrop {
  DesktopFileDrop._();
  static final instance = DesktopFileDrop._();

  final ValueNotifier<int> hoveringCount = ValueNotifier<int>(0);
  final StreamController<List<String>> _dropped =
      StreamController<List<String>>.broadcast();

  Stream<List<String>> get onDropped => _dropped.stream;

  void handleDragEnter(int count) {
    hoveringCount.value = count > 0 ? count : 1;
  }

  void handleDragLeave() {
    hoveringCount.value = 0;
  }

  void handleDropped(List<String> paths) {
    hoveringCount.value = 0;
    if (paths.isNotEmpty) {
      _dropped.add(List<String>.unmodifiable(paths));
    }
  }
}

/// 仿照 Telegram Desktop 在聊天区上方展示半透明虚线框拖放发送提示层。
class DesktopFileDropOverlay extends StatelessWidget {
  const DesktopFileDropOverlay({
    required this.title,
    required this.subtitle,
    super.key,
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final dark = palette.brightness == Brightness.dark;
    final cardColor = dark
        ? palette.surface.withValues(alpha: 0.94)
        : palette.surface.withValues(alpha: 0.96);
    return IgnorePointer(
      child: ColoredBox(
        color: dark ? const Color(0x88000000) : const Color(0x55000000),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: CustomPaint(
            painter: _DashedDropBorderPainter(
              color: palette.accentText.withValues(alpha: 0.85),
              fill: cardColor,
              radius: 14,
            ),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: palette.accentText.withValues(alpha: 0.14),
                        shape: BoxShape.circle,
                      ),
                      child: SizedBox(
                        width: 64,
                        height: 64,
                        child: Center(
                          child: TgIcon(
                            'msg_input_attach2',
                            size: 30,
                            color: palette.accentText,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      title,
                      textAlign: TextAlign.center,
                      style: tgDesktopText(
                        17,
                        palette.primaryText,
                        semibold: true,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      subtitle,
                      textAlign: TextAlign.center,
                      style: tgDesktopText(13, palette.secondaryText),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DashedDropBorderPainter extends CustomPainter {
  const _DashedDropBorderPainter({
    required this.color,
    required this.fill,
    required this.radius,
  });

  final Color color;
  final Color fill;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rr = RRect.fromRectAndRadius(rect, Radius.circular(radius));
    canvas.drawRRect(
      rr,
      Paint()
        ..isAntiAlias = true
        ..color = fill,
    );
    final path = Path()..addRRect(rr.deflate(6));
    final stroke = Paint()
      ..isAntiAlias = true
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    const dash = 8.0;
    const gap = 6.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + dash, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), stroke);
        distance += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedDropBorderPainter old) =>
      old.color != color || old.fill != fill || old.radius != radius;
}
