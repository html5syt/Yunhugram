import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// 完整复刻 Telegram Desktop `Ui::ThanosEffect`（`gl_thanos_effect.cpp` / `thanos_update.comp`）：
/// - 从被撤回或删除的气泡快照采样高密度微粒（每粒 1.6~2.2px）；
/// - 初始向全方向 [0, 2π] 以 32..64 px/s 扩散，受 80 px/s² 向下重力牵引；
/// - 从左向右的溶解波前（windowPos = -0.8 + 1.8 * uvX）依次激活微粒；
/// - 使用扁平数组与单次 GPU `Canvas.drawVertices` 渲染数千微粒，保证 60fps 流畅度。
class RecallParticleBurst {
  RecallParticleBurst._({
    required this.bounds,
    required this.count,
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.uvX,
    required this.lifetime,
    required this.rgb,
    required this.baseAlpha,
    required this.halfSize,
  }) : _positions = Float32List(count * 12),
       _colors = Int32List(count * 6);

  final Rect bounds;
  final int count;
  final Float32List x;
  final Float32List y;
  final Float32List vx;
  final Float32List vy;
  final Float32List uvX;
  final Float32List lifetime;
  final Int32List rgb;
  final Uint8List baseAlpha;
  final double halfSize;

  final Float32List _positions;
  final Int32List _colors;
  double phase = 0.0;

  static const _maxParticles = 10000;
  static const _endPhase = 6.0;
  static const _fadeStartPhase = 0.9;
  static const _fadeSpanPhase = 5.1;

  bool get finished => phase >= _endPhase;

  static double _speedMult(double p) {
    if (p <= 1.0) return 1.0;
    if (p >= 3.5) return 2.2;
    final t = (p - 1.0) / 2.5;
    final smooth = t * t * (3.0 - 2.0 * t);
    return 1.0 + 1.2 * smooth;
  }

  void advance(double dt) {
    if (count == 0) {
      phase = _endPhase;
      return;
    }
    final mult = _speedMult(phase) * 1.65;
    final stepBase = dt * mult;
    phase += stepBase;
    final curPhase = phase;
    for (var i = 0; i < count; i++) {
      final life = lifetime[i];
      if (life <= 0) continue;
      final windowPos = -0.8 + 1.8 * uvX[i];
      final active = ((curPhase - windowPos) / 0.8).clamp(0.0, 1.0);
      if (active <= 0) continue;
      final step = stepBase * active;
      x[i] += vx[i] * step;
      y[i] += vy[i] * step;
      vy[i] += 80.0 * step;
      final nextLife = life - 0.6 * step;
      lifetime[i] = nextLife > 0 ? nextLife : 0.0;
    }
  }

