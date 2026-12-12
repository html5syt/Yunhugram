import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// 暂停时先结束当前 AAC 段，得到可播放的 M4A。
class ChatVoiceSegments {
  static const _channel = MethodChannel('yunhugram/voice');
  static bool get isWindows =>
      Platform.isWindows && defaultTargetPlatform == TargetPlatform.windows;
  static bool get canPreview =>
      defaultTargetPlatform == TargetPlatform.android || isWindows;
  static const _candidates = <({RecordConfig config, String ext})>[
    (
      config: RecordConfig(
        encoder: AudioEncoder.aacLc,
        numChannels: 1,
        sampleRate: 44100,
        bitRate: 64000,
      ),
      ext: 'm4a',
    ),
    (
      config: RecordConfig(
        encoder: AudioEncoder.aacLc,
        numChannels: 2,
        sampleRate: 48000,
        bitRate: 96000,
      ),
      ext: 'm4a',
    ),
    (
      config: RecordConfig(
        encoder: AudioEncoder.wav,
        numChannels: 1,
        sampleRate: 16000,
      ),
      ext: 'wav',
    ),
  ];

  Directory? _directory;
  String? _ready;
  String _ext = 'm4a';
  int _serial = 0;

  String? get ready => _ready;

  String _path(int id, [String? ext]) =>
      '${_directory!.path}${Platform.pathSeparator}$id.${ext ?? _ext}';

  Future<void> start(AudioRecorder recorder) async {
    _directory ??= await (await getTemporaryDirectory()).createTemp(
      'yunhugram-voice-',
    );
    Object? lastError;
    for (final candidate in _candidates) {
      try {
        final out = _path(++_serial, candidate.ext);
        await recorder.start(candidate.config, path: out);
        _ext = candidate.ext;
        return;
      } catch (e) {
        lastError = e;
      }
    }
    throw lastError ?? const FileSystemException('无法启动语音录制');
  }

  Future<String> seal(AudioRecorder recorder) async {
    final segment = await recorder.stop();
    if (segment == null) throw const FileSystemException('录音没有输出文件');
    final previous = _ready;
    if (previous == null) return _ready = segment;
    final output = _path(++_serial);
    await _remux(previous, output, segment: segment);
    _ready = output;
    await _delete(previous);
    await _delete(segment);
    return output;
  }

  Future<String> trim(double left, double right) async {
    final previous = _ready!;
    final output = _path(++_serial);
    await _remux(previous, output, left: left, right: right);
    _ready = output;
    await _delete(previous);
    return output;
  }

  static Future<void> _remux(
    String previous,
    String output, {
    String? segment,
    double left = 0,
    double right = 1,
  }) {
    if (isWindows) {
      return Isolate.run(
        () => _copyWindows(previous, segment, output, left, right),
      );
    }
    return _channel.invokeMethod<void>(segment == null ? 'trim' : 'join', {
      'previous': previous,
      'output': output,
      if (segment != null)
        'segment': segment
      else ...{
        'left': left,
        'right': right,
      },
    });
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

/// 在后台等待 Media Foundation 封装完成，不占用输入和绘制线程。
void _copyWindows(
  String previous,
  String? segment,
  String output,
  double left,
  double right,
) {
  final copy = DynamicLibrary.executable()
      .lookupFunction<
        Int32 Function(
          Pointer<Utf16>,
          Pointer<Utf16>,
          Pointer<Utf16>,
          Double,
          Double,
        ),
        int Function(
          Pointer<Utf16>,
          Pointer<Utf16>,
          Pointer<Utf16>,
          double,
          double,
        )
      >('yunhugram_copy_voice');
  using((arena) {
    final result = copy(
      previous.toNativeUtf16(allocator: arena),
      segment?.toNativeUtf16(allocator: arena) ?? nullptr.cast<Utf16>(),
      output.toNativeUtf16(allocator: arena),
      left,
      right,
    );
    if (result < 0) throw FileSystemException('无法处理语音文件', output);
  });
}
