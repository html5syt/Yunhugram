import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../attachment_kind.dart';
import 'transfer.dart';

const _downloads = MethodChannel('yunhugram/downloads');

/// 分享完成时可能拿不到最终保存位置。
typedef SavedChatMedia = ({String? path, String? androidUri});

/// 桌面选择保存位置。Android 保存到相册或下载目录，iOS 由系统提供存储位置。
Future<SavedChatMedia?> exportChatMedia(
  ChatMediaTransfer transfer,
  ChatMedia media,
  Rect origin,
  void Function(double?) progress, {
  bool toGallery = false,
}) async {
  final name = chatMediaFilename(media);
  final mobile = Platform.isAndroid || Platform.isIOS;
  final location = mobile ? null : await getSaveLocation(suggestedName: name);
  if (!mobile && location == null) return null;
  final parent = location == null
      ? await getTemporaryDirectory()
      : File(location.path).parent;
  final folder = await parent.createTemp('.yunhugram-download-');
  final file = File('${folder.path}${Platform.pathSeparator}$name');
  try {
    final mime = await transfer.save(media.uri!, file, progress);
    if (location != null) {
      await file.rename(location.path);
      return (path: location.path, androidUri: null);
    }
    if (Platform.isAndroid) {
      try {
        final uri = await _downloads.invokeMethod<String>('save', {
          'path': file.path,
          'gallery': toGallery,
          'mime': mime,
        });
        return (path: null, androidUri: uri);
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
    return result.status == ShareResultStatus.success
        ? (path: null, androidUri: null)
        : null;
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

/// 只定位桌面已保存的文件，不运行下载内容。
Future<bool> revealChatMedia(String path) async {
  final file = File(path).absolute;
  if (!await file.exists()) return false;
  if (Platform.isWindows) {
    await Process.start('explorer.exe', [
      '/select,${file.path}',
    ], mode: ProcessStartMode.detached);
    return true;
  }
  if (Platform.isMacOS) {
    return await Process.run('/usr/bin/open', [
      '-R',
      file.path,
    ]).then((result) => result.exitCode == 0);
  }
  return launchUrl(file.parent.uri, mode: LaunchMode.externalApplication);
}

/// Android 只在用户点击后，把已保存的文件交给系统查看器或外部播放器。
Future<bool> viewSavedChatMedia(String uri, {String? mime}) async =>
    await _downloads.invokeMethod<bool>('view', {
      'uri': uri,
      if (mime != null && mime.isNotEmpty) 'mime': mime,
    }) ??
    false;
/// 使用系统关联的外部程序（如外部音频播放器）打开本地文件。
Future<bool> openChatMediaExternally(String path) async {
  final file = File(path).absolute;
  if (!await file.exists()) return false;
  if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
    return launchUrl(file.uri, mode: LaunchMode.externalApplication);
  }
  return false;
}

/// 下载并直接使用系统外部播放器打开音频文件。
Future<SavedChatMedia?> openChatAudioExternally(
  ChatMediaTransfer transfer,
  ChatMedia media,
  Rect origin,
  void Function(double?) progress,
) async {
  final name = chatMediaFilename(media);
  if (Platform.isAndroid) {
    final saved = await exportChatMedia(
      transfer,
      media,
      origin,
      progress,
      toGallery: false,
    );
    final uri = saved?.androidUri;
    if (uri != null) {
      await viewSavedChatMedia(uri, mime: 'audio/*');
    }
    return saved;
  }
  final temp = await getTemporaryDirectory();
  final dir = Directory('${temp.path}${Platform.pathSeparator}yunhugram_audio_open');
  if (!await dir.exists()) await dir.create(recursive: true);
  final hash = (media.uri?.toString() ?? name).hashCode.toUnsigned(32).toRadixString(16);
  final file = File('${dir.path}${Platform.pathSeparator}${hash}_$name');
  if (!await file.exists() || await file.length() == 0) {
    await transfer.save(media.uri!, file, progress);
  }
  if (Platform.isIOS) {
    final result = await SharePlus.instance.share(
      ShareParams(files: [XFile(file.path)], sharePositionOrigin: origin),
    );
    return result.status == ShareResultStatus.success
        ? (path: file.path, androidUri: null)
        : null;
  }
  final opened = await openChatMediaExternally(file.path);
  return opened ? (path: file.path, androidUri: null) : null;
}

