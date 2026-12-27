import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../../ui/platform.dart';

/// 从已绘制的缩略图取图，不截屏，也不为转场重新解码。
typedef MediaTransitionOrigin = ({
  ui.Image image,
  Rect bounds,
  Rect clip,
  Radius radius,
  ValueChanged<bool> setHidden,
});

typedef MediaOriginReader = MediaTransitionOrigin? Function();

MediaTransitionOrigin? mediaTransitionOrigin(
  RenderBox box,
  Rect localBounds,
  ui.Image image, {
  Radius radius = Radius.zero,
  required ValueChanged<bool> setHidden,
}) {
  if (!box.attached || !box.hasSize || localBounds.isEmpty) return null;
  final bounds = MatrixUtils.transformRect(
    box.getTransformTo(null),
    localBounds,
  );
  if (!bounds.isFinite || bounds.isEmpty) return null;
  final viewport = RenderAbstractViewport.maybeOf(box);
  final clip = viewport == null
      ? bounds
      : bounds.intersect(
          MatrixUtils.transformRect(
            viewport.getTransformTo(null),
            viewport.paintBounds,
          ),
        );
  return clip.isEmpty
      ? null
      : (
          image: image,
          bounds: bounds,
          clip: clip,
          radius: radius,
          setHidden: setHidden,
        );
}

/// Android 媒体查看器从可见缩略图展开，源图不在屏幕上时淡入淡出。
/// 移动端推入前记录软键盘是否实际可见：收起时先清焦避免退出误弹键盘，打开时退出后再恢复焦点弹出。
Future<T?> pushMediaViewer<T>(
  BuildContext context, {
  required WidgetBuilder builder,
  MediaOriginReader? origin,
  Duration? transitionDuration,
}) async {
  final navigator = Navigator.of(context, rootNavigator: true);
  final theme = InheritedTheme.capture(from: context, to: navigator.context);
  final reduced = MediaQuery.disableAnimationsOf(context);
  final duration = reduced
      ? Duration.zero
      : (transitionDuration ?? const Duration(milliseconds: 200));
  final desktop = tgIsDesktopLayout(context);
  final source = reduced || desktop ? null : origin;
  final isTouchPlatform =
      defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS;
  final previousFocus = isTouchPlatform
      ? FocusManager.instance.primaryFocus
      : null;
  final rootInset =
      MediaQuery.maybeViewInsetsOf(navigator.context)?.bottom ?? 0.0;
  final viewInset = View.maybeOf(context)?.viewInsets.bottom ?? 0.0;
  final keyboardWasOpen = isTouchPlatform && (rootInset > 0.0 || viewInset > 0.0);
  if (previousFocus != null) {
    previousFocus.unfocus();
  }
  final route = PageRouteBuilder<T>(
    opaque: !desktop,
    transitionDuration: duration,
    reverseTransitionDuration: duration,
    pageBuilder: (context, _, _) => theme.wrap(builder(context)),
    transitionsBuilder: (_, animation, _, child) => source == null
        ? FadeTransition(opacity: animation, child: child)
        : _MediaTransition(animation, source, child),
  );
  try {
    final result = await navigator.push(route);
    // 选择发送时，等缩略图收回再关闭下一层相册。
    await route.completed;
    return result;
  } finally {
    if (keyboardWasOpen &&
        previousFocus != null &&
        context.mounted &&
        previousFocus.context != null &&
        previousFocus.canRequestFocus) {
      previousFocus.requestFocus();
    }
  }
}

class _MediaTransition extends StatefulWidget {
  const _MediaTransition(this.animation, this.origin, this.child);

  final Animation<double> animation;
  final MediaOriginReader origin;
  final Widget child;

  @override
  State<_MediaTransition> createState() => _MediaTransitionState();
}

class _MediaTransitionState extends State<_MediaTransition> {
  MediaTransitionOrigin? _frame;
  late final _progress = widget.animation.drive(
    CurveTween(curve: Curves.easeInOutSine),
  );
  late final _reveal = widget.animation.drive(
    CurveTween(curve: const Interval(.72, 1, curve: Curves.easeOut)),
  );

