import 'package:flutter/painting.dart';

/// 云湖头像统一按绘制尺寸和屏幕密度解码，复用 Flutter 图片缓存。
ImageProvider? peerAvatarImage(String url, double size, double density) {
  if (url.isEmpty) return null;
  final pixels = (size * density).round();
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
