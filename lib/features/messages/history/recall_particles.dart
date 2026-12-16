import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// 复刻 Telegram `ThanosEffect`（`ThanosEffect.java` / `thanos_effect.cpp`）：
/// 从被撤回或删除的气泡像素快照中采样微粒，按从左到右的水平波阵溶解，
/// 粒子在波前保持静止，波过后向右上方飘散并按线性透明度衰减消散。
class RecallParticleBurst {
  RecallParticleBurst({
    required this.bounds,
    required this.particles,
  });

  final Rect bounds;
  final List<RecallParticle> particles;
  double progress = 0; // 0..1 对应约 1050ms 总时长

  static RecallParticleBurst fromFallback({
    required Rect bounds,
    required Color primary,
    required Color secondary,
    required int seed,
  }) {
    final rng = math.Random(seed);
    final cols = (bounds.width / 4.2).round().clamp(14, 48);
    final rows = (bounds.height / 4.2).round().clamp(6, 26);
    final stepX = bounds.width / cols;
    final stepY = bounds.height / rows;
    final particles = <RecallParticle>[];
    for (var y = 0; y < rows; y++) {
      final uvY = (y + 0.5) / rows;
      for (var x = 0; x < cols; x++) {
        final uvX = (x + 0.5) / cols;
        // 近似圆角矩形边界，剔除四角空白区域。
        final dx = (uvX - 0.5).abs() * 2;
        final dy = (uvY - 0.5).abs() * 2;
        if (dx > 0.86 && dy > 0.86 && (dx - 0.86) + (dy - 0.86) > 0.14) {
          continue;
        }
        final tone = rng.nextDouble() < 0.28 ? secondary : primary;
        particles.add(_makeParticle(
          bounds.left + (x + 0.5) * stepX,
          bounds.top + (y + 0.5) * stepY,
          uvX,
          tone,
          2.2 + rng.nextDouble() * 1.1,
          rng,
        ));
      }
    }
    return RecallParticleBurst(bounds: bounds, particles: particles);
  }

  static RecallParticleBurst fromRgba({
    required Rect bounds,
    required Uint8List rgba,
    required int width,
    required int height,
    required int seed,
  }) {
    final rng = math.Random(seed);
    final particles = <RecallParticle>[];
    // 根据像素尺寸自动计算采样步长，将粒子数控制在 560 以内兼顾细腻度与流畅度。
    final area = width * height;
    final stride = math.max(2, math.sqrt(area / 560.0).ceil());
    final scaleX = bounds.width / width;
    final scaleY = bounds.height / height;
    final tile = math.max(2.0, math.min(3.6, stride * scaleX * 0.92));

    for (var py = stride ~/ 2; py < height; py += stride) {
      for (var px = stride ~/ 2; px < width; px += stride) {
        final idx = (py * width + px) * 4;
        if (idx + 3 >= rgba.length) continue;
        final a = rgba[idx + 3];
        if (a < 36) continue;
        final r = rgba[idx];
        final g = rgba[idx + 1];
        final b = rgba[idx + 2];
        final uvX = px / math.max(1, width);
        particles.add(_makeParticle(
          bounds.left + px * scaleX,
          bounds.top + py * scaleY,
          uvX,
          Color.fromARGB(a, r, g, b),
          tile,
          rng,
        ));
      }
    }
    return RecallParticleBurst(bounds: bounds, particles: particles);
  }

  static RecallParticle _makeParticle(
    double x,
    double y,
    double uvX,
    Color color,
    double size,
    math.Random rng,
  ) {
    // 对照 ThanosEffect：水平波扫过时间与轻微噪声偏移。
    final waveDelay = (uvX * 0.46 + (rng.nextDouble() - 0.5) * 0.12).clamp(0.0, 0.56);
    final lifetime = (0.38 + rng.nextDouble() * 0.24).clamp(0.32, 0.62);
    final angle = -math.pi * 0.18 + (rng.nextDouble() - 0.5) * math.pi * 0.9;
    final speed = 48.0 + rng.nextDouble() * 145.0;
    return RecallParticle(
      origin: Offset(x, y),
      vx: math.cos(angle) * speed + 24.0,
      vy: math.sin(angle) * speed - 22.0,
      size: size,
      delay: waveDelay,
      lifetime: lifetime,
      color: color,
    );
  }
}

