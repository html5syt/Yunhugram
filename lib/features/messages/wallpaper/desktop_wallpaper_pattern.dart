import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// 一次绘制桌面渐变与重复图案，不建立全屏合成图层。
final class DesktopWallpaperPattern {
  DesktopWallpaperPattern(
    ui.FragmentProgram program,
    ui.Image gradients,
    ui.Image pattern,
  ) : _shader = program.fragmentShader() {
    _shader
      ..setImageSampler(0, gradients, filterQuality: FilterQuality.low)
      ..setImageSampler(1, pattern, filterQuality: FilterQuality.medium)
      ..setFloat(4, 1 / gradients.width)
      ..setFloat(5, 1 / gradients.height);
    _paint.shader = _shader;
  }

  static const asset = 'shaders/desktop_wallpaper.frag';
  final ui.FragmentShader _shader;
  final _paint = Paint();
  Size? _size;
  double? _ratio;

  void paint(
    Canvas canvas,
    Size size,
    double ratio,
    int step,
    double progress,
  ) {
    if (size.isEmpty) return;
    if (_size != size || _ratio != ratio) {
      _size = size;
      _ratio = ratio;
      // 渐变铺满历史区。图案则按高度等比缩放，从中间一格向两边重复。
      final widthPx = (size.width * ratio).round();
      final heightPx = (size.height * ratio).round();
      final tilePx = math.max(1, heightPx * 1440 ~/ 2960);
      final tiles = (widthPx + tilePx - 1) ~/ tilePx;
      final oddTiles = (tiles ~/ 2) * 2 + 1;
      final tileLeft = ((widthPx - oddTiles * tilePx) ~/ 2) / ratio;
      _shader
        ..setFloat(0, size.width)
        ..setFloat(1, size.height)
        ..setFloat(2, tileLeft)
        ..setFloat(3, ratio / tilePx);
    }
    final fading = step > 0 && progress < 1;
    _setFrame(6, fading ? step - 1 : step);
    if (fading) _setFrame(9, step);
    _shader.setFloat(12, fading ? progress : 0);
    canvas.drawRect(Offset.zero & size, _paint);
  }

  void _setFrame(int offset, int step) {
    final phase = step % 16;
    _shader
      ..setFloat(offset, step == 0 ? 1 : 515 + (phase % 4) * 66)
      ..setFloat(offset + 1, step == 0 ? 1 : 1 + (phase ~/ 4) * 66)
      ..setFloat(offset + 2, step == 0 ? 512 : 64);
  }

  void dispose() => _shader.dispose();
}
