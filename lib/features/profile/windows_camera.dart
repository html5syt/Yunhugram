import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/theme/theme.dart';
import 'qr_image_reader.dart';

const _cameraChannel = MethodChannel('yunhugram/camera');

typedef WindowsCameraSession = ({
  int textureId,
  int width,
  int height,
  int deviceCount,
});

/// Windows 本机摄像头通道封装（Media Foundation 实时采集与单帧拍照）。
class WindowsCameraService {
  WindowsCameraService._();

  static Future<WindowsCameraSession?> start({int deviceIndex = 0}) async {
    if (!Platform.isWindows) return null;
    try {
      final raw = await _cameraChannel.invokeMapMethod<String, dynamic>(
        'start',
        {'deviceIndex': deviceIndex},
      );
      if (raw == null || raw['ok'] != true) return null;
      final id = (raw['textureId'] as num?)?.toInt() ?? -1;
      if (id < 0) return null;
      return (
        textureId: id,
        width: (raw['width'] as num?)?.toInt() ?? 640,
        height: (raw['height'] as num?)?.toInt() ?? 480,
        deviceCount: (raw['deviceCount'] as num?)?.toInt() ?? 1,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<({int width, int height, Uint8List rgba})?>
  captureFrame() async {
    if (!Platform.isWindows) return null;
    try {
      final raw = await _cameraChannel.invokeMapMethod<String, dynamic>(
        'captureFrame',
      );
      if (raw == null) return null;
      final w = (raw['width'] as num?)?.toInt() ?? 0;
      final h = (raw['height'] as num?)?.toInt() ?? 0;
      final bytes = raw['rgba'];
      if (w <= 0 || h <= 0 || bytes is! Uint8List) return null;
      return (width: w, height: h, rgba: bytes);
    } catch (_) {
      return null;
    }
  }

  /// 将当前摄像头最新画面保存为临时 PNG 照片文件，供快捷拍照发送使用。
  static Future<String?> capturePhotoFile() async {
    final frame = await captureFrame();
    if (frame == null) return null;
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      frame.rgba,
      frame.width,
      frame.height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    final image = await completer.future;
    try {
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      if (png == null) return null;
      final dir = await getTemporaryDirectory();
      final file = File(
        '${dir.path}${Platform.pathSeparator}'
        'yunhugram_cam_${DateTime.now().microsecondsSinceEpoch}.png',
      );
      await file.writeAsBytes(png.buffer.asUint8List(), flush: true);
      return file.path;
    } finally {
      image.dispose();
    }
  }

  static Future<void> stop() async {
    if (!Platform.isWindows) return;
    try {
      await _cameraChannel.invokeMethod<void>('stop');
    } catch (_) {}
  }
}

/// Windows 实时摄像头二维码扫描视图，界面与 Telegram `CameraScanActivity` 保持一致。
class WindowsScanCamera extends StatefulWidget {
  const WindowsScanCamera({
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
  State<WindowsScanCamera> createState() => _WindowsScanCameraState();
}

class _WindowsScanCameraState extends State<WindowsScanCamera> {
  WindowsCameraSession? _session;
  int _deviceIndex = 0;
  bool _starting = true;
  bool _scanningFrame = false;
  Timer? _scanTimer;

  @override
  void initState() {
    super.initState();
    unawaited(_openCamera(0));
  }

  @override
  void dispose() {
    _scanTimer?.cancel();
    unawaited(WindowsCameraService.stop());
    super.dispose();
  }

  Future<void> _openCamera(int index) async {
    _scanTimer?.cancel();
    if (mounted) setState(() => _starting = true);
    final session = await WindowsCameraService.start(deviceIndex: index);
    if (!mounted) {
      if (session != null) unawaited(WindowsCameraService.stop());
      return;
    }
    setState(() {
      _session = session;
      _deviceIndex = index;
      _starting = false;
    });
    if (session != null) {
      _scanTimer = Timer.periodic(
        const Duration(milliseconds: 380),
        (_) => unawaited(_scanOnce()),
      );
    }
  }

  Future<void> _scanOnce() async {
    if (!mounted || !widget.active || _scanningFrame || _session == null) {
      return;
    }
    _scanningFrame = true;
    try {
      final frame = await WindowsCameraService.captureFrame();
      if (frame == null || !mounted || !widget.active) return;
      final code = await decodeQrFromRgba(frame.width, frame.height, frame.rgba);
      if (code != null && code.isNotEmpty && mounted && widget.active) {
        widget.onDetect(code);
      }
    } finally {
      _scanningFrame = false;
    }
  }

  void _switchCamera() {
    final count = _session?.deviceCount ?? 0;
    if (count < 2 || _starting) return;
    unawaited(_openCamera((_deviceIndex + 1) % count));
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
      final session = _session;
      return Stack(
        fit: StackFit.expand,
        children: [
          const ColoredBox(color: Color(0xff000000)),
          if (session != null)
            ClipRect(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: session.width.toDouble(),
                  height: session.height.toDouble(),
                  child: Texture(textureId: session.textureId),
                ),
              ),
            )
          else if (!_starting)
            Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  widget.strings('scanCameraUnavailable'),
                  style: Tg.text(15, color: const Color(0xccffffff)),
                  textAlign: TextAlign.center,
                ),
              ),
            ),
          IgnorePointer(child: CustomPaint(painter: TgScanFrameMask(frame))),
          Positioned(
            top: (frame.bottom + 48).clamp(
              0.0,
              math.max(0.0, size.height - 96),
            ),
            left: 0,
            right: 0,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TgScanCircleButton(
                  icon: 'qr_gallery',
                  label: widget.strings('scanFromImage'),
                  onTap: widget.onPick,
                ),
                if (session != null && session.deviceCount > 1) ...[
                  const SizedBox(width: 56),
                  TgScanCircleButton(
                    icon: 'msg_video',
                    label: widget.strings('scanSwitchCamera'),
                    onTap: _switchCamera,
                  ),
                ],
              ],
            ),
          ),
        ],
      );
    },
  );
}

