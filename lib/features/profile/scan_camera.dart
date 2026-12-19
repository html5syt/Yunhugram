import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../core/notifications.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/theme/theme.dart';

/// 摄像头只在扫码页可用且应用处于前台时运行。
class ShareScanCamera extends StatefulWidget {
  const ShareScanCamera({
    required this.active,
    required this.strings,
    required this.onDetect,
    required this.onPick,
    super.key,
  });

  final bool active;
  final Strings strings;
  final ValueChanged<String> onDetect;
  final VoidCallback? onPick;

  @override
  State<ShareScanCamera> createState() => _ShareScanCameraState();
}

class _ShareScanCameraState extends State<ShareScanCamera> {
  final _camera = MobileScannerController(
    autoStart: false,
    formats: const [BarcodeFormat.qrCode],
  );
  late final AppLifecycleListener _lifecycle;
  Future<void> _pending = Future.value();
  bool _closed = false;
  bool _permissionDenied = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _sync());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _sync();
    });
  }

  @override
  void didUpdateWidget(covariant ShareScanCamera oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) _sync();
  }

  void _sync() {
    // 等待权限窗口或上一条命令结束，避免同时启动和关闭相机。
    _pending = _pending
        .then((_) async {
          if (_closed) return;
          final state = WidgetsBinding.instance.lifecycleState;
          if (widget.active &&
              (state == null || state == AppLifecycleState.resumed)) {
            if (!_camera.value.isRunning && _camera.value.error == null) {
              final granted = await NotificationService.instance
                  .requestRuntimePermission('camera');
              if (_closed) return;
              if (!granted) {
                if (mounted) setState(() => _permissionDenied = true);
                return;
              }
              if (mounted && _permissionDenied) {
                setState(() => _permissionDenied = false);
              }
              await _camera.start();
            }
          } else if (_camera.value.isRunning) {
            await _camera.stop();
          }
        })
        .onError<Exception>((_, _) {});
  }

  @override
  void dispose() {
    _closed = true;
    _lifecycle.dispose();
    unawaited(
      _pending.whenComplete(_camera.dispose).onError<Exception>((_, _) {}),
    );
    super.dispose();
  }

  Future<void> _toggleTorch() async {
    try {
      await _camera.toggleTorch();
    } on Exception {
      // 相机可能已进入后台。
    }
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limits) {
      final size = limits.biggest;
      final side = math.min(size.width, size.height) / 1.5;
      final frame = Rect.fromCenter(
        center: size.center(Offset.zero),
        width: side,
        height: side,
      );
      return Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _camera,
            scanWindow: frame,
            placeholderBuilder: (_) => _permissionDenied
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.strings('scanPermission'),
                            style: Tg.text(16, color: const Color(0xffffffff)),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          TgTextButton(
                            widget.strings('galleryManageAccess'),
                            onPressed:
                                NotificationService.instance.openAppSettings,
                          ),
                        ],
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
            errorBuilder: (context, error) {
              final denied =
                  _permissionDenied ||
                  error.errorCode == MobileScannerErrorCode.permissionDenied;
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.strings(
                          denied ? 'scanPermission' : 'scanCameraUnavailable',
                        ),
                        style: Tg.text(16, color: const Color(0xffffffff)),
                        textAlign: TextAlign.center,
                      ),
                      if (denied) ...[
                        const SizedBox(height: 16),
                        TgTextButton(
                          widget.strings('galleryManageAccess'),
                          onPressed: NotificationService.instance.openAppSettings,
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
            onDetect: (capture) {
              if (!widget.active) return;
              for (final barcode in capture.barcodes) {
                if (barcode.rawValue case final String value
                    when value.isNotEmpty) {
                  widget.onDetect(value);
                  break;
                }
              }
            },
          ),
          ValueListenableBuilder(
            valueListenable: _camera,
            builder: (context, state, _) {
              final lit = state.torchState == TorchState.on;
              final hasTorch = lit || state.torchState == TorchState.off;
              return Stack(
                fit: StackFit.expand,
                children: [
                  if (state.isRunning)
                    IgnorePointer(
                      child: CustomPaint(painter: _ScanMask(frame)),
                    ),
                  Positioned(
                    top: (frame.bottom + 80).clamp(
                      0.0,
                      math.max(0.0, size.height - 72),
                    ),
                    left: 0,
                    right: 0,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _ScanButton(
                          icon: 'qr_gallery',
                          label: widget.strings('scanFromImage'),
                          onTap: widget.onPick,
                        ),
                        if (state.isRunning && hasTorch) ...[
                          const SizedBox(width: 70),
                          _ScanButton(
                            icon: 'qr_flashlight',
                            label: widget.strings(
                              lit ? 'scanTorchOff' : 'scanTorchOn',
                            ),
                            selected: lit,
                            onTap: widget.active ? _toggleTorch : null,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      );
    },
  );
}

/// 相册和闪光灯复用 Telegram 原版相机圆钮尺寸。
class _ScanButton extends StatelessWidget {
  const _ScanButton({
    required this.icon,
    required this.label,
    this.onTap,
    this.selected = false,
  });
  final String icon, label;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) => TgButton(
    label: label,
    padding: EdgeInsets.zero,
    highlightColor: const Color(0x44ffffff),
    onPressed: onTap,
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? const Color(0x44ffffff) : const Color(0x22ffffff),
        shape: BoxShape.circle,
      ),
      child: SizedBox.square(
        dimension: 60,
        child: Center(
          child: TgIcon(icon, color: const Color(0xffffffff), size: 28),
        ),
      ),
    ),
  );
}

/// 用一层遮罩绘制 Telegram 的 4dp 白色边角；不随相机画面刷新。
class _ScanMask extends CustomPainter {
  _ScanMask(this.frame);
  final Rect frame;

  @override
  void paint(Canvas canvas, Size size) {
    final shade = Path()..fillType = PathFillType.evenOdd;
    shade
      ..addRect(Offset.zero & size)
      ..addRect(frame);
    canvas.drawPath(shade, Paint()..color = const Color(0x80000000));
    final corner = Path()
      ..moveTo(2, 20)
      ..lineTo(2, 7)
      ..quadraticBezierTo(2, 2, 7, 2)
      ..lineTo(20, 2);
    final ink = Paint()
      ..color = const Color(0xffffffff)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    for (final (origin, x, y) in [
      (frame.topLeft, 1.0, 1.0),
      (frame.topRight, -1.0, 1.0),
      (frame.bottomLeft, 1.0, -1.0),
      (frame.bottomRight, -1.0, -1.0),
    ]) {
      canvas.save();
      canvas.translate(origin.dx, origin.dy);
      canvas.scale(x, y);
      canvas.drawPath(corner, ink);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_ScanMask oldDelegate) => frame != oldDelegate.frame;
}