class RecallParticle {
  const RecallParticle({
    required this.origin,
    required this.vx,
    required this.vy,
    required this.size,
    required this.delay,
    required this.lifetime,
    required this.color,
  });

  final Offset origin;
  final double vx, vy;
  final double size;
  final double delay;
  final double lifetime;
  final Color color;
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
    if (_disposed || burst.particles.isEmpty) return;
    _bursts.add(burst);
    _lastTick = null;
    final ticker = _ticker ??= Ticker(_onTick);
    if (!ticker.isActive) ticker.start();
    notifyListeners();
  }

  /// 基于真实气泡图像快照采样生成粒子；提取像素后自动释放快照句柄。
  Future<void> spawnFromImage(
    Rect bounds,
    ui.Image snapshot, {
    required Color fallbackPrimary,
    required Color fallbackSecondary,
    bool reduceMotion = false,
  }) async {
    try {
      if (reduceMotion || bounds.isEmpty || _disposed) return;
      final data = await snapshot.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (_disposed) return;
      if (data == null) {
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
        rgba: data.buffer.asUint8List(),
        width: snapshot.width,
        height: snapshot.height,
        seed: ++_seed * 7919,
      );
      if (burst.particles.isEmpty) {
        spawn(
          bounds,
          primary: fallbackPrimary,
          secondary: fallbackSecondary,
          reduceMotion: reduceMotion,
        );
      } else {
        _addBurst(burst);
      }
    } finally {
      snapshot.dispose();
    }
  }

  void spawn(
    Rect bounds, {
    required Color primary,
    required Color secondary,
    bool reduceMotion = false,
  }) {
    if (reduceMotion || bounds.isEmpty || _disposed) return;
    _addBurst(
      RecallParticleBurst.fromFallback(
        bounds: bounds,
        primary: primary,
        secondary: secondary,
        seed: ++_seed * 7919,
      ),
    );
  }

  void _onTick(Duration elapsed) {
    final prev = _lastTick;
    _lastTick = elapsed;
    if (prev == null) return;
    final dt = (elapsed - prev).inMicroseconds / 1050000.0;
    for (final b in _bursts) {
      b.progress += dt;
    }
    _bursts.removeWhere((b) => b.progress >= 1.15);
    if (_bursts.isEmpty) _ticker?.stop();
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

/// 在消息列表上层绘制 Telegram `ThanosEffect` 风格粒子消散效果。
class RecallParticlePainter extends CustomPainter {
  RecallParticlePainter(this.controller) : super(repaint: controller);

  final RecallParticleController controller;
  final _paint = Paint()..isAntiAlias = false;

  @override
  void paint(Canvas canvas, Size size) {
    for (final burst in controller.bursts) {
      final t = burst.progress;
      for (final p in burst.particles) {
        final age = t - p.delay;
        if (age <= 0) {
          // 波前尚未到达该微粒，维持气泡局部原位残留，形成从左向右的溶解波感。
          final preFade = (1.0 - t * 0.25).clamp(0.0, 1.0);
          _paint.color = p.color.withValues(alpha: p.color.a * preFade);
          final half = p.size * 0.5;
          canvas.drawRect(
            Rect.fromLTWH(p.origin.dx - half, p.origin.dy - half, p.size, p.size),
            _paint,
          );
          continue;
        }
        final norm = age / p.lifetime;
        if (norm >= 1.0) continue;
        // 对照 ThanosEffect：初速度 + 向右轻微加速 + 向上漂浮（-65dp）。
        final sec = age * 1.05;
        final dx = p.vx * sec + 22.0 * sec * sec;
        final dy = p.vy * sec - 32.5 * sec * sec;
        final remaining = 1.0 - norm;
        final alpha = (math.min(0.55, remaining) / 0.55).clamp(0.0, 1.0);
        final sz = p.size * (1.0 - norm * 0.45);
        final half = sz * 0.5;
        _paint.color = p.color.withValues(alpha: p.color.a * alpha);
        canvas.drawRect(
          Rect.fromLTWH(
            p.origin.dx + dx - half,
            p.origin.dy + dy - half,
            sz,
            sz,
          ),
          _paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(RecallParticlePainter old) => old.controller != controller;
}
