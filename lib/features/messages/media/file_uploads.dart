import 'package:flutter/foundation.dart';

import '../attachment_kind.dart';

/// 单个正在上传的附件进度状态。
typedef ChatFileUploadState = ({
  String id,
  ChatAttachmentKind kind,
  String localPath,
  String name,
  int sent,
  int total,
  bool failed,
});

/// 集中管理聊天中正在上传的图片、视频和文件进度，供气泡实时绘制 Telegram 圆形进度环。
class ChatFileUploads {
  ChatFileUploads._();
  static final instance = ChatFileUploads._();

  final _states = <String, ChatFileUploadState>{};
  final _listeners = <String, Set<VoidCallback>>{};

  ChatFileUploadState? stateOf(String? uploadId) =>
      uploadId == null ? null : _states[uploadId];

  void subscribe(String uploadId, VoidCallback listener) {
    (_listeners[uploadId] ??= <VoidCallback>{}).add(listener);
  }

  void unsubscribe(String uploadId, VoidCallback listener) {
    final set = _listeners[uploadId];
    if (set == null) return;
    set.remove(listener);
    if (set.isEmpty) _listeners.remove(uploadId);
  }

  void start({
    required String id,
    required ChatAttachmentKind kind,
    required String localPath,
    required String name,
    required int total,
  }) {
    _emit(id, (
      id: id,
      kind: kind,
      localPath: localPath,
      name: name,
      sent: 0,
      total: total,
      failed: false,
    ));
  }

  void update(String id, int sent, int total) {
    final prev = _states[id];
    if (prev == null) return;
    _emit(id, (
      id: prev.id,
      kind: prev.kind,
      localPath: prev.localPath,
      name: prev.name,
      sent: sent,
      total: total > 0 ? total : prev.total,
      failed: false,
    ));
  }

  void markFailed(String id) {
    final prev = _states[id];
    if (prev == null) return;
    _emit(id, (
      id: prev.id,
      kind: prev.kind,
      localPath: prev.localPath,
      name: prev.name,
      sent: prev.sent,
      total: prev.total,
      failed: true,
    ));
  }

  void finish(String id) {
    _states.remove(id);
    final list = _listeners[id]?.toList(growable: false);
    if (list == null) return;
    for (final cb in list) {
      cb();
    }
  }

  void _emit(String id, ChatFileUploadState next) {
    _states[id] = next;
    final list = _listeners[id]?.toList(growable: false);
    if (list == null) return;
    for (final cb in list) {
      cb();
    }
  }
}
