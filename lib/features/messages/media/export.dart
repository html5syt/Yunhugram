import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../attachment_kind.dart';
import 'transfer.dart';

const _downloads = MethodChannel('yunhugram/downloads');

/// 桌面选择保存位置。Android 写入下载目录，iOS 由系统提供存储位置。
Future<bool> exportChatMedia(
  ChatMediaTransfer transfer,
  ChatMedia media,
  Rect origin,
  void Function(double?) progress,
) async {
  final name = chatMediaFilename(media);
  final mobile = Platform.isAndroid || Platform.isIOS;
  final location = mobile ? null : await getSaveLocation(suggestedName: name);
  if (!mobile && location == null) return false;
  final parent = location == null
      ? await getTemporaryDirectory()
      : File(location.path).parent;
  final folder = await parent.createTemp('.yunhugram-download-');
  final file = File('${folder.path}${Platform.pathSeparator}$name');
  try {
    await transfer.save(media.uri!, file, progress);
    if (location != null) {
      await file.rename(location.path);
      return true;
    }
    if (Platform.isAndroid) {
      try {
        await _downloads.invokeMethod<void>('save', {'path': file.path});
        return true;
      } on MissingPluginException {
        // 旧版 Android 由系统分享面板提供保存位置。
      }
    }
    final result = await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], sharePositionOrigin: origin),
    );
    if (result.status == ShareResultStatus.unavailable) {
      throw PlatformException(code: 'save-unavailable');
    }
    return result.status == ShareResultStatus.success;
  } finally {
    try {
      final remaining = File(file.path);
      if (await remaining.exists()) await remaining.delete();
      await folder.delete();
    } on FileSystemException {
      // 清理失败不影响已经保存的文件。
    }
  }
}
