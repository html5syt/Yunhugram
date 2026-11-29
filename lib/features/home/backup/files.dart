import 'dart:convert';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:share_plus/share_plus.dart';

const _name = 'Yunhugram.yhbackup';
const _limit = 23 * 1024 * 1024;

/// 只向系统文件选择器和分享面板传递密文。
Future<String?> pickBackupFile() async {
  // Android 无法按自定义后缀筛选，文件内容由核心核验。
  final file = await openFile(
    acceptedTypeGroups: defaultTargetPlatform == TargetPlatform.android
        ? const []
        : const [
            XTypeGroup(
              label: 'Yunhugram',
              extensions: ['yhbackup'],
              uniformTypeIdentifiers: ['public.data'],
            ),
          ],
  );
  if (file == null) return null;
  if (await file.length() > _limit) throw const FormatException();
  final bytes = BytesBuilder(copy: false);
  await for (final chunk in file.openRead()) {
    if (bytes.length + chunk.length > _limit) throw const FormatException();
    bytes.add(chunk);
  }
  return utf8.decode(bytes.takeBytes());
}

Future<bool> saveBackupFile(String cipher, Rect origin) async {
  final file = XFile.fromData(
    utf8.encode(cipher),
    name: _name,
    mimeType: 'application/octet-stream',
  );
  if (defaultTargetPlatform == TargetPlatform.android ||
      defaultTargetPlatform == TargetPlatform.iOS) {
    final result = await SharePlus.instance.share(
      ShareParams(
        files: [file],
        fileNameOverrides: const [_name],
        sharePositionOrigin: origin,
      ),
    );
    return result.status == ShareResultStatus.success;
  }
  final location = await getSaveLocation(suggestedName: _name);
  if (location == null) return false;
  await file.saveTo(location.path);
  return true;
}
