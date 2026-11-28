import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:vector_graphics/vector_graphics.dart';

/// 一次绘制合成壁纸渐变和图案，不为柔光或透明度遮罩创建全屏图层。
final class WallpaperPattern {
  WallpaperPattern(ui.FragmentProgram program, this._mask)
    : _shader = program.fragmentShader() {
    _shader.setImageSampler(1, _mask, filterQuality: FilterQuality.low);
  }

  static const asset = 'shaders/chat_wallpaper.frag';
  final ui.FragmentShader _shader;
  final ui.Image _mask;
  final _paint = Paint();
  Rect? _rect;
  ui.Image? _atlas;

  /// 按屏幕短边把矢量图案画成透明度遮罩，换色时只更新渐变位置。
  static Future<WallpaperPattern> load(int width) async {
    final program = await ui.FragmentProgram.fromAsset(asset);
    final artwork = await vg.loadPicture(
      const AssetBytesLoader('assets/telegram/default_pattern.vec'),
      null,
    );
    final scale = width / artwork.size.width;
    final recorder = ui.PictureRecorder();
    Canvas(recorder)
      ..scale(scale)
      ..drawPicture(artwork.picture);
    final picture = recorder.endRecording();
    try {
      final mask = await picture.toImage(
        width,
        (artwork.size.height * scale).floor(),
      );
      return WallpaperPattern(program, mask);
    } finally {
      picture.dispose();
      artwork.picture.dispose();
    }
  }

  void paint(
    Canvas canvas,
    Rect rect,
    ui.Image atlas,
    Offset first,
    Offset next,
    double progress, {
    double negativeIntensity = 0,
  }) {
    if (_rect != rect) {
      _rect = rect;
      // 原版快速绘制把渐变铺满图案的覆盖矩形，两者一起居中裁切。
      final patternSize = Size(_mask.width.toDouble(), _mask.height.toDouble());
      final scale = (rect.width / patternSize.width).clamp(
        rect.height / patternSize.height,
        double.infinity,
      );
      final cover = Alignment.center.inscribe(patternSize * scale, rect);
      _shader
        ..setFloat(0, cover.left)
        ..setFloat(1, cover.top)
        ..setFloat(2, 1 / cover.width)
        ..setFloat(3, 1 / cover.height);
    }
    if (_atlas != atlas) {
      _atlas = atlas;
      _shader
        ..setImageSampler(0, atlas, filterQuality: FilterQuality.low)
        ..setFloat(4, 1 / atlas.width)
        ..setFloat(5, 1 / atlas.height);
      _paint.shader = _shader;
    }
    _shader
      ..setFloat(6, first.dx)
      ..setFloat(7, first.dy)
      ..setFloat(8, next.dx)
      ..setFloat(9, next.dy)
      ..setFloat(10, progress)
      ..setFloat(11, negativeIntensity);
    canvas.drawRect(rect, _paint);
  }

  void dispose() {
    _shader.dispose();
    _mask.dispose();
  }
}
