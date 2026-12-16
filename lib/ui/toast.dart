import 'dart:async';

import 'package:flutter/widgets.dart';

import 'platform.dart';
import 'theme/theme.dart';

OverlayEntry? _activeToast;
Timer? _activeToastTimer;

/// 复刻 Telegram 非打断性底部悬浮提示（Desktop `Ui::Toast` / Android `Bulletin`）：
/// 不抢夺焦点、不遮挡操作，淡入上浮并在指定时间后自动消失。
void showTgToast(
  BuildContext context,
  String message, {
  Duration duration = const Duration(milliseconds: 2200),
  bool error = false,
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null || message.isEmpty) return;
  _activeToastTimer?.cancel();
  _activeToast?.remove();
  _activeToast = null;

  final desktop = tgIsDesktopLayout(context);
  final reduced = MediaQuery.disableAnimationsOf(context);
  final controller = ValueNotifier<bool>(true);

  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => _TgToastLayer(
      message: message,
      desktop: desktop,
      error: error,
      reduced: reduced,
      visible: controller,
      onHidden: () {
        if (_activeToast == entry) _activeToast = null;
        if (entry.mounted) entry.remove();
        scheduleMicrotask(controller.dispose);
      },
    ),
  );
  _activeToast = entry;
  overlay.insert(entry);
  _activeToastTimer = Timer(duration, () {
    if (entry.mounted) {
      controller.value = false;
    } else {
      controller.dispose();
    }
  });
}

class _TgToastLayer extends StatefulWidget {
  const _TgToastLayer({
    required this.message,
    required this.desktop,
    required this.error,
    required this.reduced,
    required this.visible,
    required this.onHidden,
  });

  final String message;
  final bool desktop;
  final bool error;
  final bool reduced;
  final ValueNotifier<bool> visible;
  final VoidCallback onHidden;

  @override
  State<_TgToastLayer> createState() => _TgToastLayerState();
}

class _TgToastLayerState extends State<_TgToastLayer>
    with SingleTickerProviderStateMixin {
  late final _anim = AnimationController(
    vsync: this,
    duration: widget.reduced
        ? Duration.zero
        : const Duration(milliseconds: 180),
    reverseDuration: widget.reduced
        ? Duration.zero
        : const Duration(milliseconds: 160),
  );

  @override
  void initState() {
    super.initState();
    widget.visible.addListener(_onVisibilityChanged);
    _anim.addStatusListener((status) {
      if (status == AnimationStatus.dismissed) {
        widget.onHidden();
      }
    });
    _anim.forward();
  }

  void _onVisibilityChanged() {
    if (!widget.visible.value && mounted) {
      _anim.reverse();
    }
  }

  @override
  void dispose() {
    widget.visible.removeListener(_onVisibilityChanged);
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
    final bottom = (widget.desktop ? 28.0 : 72.0) + bottomInset;
    return Positioned(
      left: 20,
      right: 20,
      bottom: bottom,
      child: IgnorePointer(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: AnimatedBuilder(
            animation: _anim,
            builder: (_, child) {
              final t = Curves.easeOutCubic.transform(_anim.value);
              return Opacity(
                opacity: t.clamp(0.0, 1.0),
                child: Transform.translate(
                  offset: Offset(0, 10 * (1 - t)),
                  child: child,
                ),
              );
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 380),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xe820242a),
                  borderRadius: BorderRadius.circular(12),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x40000000),
                      blurRadius: 16,
                      offset: Offset(0, 4),
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 11,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      CustomPaint(
                        size: const Size.square(18),
                        painter: _ToastBadgePainter(error: widget.error),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          widget.message,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Tg.text(
                            13.5,
                            color: const Color(0xffffffff),
                            weight: FontWeight.w500,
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
      ),
    );
  }
}

class _ToastBadgePainter extends CustomPainter {
  const _ToastBadgePainter({required this.error});

  final bool error;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final fill = Paint()
      ..isAntiAlias = true
      ..color = error ? const Color(0xffe55353) : const Color(0xff38b068);
    canvas.drawCircle(c, size.shortestSide * 0.48, fill);

    final stroke = Paint()
      ..isAntiAlias = true
      ..color = const Color(0xffffffff)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.9
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (error) {
      canvas.drawLine(Offset(c.dx, c.dy - 4.2), Offset(c.dx, c.dy + 1.0), stroke);
      canvas.drawCircle(
        Offset(c.dx, c.dy + 3.8),
        0.9,
        Paint()..color = const Color(0xffffffff),
      );
    } else {
      final path = Path()
        ..moveTo(c.dx - 4.0, c.dy + 0.2)
        ..lineTo(c.dx - 1.2, c.dy + 3.1)
        ..lineTo(c.dx + 4.2, c.dy - 2.9);
      canvas.drawPath(path, stroke);
    }
  }

  @override
  bool shouldRepaint(_ToastBadgePainter old) => old.error != error;
}
