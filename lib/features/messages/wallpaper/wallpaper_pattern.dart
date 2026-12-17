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
  static const _maxMaskWidth = 720;
  static Future<ui.FragmentProgram>? _programFuture;
  static ui.FragmentProgram? _cachedProgram;
  static Future<ui.Image>? _maskFuture;
  static ui.Image? _cachedMask;
  static int? _cachedWidth;

  final ui.FragmentShader _shader;
  final ui.Image _mask;
  final _paint = Paint();
  Rect? _rect;
  ui.Image? _atlas;

  /// 返回已缓存的图案对象（若已预热完成则可直接同步复用，消除竖屏进入聊天时的首帧卡顿）。
  static WallpaperPattern? cached() {
    final program = _cachedProgram;
    final mask = _cachedMask;
    if (program == null || mask == null) return null;
    return WallpaperPattern(program, mask);
  }

  /// 后台预热着色器与图案遮罩。
  static Future<void> warmUp(int width) async {
    try {
      final pattern = await load(width);
      pattern.dispose();
    } catch (_) {}
  }

  /// 按屏幕短边把矢量图案画成透明度遮罩并全局复用，换色时只更新渐变位置。
  static Future<WallpaperPattern> load(int width) async {
    final targetWidth = width.clamp(240, _maxMaskWidth);
    final program = _cachedProgram ??
        await (_programFuture ??= ui.FragmentProgram.fromAsset(asset).then((p) {
          _cachedProgram = p;
          return p;
        }));
    ui.Image mask;
    if (_cachedMask != null && _cachedWidth == targetWidth) {
      mask = _cachedMask!;
    } else {
      final pending = _maskFuture;
      if (pending != null && _cachedWidth == targetWidth) {
        mask = await pending;
      } else {
        _cachedWidth = targetWidth;
        final future = _rasterizeMask(targetWidth).then((img) {
          _cachedMask = img;
          return img;
        });
        _maskFuture = future;
        mask = await future;
      }
    }
    return WallpaperPattern(program, mask);
  }

  static Future<ui.Image> _rasterizeMask(int width) async {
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
      return await picture.toImage(
        width,
        (artwork.size.height * scale).floor().clamp(1, 4096),
      );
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
  }
}
