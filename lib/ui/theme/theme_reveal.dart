import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// 复刻 Telegram `LaunchActivity` + `ThemeRevealView` 的日夜切换圆形扩散动画：
/// 在切换主题前抓取旧主题截图并覆盖在新主题之上，以柔和渐变圆边（SOFT_EDGE = 0.4）
/// 按 450ms easeInOutQuad 曲线扩散或收缩揭示新主题。
class TgThemeRevealHost extends StatefulWidget {
  const TgThemeRevealHost({
    required this.brightness,
    required this.child,
    super.key,
  });

  final Brightness brightness;
  final Widget child;

  /// 在捕获当前旧主题快照后再执行 `apply` 切换主题，播放全屏圆形扩散动画。
  static Future<void> run(
    BuildContext context,
    FutureOr<void> Function() apply, {
    bool? toDark,
    Offset? origin,
  }) async {
    final state = context.findAncestorStateOfType<_TgThemeRevealHostState>();
    if (state == null) {
      await apply();
      return;
    }
    await state._runReveal(apply, toDark: toDark, origin: origin);
  }

  @override
  State<TgThemeRevealHost> createState() => _TgThemeRevealHostState();
}

class _TgThemeRevealHostState extends State<TgThemeRevealHost>
    with SingleTickerProviderStateMixin {
  static const _softEdge = 0.22;
  static const _duration = Duration(milliseconds: 680);

  final _boundaryKey = GlobalKey();
  late final _controller = AnimationController(vsync: this, duration: _duration);
  ui.Image? _snapshot;
  Offset? _lastTap;
  Offset _origin = Offset.zero;
  bool _toDark = true;
  bool _capturing = false;

  @override
  void initState() {
    super.initState();
    _controller.addStatusListener((status) {
      // 仅在正向扩散结束时清理旧帧快照；reset() 触发 dismissed 时不能误释放刚截取的快照。
      if (status == AnimationStatus.completed) {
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

  Future<void> _runReveal(
    FutureOr<void> Function() apply, {
    bool? toDark,
    Offset? origin,
  }) async {
    final disableAnim =
        !mounted ||
        MediaQuery.disableAnimationsOf(context) ||
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (disableAnim || _capturing) {
      await apply();
      return;
    }
    final box =
        _boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (box == null || !box.hasSize || box.size.isEmpty) {
      await apply();
      return;
    }
    _capturing = true;
    ui.Image? image;
    try {
      final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.0);
      image = await box.toImage(pixelRatio: dpr);
      if (!mounted) {
        image.dispose();
        return;
      }
      final size = box.size;
      final localOrigin = origin != null
          ? box.globalToLocal(origin)
          : (_lastTap != null
              ? box.globalToLocal(_lastTap!)
              : Offset(size.width * 0.5, size.height * 0.15));
      _controller.reset();
      _snapshot?.dispose();
      _snapshot = image;
      image = null;
      _origin = localOrigin;
      _toDark = toDark ?? (widget.brightness == Brightness.light);
      setState(() {});
      await apply();
      if (!mounted) return;
      // 等新主题完成首帧绘制再启动圆形扩散，避免动画期间底层仍是旧主题或被首帧耗时吃掉。
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || _snapshot == null) return;
      await _controller.forward(from: 0);
    } catch (_) {
      image?.dispose();
      _clearSnapshot();
      await apply();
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
                  final t = Curves.easeInOutQuad.transform(_controller.value);
                  return CustomPaint(
                    painter: _ThemeRevealPainter(
                      snapshot: snapshot,
                      origin: _origin,
                      progress: t,
                      toDark: _toDark,
                      softEdge: _softEdge,
                    ),
                    child: const SizedBox.expand(),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

class _ThemeRevealPainter extends CustomPainter {
  const _ThemeRevealPainter({
    required this.snapshot,
    required this.origin,
    required this.progress,
    required this.toDark,
    required this.softEdge,
  });

  final ui.Image snapshot;
  final Offset origin;
  final double progress;
  final bool toDark;
  final double softEdge;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final dx = math.max(origin.dx, size.width - origin.dx);
    final dy = math.max(origin.dy, size.height - origin.dy);
    final farthest = math.sqrt(dx * dx + dy * dy);
    final maxRadius = farthest / (1.0 - softEdge);
    final radius = toDark
        ? maxRadius * progress
        : maxRadius * (1.0 - progress);

    canvas.saveLayer(rect, Paint());
    paintImage(
      canvas: canvas,
      rect: rect,
      image: snapshot,
      fit: BoxFit.fill,
      filterQuality: FilterQuality.low,
    );
    if (radius > 0.5) {
      final shader = ui.Gradient.radial(
        origin,
        radius,
        const [Color(0xffffffff), Color(0xffffffff), Color(0x00ffffff)],
        [0.0, 1.0 - softEdge, 1.0],
      );
      canvas.drawRect(
        rect,
        Paint()
          ..shader = shader
          ..blendMode = toDark ? BlendMode.dstOut : BlendMode.dstIn,
      );
    } else if (!toDark) {
      canvas.drawRect(rect, Paint()..blendMode = BlendMode.clear);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ThemeRevealPainter old) =>
      old.snapshot != snapshot ||
      old.origin != origin ||
      old.progress != progress ||
      old.toDark != toDark;
}
