import 'package:flutter/widgets.dart';

/// 缩放以双击位置为中心；单击只切换查看器的控件。
class ChatPhotoZoom extends StatefulWidget {
  const ChatPhotoZoom({
    required this.onToggleControls,
    required this.child,
    super.key,
  });

  final Widget child;
  final VoidCallback onToggleControls;

  @override
  State<ChatPhotoZoom> createState() => _ChatPhotoZoomState();
}

class _ChatPhotoZoomState extends State<ChatPhotoZoom>
    with SingleTickerProviderStateMixin {
  final _transform = TransformationController();
  late final _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  )..addListener(_update);
  Matrix4Tween? _tween;
  Offset _tap = Offset.zero;

  void _update() {
    _transform.value = _tween!.transform(
      Curves.easeOutCubic.transform(_animation.value),
    );
  }

  void _zoom(Size viewport) {
    final from = _transform.value;
    final to = Matrix4.identity();
    if (from.getMaxScaleOnAxis() < 1.01) {
      const zoom = 3.0;
      to.translateByDouble(
        (-_tap.dx * (zoom - 1)).clamp(-viewport.width * (zoom - 1), 0),
        (-_tap.dy * (zoom - 1)).clamp(-viewport.height * (zoom - 1), 0),
        0,
        1,
      );
      to.scaleByDouble(zoom, zoom, zoom, 1);
    }
    if (MediaQuery.disableAnimationsOf(context)) {
      _transform.value = to;
    } else {
      _tween = Matrix4Tween(begin: from, end: to);
      _animation.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    _transform.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, constraints) => GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onToggleControls,
      onDoubleTapDown: (details) => _tap = details.localPosition,
      onDoubleTap: () => _zoom(constraints.biggest),
      child: InteractiveViewer(
        transformationController: _transform,
        onInteractionStart: (_) => _animation.stop(),
        maxScale: 6,
        child: SizedBox.expand(child: widget.child),
      ),
    ),
  );
}