  void paint(Canvas canvas, Paint paint) {
    if (count == 0 || finished) return;
    final double disappear;
    if (phase <= _fadeStartPhase) {
      disappear = 1.0;
    } else {
      final t = ((phase - _fadeStartPhase) / _fadeSpanPhase).clamp(0.0, 1.0);
      final inv = 1.0 - t;
      disappear = inv * inv * inv;
    }
    if (disappear <= 0.004) return;

    final hs = halfSize;
    var vPos = 0;
    var vCol = 0;
    for (var i = 0; i < count; i++) {
      final life = lifetime[i];
      if (life <= 0) continue;
      final lifeAlpha = life >= 0.6 ? 1.0 : (life / 0.6);
      final a = (baseAlpha[i] * lifeAlpha * disappear).round();
      if (a <= 2) continue;
      final argb = (a << 24) | rgb[i];
      final px = x[i];
      final py = y[i];
      final l = px - hs;
      final t = py - hs;
      final r = px + hs;
      final b = py + hs;

      _positions[vPos++] = l;
      _positions[vPos++] = t;
      _positions[vPos++] = r;
      _positions[vPos++] = t;
      _positions[vPos++] = l;
      _positions[vPos++] = b;
      _positions[vPos++] = r;
      _positions[vPos++] = t;
      _positions[vPos++] = r;
      _positions[vPos++] = b;
      _positions[vPos++] = l;
      _positions[vPos++] = b;

      _colors[vCol++] = argb;
      _colors[vCol++] = argb;
      _colors[vCol++] = argb;
      _colors[vCol++] = argb;
      _colors[vCol++] = argb;
      _colors[vCol++] = argb;
    }
    if (vCol == 0) return;
    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      Float32List.sublistView(_positions, 0, vPos),
      colors: Int32List.sublistView(_colors, 0, vCol),
    );
    canvas.drawVertices(vertices, ui.BlendMode.srcOver, paint);
  }

  static RecallParticleBurst fromRgba({
    required Rect bounds,
    required Uint8List rgba,
    required int width,
    required int height,
    required int seed,
  }) {
    final rng = math.Random(seed);
    final area = width * height;
    final stride = math.max(2, math.sqrt(area / _maxParticles).ceil());
    final scaleX = bounds.width / math.max(1, width);
    final scaleY = bounds.height / math.max(1, height);
    final tile = (stride * scaleX).clamp(1.5, 2.6);

    var n = 0;
    for (var py = stride ~/ 2; py < height; py += stride) {
      for (var px = stride ~/ 2; px < width; px += stride) {
        final idx = (py * width + px) * 4;
        if (idx + 3 < rgba.length && rgba[idx + 3] >= 28) n++;
      }
    }
    final x = Float32List(n);
    final y = Float32List(n);
    final vx = Float32List(n);
    final vy = Float32List(n);
    final uvX = Float32List(n);
    final lifetime = Float32List(n);
    final rgb = Int32List(n);
    final baseAlpha = Uint8List(n);

    var i = 0;
    final invW = 1.0 / math.max(1, width);
    for (var py = stride ~/ 2; py < height; py += stride) {
      for (var px = stride ~/ 2; px < width; px += stride) {
        final idx = (py * width + px) * 4;
        if (idx + 3 >= rgba.length) continue;
        final a = rgba[idx + 3];
        if (a < 28) continue;
        x[i] = bounds.left + px * scaleX;
        y[i] = bounds.top + py * scaleY;
        final angle = rng.nextDouble() * math.pi * 2.0;
        final speed = (0.1 + rng.nextDouble() * 0.1) * 320.0;
        vx[i] = math.cos(angle) * speed;
        vy[i] = math.sin(angle) * speed;
        uvX[i] = (px * invW + (rng.nextDouble() - 0.5) * 0.12).clamp(0.0, 1.0);
        lifetime[i] = 1.5 + rng.nextDouble() * 1.5;
        rgb[i] = (rgba[idx] << 16) | (rgba[idx + 1] << 8) | rgba[idx + 2];
        baseAlpha[i] = a;
        i++;
      }
    }
    return RecallParticleBurst._(
      bounds: bounds,
      count: i,
      x: x,
      y: y,
      vx: vx,
      vy: vy,
      uvX: uvX,
      lifetime: lifetime,
      rgb: rgb,
      baseAlpha: baseAlpha,
      halfSize: tile * 0.52,
    );
  }

  static RecallParticleBurst fromFallback({
    required Rect bounds,
    required Color primary,
    required Color secondary,
    required int seed,
  }) {
    final rng = math.Random(seed);
    final step = math.max(2.0, math.sqrt(bounds.width * bounds.height / 2400.0));
    final cols = (bounds.width / step).round().clamp(16, 120);
    final rows = (bounds.height / step).round().clamp(8, 60);
    final stepX = bounds.width / cols;
    final stepY = bounds.height / rows;
    final maxN = cols * rows;
    final x = Float32List(maxN);
    final y = Float32List(maxN);
    final vx = Float32List(maxN);
    final vy = Float32List(maxN);
    final uvX = Float32List(maxN);
    final lifetime = Float32List(maxN);
    final rgb = Int32List(maxN);
    final baseAlpha = Uint8List(maxN);
    final pRgb = primary.toARGB32() & 0x00ffffff;
    final sRgb = secondary.toARGB32() & 0x00ffffff;

    var i = 0;
    for (var ry = 0; ry < rows; ry++) {
      final ny = (ry + 0.5) / rows;
      for (var rx = 0; rx < cols; rx++) {
        final nx = (rx + 0.5) / cols;
        final dx = (nx - 0.5).abs() * 2;
        final dy = (ny - 0.5).abs() * 2;
        if (dx > 0.88 && dy > 0.88 && (dx - 0.88) + (dy - 0.88) > 0.12) {
          continue;
        }
        x[i] = bounds.left + (rx + 0.5) * stepX;
        y[i] = bounds.top + (ry + 0.5) * stepY;
        final angle = rng.nextDouble() * math.pi * 2.0;
        final speed = (0.1 + rng.nextDouble() * 0.1) * 320.0;
        vx[i] = math.cos(angle) * speed;
        vy[i] = math.sin(angle) * speed;
        uvX[i] = (nx + (rng.nextDouble() - 0.5) * 0.12).clamp(0.0, 1.0);
        lifetime[i] = 1.5 + rng.nextDouble() * 1.5;
        rgb[i] = rng.nextDouble() < 0.25 ? sRgb : pRgb;
        baseAlpha[i] = 235;
        i++;
      }
    }
    return RecallParticleBurst._(
      bounds: bounds,
      count: i,
      x: x,
      y: y,
      vx: vx,
      vy: vy,
      uvX: uvX,
      lifetime: lifetime,
      rgb: rgb,
      baseAlpha: baseAlpha,
      halfSize: (step * 0.52).clamp(0.9, 1.4),
    );
  }
}

