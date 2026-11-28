import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// 直接合成壁纸渐变和透明度，不截取或模糊消息列表。
final class WallpaperEdgeFade {
  WallpaperEdgeFade(ui.FragmentProgram program)
    : _shader = program.fragmentShader();

  static const asset = 'shaders/chat_wallpaper_fade.frag';
  static const frameSize = Size(60, 80);

  final ui.FragmentShader _shader;
  late final _paint = Paint()..shader = _shader;
  Rect? _bounds;
  ui.Image? _atlas;
  (Offset, Offset, double)? _frames;
  double? _fadeStart;

  void paint(
    Canvas canvas,
    Rect region,
    Rect wallpaperBounds,
    ui.Image atlas,
    (Offset, Offset, double) frames,
  ) {
    if (_bounds != wallpaperBounds) {
      _bounds = wallpaperBounds;
      final scale = (wallpaperBounds.width / frameSize.width).clamp(
        wallpaperBounds.height / frameSize.height,
        double.infinity,
      );
      final cover = Alignment.center.inscribe(
        frameSize * scale,
        wallpaperBounds,
      );
      _shader
        ..setFloat(0, cover.left)
        ..setFloat(1, cover.top)
        ..setFloat(2, 1 / scale)
        ..setFloat(3, 1 / scale);
    }
    if (_atlas != atlas) {
      _atlas = atlas;
      _shader
        ..setImageSampler(0, atlas, filterQuality: FilterQuality.low)
        ..setFloat(4, 1 / atlas.width)
        ..setFloat(5, 1 / atlas.height);
    }
    if (_frames != frames) {
      _frames = frames;
      final (first, next, progress) = frames;
      _shader
        ..setFloat(6, first.dx)
        ..setFloat(7, first.dy)
        ..setFloat(8, next.dx)
        ..setFloat(9, next.dy)
        ..setFloat(10, progress);
    }
    if (_fadeStart != region.top) {
      _fadeStart = region.top;
      _shader.setFloat(11, region.top);
    }
    canvas.drawRect(region, _paint);
  }

  void dispose() => _shader.dispose();
}
