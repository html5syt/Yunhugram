import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

/// 行加入列表后才监听图片。图片可用时只重画当前行，不重新排版。
class TgCellImage {
  TgCellImage(this.repaint);

  final VoidCallback repaint;
  ImageStream? _stream;
  ImageInfo? _frame;
  bool _failed = false;

  /// 借用当前帧。需要跨帧持有时，由调用方复制句柄。
  ui.Image? get image => _frame?.image;
  bool get failed => _failed;

  late final _listener = ImageStreamListener(_onImage, onError: _onError);

  bool bind(ImageProvider? provider, ImageConfiguration configuration) {
    final stream = provider?.resolve(configuration);
    if (stream?.key == _stream?.key) return false;
    unbind();
    _stream = stream;
    stream?.addListener(_listener);
    return true;
  }

  void _onImage(ImageInfo frame, bool synchronous) {
    _failed = false;
    _frame?.dispose();
    _frame = frame;
    if (!synchronous) repaint();
  }

  void _onError(Object error, StackTrace? stackTrace) {
    if (_failed) return;
    _failed = true;
    repaint();
  }

  bool paint(
    Canvas canvas,
    Rect rect, {
    bool oval = false,
    Color? tint,
    BoxFit? fit,
  }) {
    final frame = _frame;
    if (frame == null) return false;
    if (oval) {
      canvas.save();
      canvas.clipRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(rect.width / 2)),
      );
    }
    paintImage(
      canvas: canvas,
      rect: rect,
      image: frame.image,
      fit: fit ?? (oval ? BoxFit.cover : BoxFit.contain),
      filterQuality: FilterQuality.low,
      colorFilter: tint == null
          ? null
          : ColorFilter.mode(tint, BlendMode.srcIn),
    );
    if (oval) canvas.restore();
    return true;
  }

  void unbind() {
    _stream?.removeListener(_listener);
    _stream = null;
    _frame?.dispose();
    _frame = null;
    _failed = false;
  }
}
