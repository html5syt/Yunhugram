import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// 暂停时先结束当前 AAC 段，得到可播放的 M4A。
class ChatVoiceSegments {
  static const _channel = MethodChannel('yunhugram/voice');
  // 续录后的 AAC 封装目前由 Android 平台层提供。
  static bool get canPreview => defaultTargetPlatform == TargetPlatform.android;
  static const _config = RecordConfig(
    encoder: AudioEncoder.aacLc,
    numChannels: 1,
    sampleRate: 44100,
    bitRate: 64000,
  );

  Directory? _directory;
  String? _ready;
  int _serial = 0;

  String? get ready => _ready;

  String _path(int id) => '${_directory!.path}${Platform.pathSeparator}$id.m4a';

  Future<void> start(AudioRecorder recorder) async {
    _directory ??= await (await getTemporaryDirectory()).createTemp(
      'yunhugram-voice-',
    );
    await recorder.start(_config, path: _path(++_serial));
  }

  Future<String> seal(AudioRecorder recorder) async {
    final segment = await recorder.stop();
    if (segment == null) throw const FileSystemException('录音没有输出文件');
    final previous = _ready;
    if (previous == null) return _ready = segment;
    final output = _path(++_serial);
    await _channel.invokeMethod<void>('join', {
      'previous': previous,
      'segment': segment,
      'output': output,
    });
    _ready = output;
    await _delete(previous);
    await _delete(segment);
    return output;
  }

  Future<String> trim(double left, double right) async {
    final previous = _ready!;
    final output = _path(++_serial);
    await _channel.invokeMethod<void>('trim', {
      'previous': previous,
      'output': output,
      'left': left,
      'right': right,
    });
    _ready = output;
    await _delete(previous);
    return output;
  }

  Future<void> _delete(String path) async {
    try {
      await File(path).delete();
    } on FileSystemException {
      // 系统会清理缓存目录中未能移除的文件。
    }
  }

  Future<void> clear() async {
    final directory = _directory;
    _directory = null;
    _ready = null;
    if (directory == null) return;
    _serial = 0;
    try {
      await for (final entry in directory.list(followLinks: false)) {
        await _delete(entry.path);
      }
      await directory.delete();
    } on FileSystemException {
      // 系统会清理缓存目录中未能移除的文件。
    }
  }
}
