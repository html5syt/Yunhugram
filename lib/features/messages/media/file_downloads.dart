import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../attachment_kind.dart';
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

/// 管理消息列表中各文件附件的下载进度与本地路径，供气泡内嵌进度按钮监听。
class ChatFileDownloads {
  ChatFileDownloads._();

  static final instance = ChatFileDownloads._();

  final _states = <Uri, ChatFileDownloadState>{};
  final _transfers = <Uri, ChatMediaTransfer>{};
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

  /// 取消正在进行的文件下载并恢复初始状态。
  void cancel(Uri uri) {
    final transfer = _transfers.remove(uri);
    transfer?.close();
    _emit(uri, (
      phase: ChatFileDownloadPhase.idle,
      received: 0,
      total: 0,
      path: null,
    ));
  }

  /// 点击文件气泡按钮：空闲或失败时开始下载，下载中取消，已完成则返回本地路径。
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
        return current.path;
      }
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
      final dir = await getTemporaryDirectory();
      final cacheDir = Directory('${dir.path}${Platform.pathSeparator}yh_files');
      if (!await cacheDir.exists()) {
        await cacheDir.create(recursive: true);
      }
      final safeName = _sanitizeFileName(
        media.name.isNotEmpty
            ? media.name
            : (uri.pathSegments.isNotEmpty ? uri.pathSegments.last : 'file.bin'),
      );
      final target =
          '${cacheDir.path}${Platform.pathSeparator}${uri.hashCode.abs()}_$safeName';
      final file = File(target);
      await transfer.save(uri, file, (fraction) {
        if (_transfers[uri] != transfer) return;
        final total = expectedTotal;
        final received = fraction != null && total > 0
            ? (fraction * total).round()
            : 0;
        _emit(uri, (
          phase: ChatFileDownloadPhase.downloading,
          received: received,
          total: total,
          path: null,
        ));
      });
      if (_transfers[uri] != transfer) return null;
      _transfers.remove(uri);
      transfer.close();
      _emit(uri, (
        phase: ChatFileDownloadPhase.done,
        received: await file.length(),
        total: await file.length(),
        path: file.path,
      ));
      return file.path;
    } catch (_) {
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

  static String _sanitizeFileName(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    return cleaned.isEmpty ? 'file.bin' : cleaned;
  }
}
