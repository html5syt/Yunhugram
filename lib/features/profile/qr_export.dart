import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

const _fileName = 'Yunhugram-QR.png';
const _gallery = MethodChannel('yunhugram/gallery');

/// 桌面选择保存路径，移动端写入系统相册。
Future<bool> saveProfileQr(Uint8List png, Rect origin) async {
  switch (defaultTargetPlatform) {
    case TargetPlatform.android:
    case TargetPlatform.iOS:
      try {
        await _gallery.invokeMethod<void>('savePng', png);
        return true;
      } on MissingPluginException {
        // 旧版 Android 由系统分享面板提供保存或发送目标。
        await shareProfileQr(png, origin);
        return false;
      }
    default:
      final location = await getSaveLocation(suggestedName: _fileName);
      if (location == null) return false;
      await _file(png).saveTo(location.path);
      return true;
  }
}

Future<void> shareProfileQr(Uint8List png, Rect origin) async {
  if (defaultTargetPlatform == TargetPlatform.linux) {
    await saveProfileQr(png, origin);
    return;
  }
  final result = await SharePlus.instance.share(
    ShareParams(
      files: [_file(png)],
      fileNameOverrides: const [_fileName],
      sharePositionOrigin: origin,
    ),
  );
  if (result.status == ShareResultStatus.unavailable) {
    throw PlatformException(code: 'share-unavailable');
  }
}

XFile _file(Uint8List png) =>
    XFile.fromData(png, name: _fileName, mimeType: 'image/png');