  @override
  void initState() {
    super.initState();
    widget.animation.addStatusListener(_status);
    _capture(widget.animation.status);
  }

  void _capture(AnimationStatus status) {
    final next =
        status == AnimationStatus.forward || status == AnimationStatus.reverse
        ? widget.origin()
        : null;
    _release();
    if (next == null) return;
    _frame = (
      image: next.image.clone(),
      bounds: next.bounds,
      clip: next.clip,
      radius: next.radius,
      setHidden: next.setHidden,
    );
    next.setHidden(true);
  }

  void _release() {
    final frame = _frame;
    if (frame == null) return;
    frame.setHidden(false);
    frame.image.dispose();
    _frame = null;
  }

  void _status(AnimationStatus status) => setState(() => _capture(status));

  @override
  void dispose() {
    widget.animation.removeStatusListener(_status);
    _release();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frame = _frame;
    final viewer = FadeTransition(
      key: const ValueKey('media-viewer'),
      opacity: frame == null ? widget.animation : kAlwaysCompleteAnimation,
      child: MediaViewerFlight(
        progress: frame == null ? null : _progress,
        reveal: _reveal,
        child: widget.child,
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (frame != null)
          IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _MediaFlight(
                  _progress,
                  frame,
                  MediaQuery.paddingOf(context),
                ),
              ),
            ),
          ),
        viewer,
      ],
    );
  }
}

/// 飞行图层负责黑色背景与缩略图，查看器单独渐显工具栏和清晰内容。
class MediaViewerFlight extends InheritedWidget {
  const MediaViewerFlight({
    required this.progress,
    required this.reveal,
    required super.child,
    super.key,
  });

  final Animation<double>? progress;
  final Animation<double> reveal;

  static MediaViewerFlight? maybeOf(BuildContext context) {
    final flight = context
        .dependOnInheritedWidgetOfExactType<MediaViewerFlight>();
    return flight?.progress == null ? null : flight;
  }

  @override
  bool updateShouldNotify(MediaViewerFlight oldWidget) =>
      oldWidget.progress != progress || oldWidget.reveal != reveal;
}

/// 按原图比例缩放，同时解除居中裁剪、滚动裁剪和气泡圆角。
class _MediaFlight extends CustomPainter {
  _MediaFlight(this.progress, this.frame, this.padding)
    : super(repaint: progress);

  final Animation<double> progress;
  final MediaTransitionOrigin frame;
  final EdgeInsets padding;
  final _paint = Paint()..filterQuality = FilterQuality.low;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    final screen = Offset.zero & size;
    final viewport = padding.deflateRect(screen);
    if (viewport.isEmpty) return;
    final image = frame.image;
    final pixels = Size(image.width.toDouble(), image.height.toDouble());
    final full = Alignment.center.inscribe(
      applyBoxFit(BoxFit.contain, pixels, viewport.size).destination,
      viewport,
    );
    final crop = applyBoxFit(BoxFit.cover, pixels, frame.bounds.size).source;
    final uncropped = Rect.fromCenter(
      center: frame.bounds.center,
      width: frame.bounds.width * pixels.width / crop.width,
      height: frame.bounds.height * pixels.height / crop.height,
    );
    final bounds = Rect.lerp(uncropped, full, t)!;
    final clip = Rect.lerp(frame.clip, full, t)!;
    canvas.drawRect(
      screen,
      _paint..color = Color.from(alpha: t, red: 0, green: 0, blue: 0),
    );
    canvas.save();
    canvas.clipRect(clip);
    if (frame.radius != Radius.zero) {
      canvas.clipRRect(
        RRect.fromRectAndRadius(
          Rect.lerp(frame.bounds, full, t)!,
          Radius.lerp(frame.radius, Radius.zero, t)!,
        ),
      );
    }
    canvas.drawImageRect(
      image,
      Offset.zero & pixels,
      bounds,
      _paint..color = const Color(0xffffffff),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MediaFlight old) =>
      old.frame != frame || old.padding != padding;
}
