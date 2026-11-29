import 'dart:math' as math;

import 'package:photo_manager/photo_manager.dart';

/// 缩略图保留原始比例，方形网格在绘制时居中裁切。
ThumbnailSize galleryThumbnailSize(AssetEntity asset, int limit) {
  final size = asset.orientatedSize;
  if (size.isEmpty) return ThumbnailSize.square(limit);
  final scale = math.min(1.0, limit / size.longestSide);
  return ThumbnailSize(
    math.max(1, (size.width * scale).round()),
    math.max(1, (size.height * scale).round()),
  );
}
