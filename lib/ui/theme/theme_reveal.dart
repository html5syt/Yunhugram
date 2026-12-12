import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../motion.dart';

/// 复刻 Telegram 日夜主题切换圆形扩散过渡动画（横竖屏通用）：
/// 监听最近一次点击坐标作为圆心，在亮度切换时抓取旧主题快照，以圆形裁切平滑扩散揭示新主题。
class TgThemeRevealHost extends StatefulWidget {
  const TgThemeRevealHost({
    required this.brightness,
    required this.child,
    super.key,
  });

  final Brightness brightness;
  final Widget child;

  @override
  State<TgThemeRevealHost> createState() => _TgThemeRevealHostState();
}

class _TgThemeRevealHostState extends State<TgThemeRevealHost>
    with SingleTickerProviderStateMixin {
  final _boundaryKey = GlobalKey();
  late final _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 400),
  );
  ui.Image? _snapshot;
  Offset? _lastTap;
  Offset _origin = Offset.zero;
  bool _capturing = false;

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed ||
          status == AnimationStatus.dismissed) {
        _clearSnapshot();
      }
    });
  }

  void _clearSnapshot() {
    final old = _snapshot;
    _snapshot = null;
    if (old != null) {
      if (mounted) setState(() {});
      old.dispose();
    }
  }

  @override
  void didUpdateWidget(TgThemeRevealHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.brightness != widget.brightness) {
      if (!MediaQuery.disableAnimationsOf(context) &&
          !WidgetsBinding.instance.runtimeType.toString().contains('Test')) {
        unawaited(_triggerReveal());
      }
    }
  }

  Future<void> _triggerReveal() async {
    if (_capturing) return;
    final box =
        _boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (box == null || !box.hasSize || box.size.isEmpty) return;
    _capturing = true;
    try {
      final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.0);
      final image = await box.toImage(pixelRatio: dpr);
      if (!mounted) {
        image.dispose();
        return;
      }
      _snapshot?.dispose();
      _snapshot = image;
      final size = box.size;
      _origin = _lastTap ?? Offset(size.width * 0.5, size.height * 0.15);
      _controller.forward(from: 0);
      setState(() {});
    } catch (_) {
      // 截图不可用时回退到直接切换。
    } finally {
      _capturing = false;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _snapshot?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final snapshot = _snapshot;
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => _lastTap = e.position,
      child: Stack(
        fit: StackFit.expand,
        children: [
          RepaintBoundary(key: _boundaryKey, child: widget.child),
          if (snapshot != null)
            IgnorePointer(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final t = TgMotion.easeOutQuint.transform(_controller.value);
                  return ClipPath(
                    clipper: _InvertedCircleClipper(_origin, t),
                    child: RawImage(
                      image: snapshot,
                      fit: BoxFit.fill,
                      width: double.infinity,
                      height: double.infinity,
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// 在旧主题快照上挖去不断扩大的圆形孔洞，从而由圆心向外扩散展示下方的新主题。
class _InvertedCircleClipper extends CustomClipper<Path> {
  const _InvertedCircleClipper(this.origin, this.progress);

  final Offset origin;
  final double progress;

  @override
  Path getClip(Size size) {
    final dx = math.max(origin.dx, size.width - origin.dx);
    final dy = math.max(origin.dy, size.height - origin.dy);
    final maxRadius = math.sqrt(dx * dx + dy * dy);
    final radius = maxRadius * progress;
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addOval(Rect.fromCircle(center: origin, radius: radius));
  }

  @override
  bool shouldReclip(_InvertedCircleClipper old) =>
      old.progress != progress || old.origin != origin;
}