/// 复用 Telegram `CameraScanActivity.java` 扫码圆钮（60dp 直径、半透明白底）。
class TgScanCircleButton extends StatelessWidget {
  const TgScanCircleButton({
    required this.icon,
    required this.label,
    this.onTap,
    this.selected = false,
    super.key,
  });

  final String icon;
  final String label;
  final VoidCallback? onTap;
  final bool selected;

  @override
  Widget build(BuildContext context) => TgButton(
    label: label,
    radius: 30,
    padding: EdgeInsets.zero,
    highlightColor: const Color(0x44ffffff),
    onPressed: onTap,
    child: DecoratedBox(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: selected ? const Color(0xffffffff) : const Color(0x33ffffff),
      ),
      child: SizedBox.square(
        dimension: 60,
        child: Center(
          child: TgIcon(
            icon,
            size: 28,
            color: selected
                ? const Color(0xff000000)
                : const Color(0xffffffff),
          ),
        ),
      ),
    ),
  );
}

/// 复用 Telegram `CameraScanActivity.java` 半透明暗罩与四角白色圆角取景框。
class TgScanFrameMask extends CustomPainter {
  const TgScanFrameMask(this.frame);
  final Rect frame;

  @override
  void paint(Canvas canvas, Size size) {
    final cutout = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(RRect.fromRectAndRadius(frame, const Radius.circular(8)));
    canvas.drawPath(cutout, Paint()..color = const Color(0x7f000000));

    final stroke = Paint()
      ..color = const Color(0xffffffff)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    const arm = 22.0;
    const r = 8.0;
    final corners = [
      Path()
        ..moveTo(frame.left, frame.top + arm)
        ..lineTo(frame.left, frame.top + r)
        ..arcToPoint(Offset(frame.left + r, frame.top), radius: const Radius.circular(r))
        ..lineTo(frame.left + arm, frame.top),
      Path()
        ..moveTo(frame.right - arm, frame.top)
        ..lineTo(frame.right - r, frame.top)
        ..arcToPoint(Offset(frame.right, frame.top + r), radius: const Radius.circular(r))
        ..lineTo(frame.right, frame.top + arm),
      Path()
        ..moveTo(frame.right, frame.bottom - arm)
        ..lineTo(frame.right, frame.bottom - r)
        ..arcToPoint(Offset(frame.right - r, frame.bottom), radius: const Radius.circular(r))
        ..lineTo(frame.right - arm, frame.bottom),
      Path()
        ..moveTo(frame.left + arm, frame.bottom)
        ..lineTo(frame.left + r, frame.bottom)
        ..arcToPoint(Offset(frame.left, frame.bottom - r), radius: const Radius.circular(r))
        ..lineTo(frame.left, frame.bottom - arm),
    ];
    for (final p in corners) {
      canvas.drawPath(p, stroke);
    }
  }

  @override
  bool shouldRepaint(TgScanFrameMask oldDelegate) => oldDelegate.frame != frame;
}
