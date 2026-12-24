import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/controls/menu.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../../profile/windows_camera.dart';
import 'mobile_camera.dart';

typedef _CameraPreview = ({int textureId, int width, int height});

/// 参照 Telegram Android `ChatAttachAlertPhotoLayout` 与 iOS 附件面板左上角 1x2 实景相机格：
/// 展示实时摄像头画面，右上角悬浮白色相机图标，点击直接拍照并返回照片路径。
class AttachCameraTile extends StatefulWidget {
  const AttachCameraTile({
    required this.strings,
    required this.onPhotoCaptured,
    required this.onFallbackPick,
    this.onMediaCaptured,
    super.key,
  });

  final Strings strings;
  final ValueChanged<String> onPhotoCaptured;
  final void Function(String path, {required bool isVideo})? onMediaCaptured;
  final VoidCallback onFallbackPick;

  @override
  State<AttachCameraTile> createState() => _AttachCameraTileState();
}

class _AttachCameraTileState extends State<AttachCameraTile> {
  _CameraPreview? _preview;
  bool _capturing = false;
  bool _starting = false;
  bool _previewScheduled = false;
  Timer? _previewDelay;

  bool get _supportsLivePreview =>
      Platform.isWindows || MobileCameraService.isSupported;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_supportsLivePreview || _previewScheduled) return;
    _previewScheduled = true;
    final routeAnim = ModalRoute.of(context)?.animation;
    if (routeAnim != null && routeAnim.status != AnimationStatus.completed) {
      void onStatus(AnimationStatus status) {
        if (status == AnimationStatus.completed) {
          routeAnim.removeStatusListener(onStatus);
          if (mounted) unawaited(_startPreview());
        }
      }
      routeAnim.addStatusListener(onStatus);
      // 防止测试环境或特殊路由未触发完成事件。
      _previewDelay = Timer(const Duration(milliseconds: 320), () {
        routeAnim.removeStatusListener(onStatus);
        if (mounted && _preview == null) unawaited(_startPreview());
      });
    } else {
      _previewDelay = Timer(const Duration(milliseconds: 120), () {
        if (mounted && _preview == null) unawaited(_startPreview());
      });
    }
  }

  Future<void> _startPreview() async {
    if (_starting || _preview != null) return;
    _starting = true;
    try {
      _CameraPreview? next;
      if (Platform.isWindows) {
        final session = await WindowsCameraService.start(deviceIndex: 0);
        if (session != null) {
          next = (
            textureId: session.textureId,
            width: session.width,
            height: session.height,
          );
        }
      } else if (MobileCameraService.isSupported) {
        final session = await MobileCameraService.start(deviceIndex: 0);
        if (session != null) {
          next = (
            textureId: session.textureId,
            width: session.width,
            height: session.height,
          );
        }
      }
      if (!mounted) {
        if (next != null) unawaited(_stopNative());
        return;
      }
      if (next != null) {
        setState(() => _preview = next);
      }
    } finally {
      _starting = false;
    }
  }

  Future<void> _stopNative() {
    if (Platform.isWindows) return WindowsCameraService.stop();
    if (MobileCameraService.isSupported) return MobileCameraService.stop();
    return Future.value();
  }

  @override
  void dispose() {
    _previewDelay?.cancel();
    if (_preview != null || _starting) {
      unawaited(_stopNative());
    }
    super.dispose();
  }

  Future<void> _handleLongPress() async {
    if (_capturing) return;
    if (!MobileCameraService.isSupported) {
      widget.onFallbackPick();
      return;
    }
    String? mode;
    if (Platform.isIOS) {
      mode = 'both';
    } else {
      mode = await showTgMenu(
        context,
        [
          TgMenuItem(
            'photo',
            widget.strings('cameraSystemTakePhoto'),
            'msg_camera',
          ),
          TgMenuItem(
            'video',
            widget.strings('cameraSystemRecordVideo'),
            'msg_video',
          ),
        ],
        label: widget.strings('attachTakePhoto'),
      );
    }
    if (!mounted || mode == null) return;
    setState(() {
      _capturing = true;
      _preview = null;
    });
    await _stopNative();
    try {
      final res = await MobileCameraService.openSystemCamera(mode: mode);
      if (!mounted) return;
      if (res != null && res.path.isNotEmpty) {
        if (widget.onMediaCaptured != null) {
          widget.onMediaCaptured!(res.path, isVideo: res.isVideo);
        } else if (!res.isVideo) {
          widget.onPhotoCaptured(res.path);
        }
        return;
      }
    } finally {
      if (mounted) {
        setState(() => _capturing = false);
        unawaited(_startPreview());
      }
    }
  }

  Future<void> _handleTap() async {
    if (_capturing) return;
    if (_preview == null && _supportsLivePreview) {
      await _startPreview();
      if (!mounted) return;
      if (_preview != null) return;
    }
    if (_preview != null) {
      setState(() => _capturing = true);
      try {
        final path = Platform.isWindows
            ? await WindowsCameraService.capturePhotoFile()
            : await MobileCameraService.capturePhotoFile();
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
    final cam = _preview;
    return Semantics(
      button: true,
      label: widget.strings('attachTakePhoto'),
      child: GestureDetector(
        onTap: _handleTap,
        onLongPress: _handleLongPress,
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
