import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../../profile/windows_camera.dart';

/// 参照 Telegram Android `ChatAttachAlertPhotoLayout` 左上角 1x2 实景相机格：
/// 展示实时摄像头画面，右上角悬浮白色相机图标，点击直接拍照并返回照片路径。
class AttachCameraTile extends StatefulWidget {
  const AttachCameraTile({
    required this.strings,
    required this.onPhotoCaptured,
    required this.onFallbackPick,
    super.key,
  });

  final Strings strings;
  final ValueChanged<String> onPhotoCaptured;
  final VoidCallback onFallbackPick;

  @override
  State<AttachCameraTile> createState() => _AttachCameraTileState();
}

class _AttachCameraTileState extends State<AttachCameraTile> {
  WindowsCameraSession? _winCamera;
  bool _capturing = false;
  bool _previewScheduled = false;
  Timer? _previewDelay;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!Platform.isWindows || _previewScheduled) return;
    _previewScheduled = true;
    final routeAnim = ModalRoute.of(context)?.animation;
    if (routeAnim != null && routeAnim.status != AnimationStatus.completed) {
      void onStatus(AnimationStatus status) {
        if (status == AnimationStatus.completed) {
          routeAnim.removeStatusListener(onStatus);
          if (mounted) unawaited(_startWindowsPreview());
        }
      }
      routeAnim.addStatusListener(onStatus);
      // 防止测试环境或特殊路由未触发完成事件。
      _previewDelay = Timer(const Duration(milliseconds: 320), () {
        routeAnim.removeStatusListener(onStatus);
        if (mounted && _winCamera == null) unawaited(_startWindowsPreview());
      });
    } else {
      _previewDelay = Timer(const Duration(milliseconds: 120), () {
        if (mounted && _winCamera == null) unawaited(_startWindowsPreview());
      });
    }
  }

  Future<void> _startWindowsPreview() async {
    final session = await WindowsCameraService.start(deviceIndex: 0);
    if (!mounted) {
      if (session != null) unawaited(WindowsCameraService.stop());
      return;
    }
    setState(() => _winCamera = session);
  }

  @override
  void dispose() {
    _previewDelay?.cancel();
    if (_winCamera != null) {
      unawaited(WindowsCameraService.stop());
    }
    super.dispose();
  }

  Future<void> _handleTap() async {
    if (_capturing) return;
    if (_winCamera != null) {
      setState(() => _capturing = true);
      try {
        final path = await WindowsCameraService.capturePhotoFile();
        if (!mounted) return;
        if (path != null && path.isNotEmpty) {
          widget.onPhotoCaptured(path);
          return;
        }
      } finally {
        if (mounted) setState(() => _capturing = false);
      }
    }
    widget.onFallbackPick();
  }

  @override
  Widget build(BuildContext context) {
    final dark = TgTheme.of(context).brightness == Brightness.dark;
    final cam = _winCamera;
    return Semantics(
      button: true,
      label: widget.strings('attachTakePhoto'),
      child: GestureDetector(
        onTap: _handleTap,
        child: ClipRRect(
          borderRadius: const BorderRadius.only(topLeft: Radius.circular(14)),
          child: Stack(
            fit: StackFit.expand,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: dark
                        ? const [Color(0xff3e2920), Color(0xff20262f)]
                        : const [Color(0xff5a6676), Color(0xff323b46)],
                  ),
                ),
              ),
              if (cam != null)
                ClipRect(
                  child: FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: cam.width.toDouble(),
                      height: cam.height.toDouble(),
                      child: Texture(textureId: cam.textureId),
                    ),
                  ),
                ),
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color(0x44000000),
                      Color(0x00000000),
                      Color(0x44000000),
                    ],
                  ),
                ),
              ),
              if (_capturing)
                const Center(child: TgProgress(color: Color(0xffffffff)))
              else
                const PositionedDirectional(
                  top: 10,
                  end: 10,
                  child: _CameraGlyph(),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CameraGlyph extends StatelessWidget {
  const _CameraGlyph();

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 24,
    height: 20,
    child: CustomPaint(painter: _CameraGlyphPainter()),
  );
}

class _CameraGlyphPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()
      ..color = const Color(0xffffffff)
      ..isAntiAlias = true;
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 4, size.width, size.height - 4),
      const Radius.circular(4),
    );
    canvas.drawRRect(body, fill);
    final bump = RRect.fromRectAndCorners(
      Rect.fromLTWH(size.width * 0.28, 0.5, size.width * 0.44, 5),
      topLeft: const Radius.circular(3),
      topRight: const Radius.circular(3),
    );
    canvas.drawRRect(bump, fill);
    canvas.drawCircle(
      Offset(size.width * 0.5, size.height * 0.58),
      4.5,
      Paint()
        ..color = const Color(0xcc1a1f26)
        ..isAntiAlias = true,
    );
    canvas.drawCircle(
      Offset(size.width * 0.5, size.height * 0.58),
      2.4,
      fill,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
