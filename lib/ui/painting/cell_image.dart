import 'package:flutter/painting.dart';

/// 组件显示时才监听图片。图片可用时只重画，不重新排版。
class TgCellImage {
  TgCellImage(this.repaint);

  final VoidCallback repaint;
  ImageStream? _stream;
  ImageInfo? _frame;
  late final _listener = ImageStreamListener(_onImage, onError: (_, _) {});

  void bind(ImageProvider? provider, ImageConfiguration configuration) {
    final stream = provider?.resolve(configuration);
    if (stream?.key == _stream?.key) return;
    unbind();
    _stream = stream;
    stream?.addListener(_listener);
  }

  void _onImage(ImageInfo frame, bool synchronous) {
    _frame?.dispose();
    _frame = frame;
    if (!synchronous) repaint();
  }

  bool paint(Canvas canvas, Rect rect, {bool oval = false, Color? tint}) {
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
      fit: oval ? BoxFit.cover : BoxFit.contain,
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
  }
}

/// 按最大绘制尺寸读取云湖头像；缩小时沿用同一张图。
ImageProvider? tgAvatarProvider(
  String url,
  double size,
  ImageConfiguration configuration,
) {
  if (url.isEmpty) return null;
  final pixels = (size * (configuration.devicePixelRatio ?? 1)).round();
  return ResizeImage(
    NetworkImage(
      url.startsWith('https://') || url.startsWith('http://')
          ? url
          : 'https://chat-img.jwznb.com/$url',
      headers: const {'Referer': 'http://myapp.jwznb.com'},
    ),
    width: pixels,
    height: pixels,
    policy: ResizeImagePolicy.fit,
  );
}
