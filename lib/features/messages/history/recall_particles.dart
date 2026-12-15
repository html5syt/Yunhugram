import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// 仿照 Telegram 撤回与删除气泡时的粒子消散动效（约 520ms）。
class RecallParticleBurst {
  RecallParticleBurst({
    required this.bounds,
    required this.color,
    required this.secondary,
    required int seed,
  }) : particles = _buildParticles(bounds, seed);

  final Rect bounds;
  final Color color;
  final Color secondary;
  final List<RecallParticle> particles;
  double progress = 0;

  static List<RecallParticle> _buildParticles(Rect bounds, int seed) {
    final rng = math.Random(seed);
    final count = (bounds.width * bounds.height / 140).round().clamp(48, 120);
    return List.generate(count, (_) {
      final rx = rng.nextDouble();
      final ry = rng.nextDouble();
      final angle = (rng.nextDouble() - 0.5) * math.pi * 1.4 - math.pi * 0.25;
      final speed = 22.0 + rng.nextDouble() * 58.0;
      return RecallParticle(
        origin: Offset(
          bounds.left + rx * bounds.width,
          bounds.top + ry * bounds.height,
        ),
        velocity: Offset(math.cos(angle) * speed, math.sin(angle) * speed - 10),
        radius: 1.4 + rng.nextDouble() * 2.2,
        delay: rx * 0.24 + rng.nextDouble() * 0.14,
        alt: rng.nextBool(),
      );
    });
  }
}

class RecallParticle {
  const RecallParticle({
    required this.origin,
    required this.velocity,
    required this.radius,
    required this.delay,
    required this.alt,
  });

  final Offset origin;
  final Offset velocity;
  final double radius;
  final double delay;
  final bool alt;
}

/// 管理当前聊天中正在播放的撤回消散粒子动画。
class RecallParticleController extends ChangeNotifier {
  final _bursts = <RecallParticleBurst>[];
  Ticker? _ticker;
  Duration? _lastTick;
  int _seed = 1;

  bool get isActive => _bursts.isNotEmpty;
  List<RecallParticleBurst> get bursts => _bursts;

  void spawn(
    Rect bounds, {
    required Color primary,
    required Color secondary,
    bool reduceMotion = false,
  }) {
    if (reduceMotion || bounds.isEmpty) return;
    _bursts.add(
      RecallParticleBurst(
        bounds: bounds,
        color: primary,
        secondary: secondary,
        seed: ++_seed * 7919,
      ),
    );
    _lastTick = null;
    final ticker = _ticker ??= Ticker(_onTick);
    if (!ticker.isActive) ticker.start();
    notifyListeners();
  }

  void _onTick(Duration elapsed) {
    final prev = _lastTick;
    _lastTick = elapsed;
    if (prev == null) return;
    final dt = (elapsed - prev).inMicroseconds / 520000.0;
    for (final b in _bursts) {
      b.progress += dt;
    }
    _bursts.removeWhere((b) => b.progress >= 1.0);
    if (_bursts.isEmpty) _ticker?.stop();
    notifyListeners();
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _bursts.clear();
    super.dispose();
  }
}

/// 在消息列表上层绘制撤回粒子消散效果。
class RecallParticlePainter extends CustomPainter {
  RecallParticlePainter(this.controller) : super(repaint: controller);

  final RecallParticleController controller;
  final _paint = Paint()..isAntiAlias = true;

  @override
  void paint(Canvas canvas, Size size) {
    for (final burst in controller.bursts) {
      for (final p in burst.particles) {
        final local = ((burst.progress - p.delay) / (1.0 - p.delay)).clamp(
          0.0,
          1.0,
        );
        if (local <= 0 || local >= 1) continue;
        final ease = Curves.easeOutCubic.transform(local);
        final alpha = (1.0 - local) * (1.0 - local * 0.35);
        final pos = p.origin + p.velocity * ease;
        final r = p.radius * (1.0 - local * 0.55);
        _paint.color = (p.alt ? burst.secondary : burst.color).withValues(
          alpha: alpha.clamp(0.0, 1.0),
        );
        canvas.drawCircle(pos, r, _paint);
      }
    }
  }

  @override
  bool shouldRepaint(RecallParticlePainter old) => old.controller != controller;
}
