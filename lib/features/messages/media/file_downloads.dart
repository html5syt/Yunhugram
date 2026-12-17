import 'dart:async';
import 'dart:io';
import 'dart:ui';

import 'package:file_selector/file_selector.dart';

import '../attachment_kind.dart';
import 'export.dart';
import 'transfer.dart';

/// 文件气泡内嵌下载的当前阶段。
enum ChatFileDownloadPhase { idle, downloading, done, failed }

/// 单个文件气泡的下载状态与已接收字节数。
typedef ChatFileDownloadState = ({
  ChatFileDownloadPhase phase,
  int received,
  int total,
  String? path,
});

/// 管理消息列表中各文件附件的下载进度与保存路径：
/// 桌面端点击文件立即弹出系统保存位置选择框并直接写入目标文件，不经本地临时目录二次复制，也不弹额外预览框。
class ChatFileDownloads {
  ChatFileDownloads._();

  static final instance = ChatFileDownloads._();

  final _states = <Uri, ChatFileDownloadState>{};
  final _transfers = <Uri, ChatMediaTransfer>{};
  final _partialFiles = <Uri, File>{};
  final _listeners = <Uri, Set<VoidCallback>>{};

  ChatFileDownloadState stateOf(Uri uri) =>
      _states[uri] ??
      (
        phase: ChatFileDownloadPhase.idle,
        received: 0,
        total: 0,
        path: null,
      );

  void subscribe(Uri uri, VoidCallback listener) {
    (_listeners[uri] ??= <VoidCallback>{}).add(listener);
  }

  void unsubscribe(Uri uri, VoidCallback listener) {
    final set = _listeners[uri];
    if (set == null) return;
    set.remove(listener);
    if (set.isEmpty) _listeners.remove(uri);
  }

  void _emit(Uri uri, ChatFileDownloadState next) {
    _states[uri] = next;
    final list = _listeners[uri]?.toList(growable: false);
    if (list == null) return;
    for (final cb in list) {
      cb();
    }
  }

  /// 取消正在进行的文件下载，清理未完成的残留文件并恢复初始状态。
  void cancel(Uri uri) {
    final transfer = _transfers.remove(uri);
    final partial = _partialFiles.remove(uri);
    transfer?.close();
    if (partial != null) {
      unawaited(_deleteQuietly(partial));
    }
    _emit(uri, (
      phase: ChatFileDownloadPhase.idle,
      received: 0,
      total: 0,
      path: null,
    ));
  }

  /// 点击文件气泡按钮：
  /// - 下载中点击：立即取消；
  /// - 已完成且文件存在：直接在系统文件管理器定位，不弹出多余预览窗；
  /// - 未下载或失败：桌面端直接询问保存路径并流式直写目标路径。
  Future<String?> activate(ChatMedia media) async {
    final uri = media.uri;
    if (uri == null) return null;
    final current = stateOf(uri);
    if (current.phase == ChatFileDownloadPhase.downloading) {
      cancel(uri);
      return null;
    }
    if (current.phase == ChatFileDownloadPhase.done && current.path != null) {
      if (await File(current.path!).exists()) {
        await revealChatMedia(current.path!);
        return current.path;
      }
    }
    final mobile = Platform.isAndroid || Platform.isIOS;
    final suggested = chatMediaFilename(media);
    File? targetFile;
    if (!mobile) {
      final location = await getSaveLocation(suggestedName: suggested);
      if (location == null || location.path.isEmpty) return null;
      targetFile = File(location.path);
    }
    final transfer = ChatMediaTransfer();
    _transfers[uri] = transfer;
    final expectedTotal = media.bytes > 0 ? media.bytes : 0;
    _emit(uri, (
      phase: ChatFileDownloadPhase.downloading,
      received: 0,
      total: expectedTotal,
      path: null,
    ));
    try {
      if (targetFile != null) {
        _partialFiles[uri] = targetFile;
        await transfer.save(
          uri,
          targetFile,
          (_) {},
          onBytes: (received, total) {
            if (_transfers[uri] != transfer) return;
            final knownTotal = total > 0 ? total : expectedTotal;
            _emit(uri, (
              phase: ChatFileDownloadPhase.downloading,
              received: received,
              total: knownTotal,
              path: null,
            ));
          },
        );
        if (_transfers[uri] != transfer) return null;
        _transfers.remove(uri);
        _partialFiles.remove(uri);
        transfer.close();
        final finalLen = await targetFile.length();
        _emit(uri, (
          phase: ChatFileDownloadPhase.done,
          received: finalLen,
          total: finalLen,
          path: targetFile.path,
        ));
        return targetFile.path;
      }

      final saved = await exportChatMedia(
        transfer,
        media,
        const Rect.fromLTWH(0, 0, 1, 1),
        (fraction) {
          if (_transfers[uri] != transfer) return;
          final received = fraction != null && expectedTotal > 0
              ? (fraction * expectedTotal).round()
              : 0;
          _emit(uri, (
            phase: ChatFileDownloadPhase.downloading,
            received: received,
            total: expectedTotal,
            path: null,
          ));
        },
      );
      if (_transfers[uri] != transfer) return null;
      _transfers.remove(uri);
      transfer.close();
      if (saved == null) {
        _emit(uri, (
          phase: ChatFileDownloadPhase.idle,
          received: 0,
          total: expectedTotal,
          path: null,
        ));
        return null;
      }
      _emit(uri, (
        phase: ChatFileDownloadPhase.done,
        received: expectedTotal,
        total: expectedTotal,
        path: saved.path,
      ));
      return saved.path;
    } catch (_) {
      final partial = _partialFiles.remove(uri);
      if (partial != null) {
        unawaited(_deleteQuietly(partial));
      }
      if (_transfers[uri] == transfer) {
        _transfers.remove(uri);
        transfer.close();
        _emit(uri, (
          phase: ChatFileDownloadPhase.failed,
          received: 0,
          total: expectedTotal,
          path: null,
        ));
      }
      return null;
    }
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
