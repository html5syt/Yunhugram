import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

/// 使用原版的弹簧曲线展开码点。
double qrBloomProgress(double time) {
  if (time >= 1) return 1;
  const z = .9, w = 2 * math.pi / .62;
  final t = time * .467, k = math.sqrt(1 - z * z);
  final x =
      1 -
      math.exp(-z * w * t) *
          (math.cos(w * k * t) + z / k * math.sin(w * k * t));
  return (1.02 * x).clamp(0.0, 1.0);
}

/// Telegram 的码点由中心向外张开，定位框也使用原码图上的轮廓。
class QrBloom {
  QrBloom({
    required int side,
    required int first,
    required int last,
    required String seed,
    required bool Function(int, int) isDark,
    required bool Function(int, int) inFinder,
    required this.path,
  }) : _side = side,
       _delays = Float32List(side * side),
       _ink = Uint8List(side * side),
       _modules = _Batch(side * side),
       _dots = _Batch(side * side) {
    final rng = math.Random(seed.hashCode);
    final mid = (side - 1) / 2, maxDistance = mid * math.sqrt2;
    for (var y = 0; y < side; y++) {
      for (var x = 0; x < side; x++) {
        final i = y * side + x;
        final noise = rng.nextDouble() * 3.17;
        if (x >= first && x < last && y >= first && y < last) {
          _ink[i] = _skip;
          continue;
        }
        final dx = x - mid, dy = y - mid;
        final d = math.sqrt(dx * dx + dy * dy) / maxDistance;
        _ink[i] = isDark(y, x) ? _dark : _clear;
        _delays[i] = inFinder(x, y)
            ? d * .425
            : d * .5 + (noise - noise.floor()) * .06;
      }
    }
  }

  static const _clear = 0, _dark = 1, _skip = 2;
  static const _cell = 16, _dot = 48, _steps = 8;
  final int _side;
  final ui.Path path;
  final Float32List _delays;
  final Uint8List _ink;
  final _Batch _modules, _dots;
  final _paint = ui.Paint()..filterQuality = ui.FilterQuality.none;
  ui.Image? _texture;

  ui.Image _buildTexture() {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final mask = ui.Paint()..color = const ui.Color(0xffffffff);
    canvas.save();
    canvas.scale(_cell.toDouble());
    canvas.drawPath(path, mask);
    canvas.restore();
    final strip = (_side * _cell + 2).toDouble();
    const half = _dot / 2 - 1.5;
    for (var i = 0; i < _steps; i++) {
      final corner = half * (1 - .7 * i / (_steps - 1));
      canvas.drawRRect(
        ui.RRect.fromRectAndRadius(
          ui.Rect.fromLTWH(i * _dot + 1.5, strip + 1.5, 2 * half, 2 * half),
          ui.Radius.circular(corner),
        ),
        mask,
      );
    }
    final picture = recorder.endRecording();
    try {
      return picture.toImageSync(
        math.max(_side * _cell, _dot * _steps),
        strip.toInt() + _dot,
      );
    } finally {
      picture.dispose();
    }
  }

  /// 先绘制清晰码点，再叠放正在变形的圆点；每层只提交一次。
  void paint(ui.Canvas canvas, double progress, ui.Color color) {
    if (progress <= 0) return;
    final rgb = color.toARGB32() & 0xffffff;
    final strip = (_side * _cell + 2).toDouble();
    final intro = math.min(1.0, progress / .1);
    for (var y = 0; y < _side; y++) {
      for (var x = 0; x < _side; x++) {
        final i = y * _side + x, ink = _ink[i];
        if (ink == _skip) continue;
        final u = ((progress - _delays[i]) / .434).clamp(0.0, 1.0);
        final v = 2 * (1 - u);
        final e = u < .5 ? 4 * u * u * u : 1 - .5 * v * v * v;
        double size, alpha;
        int step;
        if (ink == _dark) {
          final blend = math.max(0.0, (e - .75) * 4);
          if (blend > 0) {
            _modules.add(
              x * 1.0,
              y * 1.0,
              1.0,
              x * _cell * 1.0,
              y * _cell * 1.0,
              _cell,
              rgb,
              intro,
            );
          }
          size = .2 + .8 * e;
          alpha = intro * (1 - blend);
          step = (e * (_steps - 1)).round();
        } else {
          size = .2 * (1 - e);
          alpha = intro * .9 * (e < .7 ? 1 : (1 - e) / .3);
          step = 0;
        }
        if (size > .01 && alpha > .004) {
          final offset = (1 - size) / 2;
          _dots.add(
            x + offset,
            y + offset,
            size,
            step * _dot * 1.0,
            strip,
            _dot,
            rgb,
            alpha,
          );
        }
      }
    }
    final texture = _texture ??= _buildTexture();
    _modules.draw(canvas, texture, _paint);
    _dots.draw(canvas, texture, _paint);
  }

  void dispose() => _texture?.dispose();
}

class _Batch {
  _Batch(int capacity)
    : _transforms = Float32List(capacity * 4),
      _rects = Float32List(capacity * 4),
      _colors = Int32List(capacity);

  final Float32List _transforms, _rects;
  final Int32List _colors;
  int _length = 0;

  void add(
    double x,
    double y,
    double size,
    double sx,
    double sy,
    int tile,
    int rgb,
    double alpha,
  ) {
    final i = 4 * _length;
    _transforms[i] = size / tile;
    _transforms[i + 2] = x;
    _transforms[i + 3] = y;
    _rects[i] = sx;
    _rects[i + 1] = sy;
    _rects[i + 2] = sx + tile;
    _rects[i + 3] = sy + tile;
    _colors[_length++] = ((alpha * 255).round() << 24) | rgb;
  }

  void draw(ui.Canvas canvas, ui.Image texture, ui.Paint paint) {
    if (_length == 0) return;
    canvas.drawRawAtlas(
      texture,
      Float32List.sublistView(_transforms, 0, 4 * _length),
      Float32List.sublistView(_rects, 0, 4 * _length),
      Int32List.sublistView(_colors, 0, _length),
      ui.BlendMode.modulate,
      null,
      paint,
    );
    _length = 0;
  }
}
