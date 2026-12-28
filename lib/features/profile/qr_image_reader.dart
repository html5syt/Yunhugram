import 'dart:math' as math;
import 'dart:typed_data' show Int8List;
import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:zxing2/qrcode.dart';

/// 只在本机读取用户选中的图片。缩小大图后在后台查找二维码。
Future<String?> readShareQr(XFile file) async {
  if (await file.length() > 20 * 1024 * 1024) return null;
  final buffer = await ui.ImmutableBuffer.fromUint8List(
    await file.readAsBytes(),
  );
  try {
    final descriptor = await ui.ImageDescriptor.encoded(buffer);
    try {
      final scale = math.min(
        1.0,
        1920 / math.max(descriptor.width, descriptor.height),
      );
      final codec = await descriptor.instantiateCodec(
        targetWidth: math.max(1, (descriptor.width * scale).round()),
        targetHeight: math.max(1, (descriptor.height * scale).round()),
      );
      try {
        final frame = await codec.getNextFrame();
        try {
          final pixels = await frame.image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          if (pixels == null) return null;
          return await compute(_decode, (
            frame.image.width,
            frame.image.height,
            pixels,
          ));
        } finally {
          frame.image.dispose();
        }
      } finally {
        codec.dispose();
      }
    } finally {
      descriptor.dispose();
    }
  } finally {
    buffer.dispose();
  }
}

/// 对实时摄像头采集的 RGBA 画面执行后台二维码识别。
Future<String?> decodeQrFromRgba(int width, int height, Uint8List rgba) {
  if (width <= 0 || height <= 0 || rgba.length < width * height * 4) {
    return Future.value(null);
  }
  final data = ByteData.sublistView(rgba);
  return compute(_decode, (width, height, data));
}

String? _decode((int, int, ByteData) image) {
  final (width, height, data) = image;
  final luminance = Int8List(width * height);
  for (var i = 0; i < luminance.length; i++) {
    final rgba = data.getUint32(i * 4);
    // 预乘色值加白底贡献；带透明留白的图片也能识别。
    luminance[i] =
        (((rgba >> 24) + 2 * (rgba >> 16 & 255) + (rgba >> 8 & 255)) ~/ 4) +
        255 -
        (rgba & 255);
  }
  final source = RGBLuminanceSource.crop(
    luminance,
    width,
    height,
    0,
    0,
    width,
    height,
  );
  for (final luminance in [source, source.invert()]) {
    try {
      return QRCodeReader()
          .decode(BinaryBitmap(HybridBinarizer(luminance)))
          .text;
    } on ReaderException {
      // 继续检查反色二维码。
    }
  }
  return null;
}
