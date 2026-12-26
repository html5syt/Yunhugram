import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/client.dart';

/// 全局通话录制后台合并任务管理器：
/// 监听 Rust 后台流式合并线程推送的实时进度，支持暂停、继续、取消与收起到贴边悬浮窗。
class RecordingMergeManager extends ChangeNotifier {
  RecordingMergeManager._();

  static final RecordingMergeManager instance = RecordingMergeManager._();

  CoreClient? _client;
  StreamSubscription<Map<String, dynamic>>? _sub;
  Timer? _pollTimer;
  bool _polling = false;

  String _jobId = '';
  String _manifestPath = '';
  String _outputPath = '';
  String _format = 'mp4';
  bool _singleTrack = true;
  String _state = 'idle'; // idle | running | paused | completed | cancelled | failed
  double _progress = 0.0;
  int _currentMs = 0;
  int _totalMs = 0;
  String _error = '';
  bool _minimized = false;

  CoreClient? get client => _client;
  String get jobId => _jobId;
  String get manifestPath => _manifestPath;
  String get outputPath => _outputPath;
  String get format => _format;
  bool get singleTrack => _singleTrack;
  String get state => _state;
  double get progress => _progress;
  int get currentMs => _currentMs;
  int get totalMs => _totalMs;
  String get error => _error;
  bool get minimized => _minimized;

  bool get isRunning => _state == 'running';
  bool get isPaused => _state == 'paused';
  bool get isActive => _state == 'running' || _state == 'paused';
  bool get hasJob => _state != 'idle';
  bool get showFloatingOverlay => _minimized && hasJob;

  void attachClient(CoreClient client) {
    if (identical(_client, client)) return;
    _sub?.cancel();
    _client = client;
    _sub = client.updates.listen(_handleUpdate);
  }

  void _handleUpdate(Map<String, dynamic> event) {
    if (event['@type'] != 'recordingMergeProgress') return;
    _applySnapshot(event);
  }

  void _ensurePolling() {
    if (!isActive) {
      _pollTimer?.cancel();
      _pollTimer = null;
      return;
    }
    _pollTimer ??= Timer.periodic(const Duration(milliseconds: 400), (_) {
      unawaited(_pollOnce());
    });
  }

  Future<void> _pollOnce() async {
    if (_polling || !isActive) return;
    final c = _client;
    if (c == null) return;
    _polling = true;
    try {
      final res = await c.request('callRecordMergeStatus', const {});
      if (res['state'] is String && res['state'] != 'idle') {
        _applySnapshot(res);
      }
    } catch (_) {
    } finally {
      _polling = false;
    }
  }

  void _applySnapshot(Map<String, dynamic> data) {
    final nextState = (data['state'] as String?) ?? _state;
    if (nextState == 'idle' && _state == 'idle') return;
    _jobId = (data['jobId'] as String?) ?? _jobId;
    _manifestPath = (data['manifestPath'] as String?) ?? _manifestPath;
    _outputPath = (data['outputPath'] as String?) ?? _outputPath;
    _format = (data['format'] as String?) ?? _format;
    if (data['singleTrack'] is bool) _singleTrack = data['singleTrack'] as bool;
    _state = nextState;
    _progress = ((data['progress'] as num?)?.toDouble() ?? _progress).clamp(0.0, 1.0);
    _currentMs = (data['currentMs'] as num?)?.toInt() ?? _currentMs;
    _totalMs = (data['totalMs'] as num?)?.toInt() ?? _totalMs;
    _error = (data['error'] as String?) ?? '';
    _ensurePolling();
    notifyListeners();
  }

  /// 启动后台异步合并（立即返回，不阻塞界面且不受请求超时影响）。
  Future<bool> startMerge({
    required CoreClient client,
    required String manifestPath,
    required String format,
    required bool singleTrack,
    required String resolution,
    int fps = 60,
    bool startMinimized = false,
  }) async {
    attachClient(client);
    _manifestPath = manifestPath;
    _format = format;
    _singleTrack = singleTrack;
    _state = 'running';
    _error = '';
    _outputPath = '';
    _progress = 0.0;
    _currentMs = 0;
    _totalMs = 0;
    _minimized = startMinimized;
    notifyListeners();
    try {
      final res = await client.request('callRecordMergeStart', {
        'manifestPath': manifestPath,
        'format': format,
        'singleTrack': singleTrack,
        'resolution': resolution,
        'fps': fps,
      });
      _applySnapshot(res);
      return true;
    } catch (e) {
      _state = 'failed';
      _error = '$e';
      notifyListeners();
      return false;
    }
  }

  Future<void> pause() async {
    final c = _client;
    if (c == null || !isRunning) return;
    try {
      final res = await c.request('callRecordMergePause', const {});
      _applySnapshot(res);
    } catch (_) {}
  }

  Future<void> resume() async {
    final c = _client;
    if (c == null || !isPaused) return;
    try {
      final res = await c.request('callRecordMergeResume', const {});
      _applySnapshot(res);
    } catch (_) {}
  }

  Future<void> cancel() async {
    final c = _client;
    if (c == null || !isActive) return;
    try {
      final res = await c.request('callRecordMergeCancel', const {});
      _applySnapshot(res);
    } catch (_) {}
  }

  void minimizeToFloating() {
    if (!hasJob) return;
    _minimized = true;
    notifyListeners();
  }

  void restoreFromFloating() {
    _minimized = false;
    notifyListeners();
  }

  void clearFinished() {
    if (isActive) return;
    _state = 'idle';
    _jobId = '';
    _outputPath = '';
    _error = '';
    _progress = 0.0;
    _currentMs = 0;
    _totalMs = 0;
    _minimized = false;
    notifyListeners();
  }

  @visibleForTesting
  void resetForTest() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _polling = false;
    _sub?.cancel();
    _sub = null;
    _client = null;
    _jobId = '';
    _manifestPath = '';
    _outputPath = '';
    _state = 'idle';
    _progress = 0.0;
    _currentMs = 0;
    _totalMs = 0;
    _error = '';
    _minimized = false;
    notifyListeners();
  }
}