/// 管理当前聊天中正在播放的撤回与删除消散粒子动画。
class RecallParticleController extends ChangeNotifier {
  final _bursts = <RecallParticleBurst>[];
  Ticker? _ticker;
  Duration? _lastTick;
  int _seed = 1;
  bool _disposed = false;

  bool get isActive => _bursts.isNotEmpty;
  List<RecallParticleBurst> get bursts => _bursts;

  void _addBurst(RecallParticleBurst burst) {
    if (_disposed || burst.count == 0) return;
    _bursts.add(burst);
    _lastTick = null;
    final ticker = _ticker ??= Ticker(_onTick);
    if (!ticker.isActive) ticker.start();
    notifyListeners();
  }

  /// 基于真实气泡像素快照生成 Telegram `ThanosEffect` 溶解粒子。
  Future<void> spawnFromImage(
    Rect bounds,
    ui.Image snapshot, {
    required Color fallbackPrimary,
    required Color fallbackSecondary,
    bool reduceMotion = false,
  }) async {
    try {
      if (_disposed || reduceMotion || bounds.isEmpty) return;
      final byteData = await snapshot.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (_disposed) return;
      if (byteData == null) {
        spawn(
          bounds,
          primary: fallbackPrimary,
          secondary: fallbackSecondary,
          reduceMotion: reduceMotion,
        );
        return;
      }
      final burst = RecallParticleBurst.fromRgba(
        bounds: bounds,
        rgba: byteData.buffer.asUint8List(
          byteData.offsetInBytes,
          byteData.lengthInBytes,
        ),
        width: snapshot.width,
        height: snapshot.height,
        seed: _seed++,
      );
      if (burst.count == 0) {
        spawn(
          bounds,
          primary: fallbackPrimary,
          secondary: fallbackSecondary,
          reduceMotion: reduceMotion,
        );
        return;
      }
      _addBurst(burst);
    } finally {
      snapshot.dispose();
    }
  }

  /// 当无法获取离屏气泡快照时的退化粒子生成。
  void spawn(
    Rect bounds, {
    required Color primary,
    required Color secondary,
    bool reduceMotion = false,
  }) {
    if (_disposed || reduceMotion || bounds.isEmpty) return;
    _addBurst(
      RecallParticleBurst.fromFallback(
        bounds: bounds,
        primary: primary,
        secondary: secondary,
        seed: _seed++,
      ),
    );
  }

  void _onTick(Duration elapsed) {
    if (_disposed) return;
    final prev = _lastTick;
    _lastTick = elapsed;
    final dt = prev == null
        ? 0.016
        : ((elapsed - prev).inMicroseconds / 1000000.0).clamp(0.001, 0.05);
    for (final burst in _bursts) {
      burst.advance(dt);
    }
    _bursts.removeWhere((b) => b.finished);
    if (_bursts.isEmpty) {
      _ticker?.stop();
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _ticker?.dispose();
    _bursts.clear();
    super.dispose();
  }
}

/// 叠放在聊天历史列表上方的透明消散粒子绘制层。
class RecallParticlesOverlay extends StatelessWidget {
  const RecallParticlesOverlay({required this.controller, super.key});

  final RecallParticleController controller;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        if (!controller.isActive) return const SizedBox.shrink();
        return CustomPaint(
          painter: _RecallParticlesPainter(controller.bursts),
          child: const SizedBox.expand(),
        );
      },
    ),
  );
}

/// 直接监听 `RecallParticleController` 的消散粒子绘制器。
class RecallParticlePainter extends CustomPainter {
  RecallParticlePainter(this.controller) : super(repaint: controller);

  final RecallParticleController controller;

  @override
  void paint(Canvas canvas, Size size) {
    if (!controller.isActive) return;
    final paint = Paint()..isAntiAlias = false;
    for (final burst in controller.bursts) {
      burst.paint(canvas, paint);
    }
  }

  @override
  bool shouldRepaint(covariant RecallParticlePainter old) =>
      old.controller != controller;
}

class _RecallParticlesPainter extends CustomPainter {
  const _RecallParticlesPainter(this.bursts);

  final List<RecallParticleBurst> bursts;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..isAntiAlias = false;
    for (final burst in bursts) {
      burst.paint(canvas, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _RecallParticlesPainter old) => true;
}
