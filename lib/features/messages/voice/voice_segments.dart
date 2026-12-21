import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'desktop_audio.dart';

/// 续录与裁剪在隔离目录内完成。Windows 优先使用 WAV 录音以确保各类麦克风稳定输出音频。
class ChatVoiceSegments {
  static const _channel = MethodChannel('yunhugram/voice');

  static bool get isWindows =>
      Platform.isWindows && defaultTargetPlatform == TargetPlatform.windows;

  static bool get canPreview =>
      defaultTargetPlatform == TargetPlatform.android || isWindows;

  static List<({RecordConfig config, String ext})> get _candidates => isWindows
      ? const [
          (
            config: RecordConfig(
              encoder: AudioEncoder.wav,
              numChannels: 1,
              sampleRate: 16000,
            ),
            ext: 'wav',
          ),
          (
            config: RecordConfig(
              encoder: AudioEncoder.wav,
              numChannels: 1,
              sampleRate: 44100,
            ),
            ext: 'wav',
          ),
          (
            config: RecordConfig(
              encoder: AudioEncoder.aacLc,
              numChannels: 1,
              sampleRate: 44100,
              bitRate: 64000,
            ),
            ext: 'm4a',
          ),
        ]
      : const [
          (
            config: RecordConfig(
              encoder: AudioEncoder.aacLc,
              numChannels: 1,
              sampleRate: 44100,
              bitRate: 64000,
              androidConfig: AndroidRecordConfig(manageBluetooth: false),
            ),
            ext: 'm4a',
          ),
          (
            config: RecordConfig(
              encoder: AudioEncoder.aacLc,
              numChannels: 2,
              sampleRate: 48000,
              bitRate: 96000,
              androidConfig: AndroidRecordConfig(manageBluetooth: false),
            ),
            ext: 'm4a',
          ),
          (
            config: RecordConfig(
              encoder: AudioEncoder.wav,
              numChannels: 1,
              sampleRate: 16000,
              androidConfig: AndroidRecordConfig(manageBluetooth: false),
            ),
            ext: 'wav',
          ),
        ];

  Directory? _directory;
  String? _ready;
  String _ext = 'm4a';
  int _serial = 0;
  bool _usingNativeWindows = false;
  bool get usingNativeWindows => _usingNativeWindows;

  String? get ready => _ready;

  String _path(int id, [String? ext]) =>
      '${_directory!.path}${Platform.pathSeparator}$id.${ext ?? _ext}';

  Future<void> start(AudioRecorder recorder, {String deviceId = ''}) async {
    _directory ??= await (await getTemporaryDirectory()).createTemp(
      'yunhugram-voice-',
    );
    if (isWindows) {
      final out = _path(++_serial, 'wav');
      final ok = await DesktopAudioCapture.startCapture(
        deviceId: deviceId,
        path: out,
      );
      if (ok) {
        _usingNativeWindows = true;
        _ext = 'wav';
        return;
      }
      _usingNativeWindows = false;
    }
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

  Future<void> cancelActive(AudioRecorder recorder) async {
    if (_usingNativeWindows) {
      _usingNativeWindows = false;
      await DesktopAudioCapture.cancelCapture();
      return;
    }
    if (await recorder.isRecording()) {
      await recorder.cancel();
    }
  }

  Future<String> seal(AudioRecorder recorder) async {
    String? segment;
    if (_usingNativeWindows) {
      _usingNativeWindows = false;
      final res = await DesktopAudioCapture.stopCapture();
      if (res != null && res.path.isNotEmpty && res.bytes > 0) {
        segment = res.path;
      }
    } else {
      segment = await recorder.stop();
    }
    if (segment == null) throw const FileSystemException('录音没有输出文件');
    final file = File(segment);
    final minBytes = _ext == 'wav' ? 44 : 0;
    if (!await file.exists() || await file.length() <= minBytes) {
      throw const FileSystemException('未录到有效语音内容');
    }
    final previous = _ready;
    if (previous == null) return _ready = segment;
    final output = _path(++_serial);
    if (_ext == 'wav') {
      await _joinWav(previous, segment, output);
    } else {
      await _remux(previous, output, segment: segment);
    }
    _ready = output;
    await _delete(previous);
    await _delete(segment);
    return output;
  }

  Future<String> trim(double left, double right) async {
    final previous = _ready!;
    final output = _path(++_serial);
    if (_ext == 'wav') {
      await _trimWav(previous, output, left, right);
    } else {
      await _remux(previous, output, left: left, right: right);
    }
    _ready = output;
    await _delete(previous);
    return output;
  }

  static Future<void> _joinWav(String a, String b, String output) async {
    final p1 = _readWav(await File(a).readAsBytes());
    final p2 = _readWav(await File(b).readAsBytes());
    final pcm = Uint8List(p1.pcm.length + p2.pcm.length)
      ..setRange(0, p1.pcm.length, p1.pcm)
      ..setRange(p1.pcm.length, p1.pcm.length + p2.pcm.length, p2.pcm);
    await File(output).writeAsBytes(
      _encodeWav(pcm, p1.sampleRate, p1.channels, p1.bitsPerSample),
      flush: true,
    );
  }

  static Future<void> _trimWav(
    String input,
    String output,
    double left,
    double right,
  ) async {
    final parsed = _readWav(await File(input).readAsBytes());
    final frameBytes = math.max(
      2,
      parsed.channels * (parsed.bitsPerSample ~/ 8),
    );
    final totalFrames = parsed.pcm.length ~/ frameBytes;
    final start = (left.clamp(0.0, 1.0) * totalFrames).floor();
    final end = math.max(
      start + 1,
      (right.clamp(0.0, 1.0) * totalFrames).ceil().clamp(1, totalFrames),
    );
    final sliced = Uint8List.sublistView(
      parsed.pcm,
      start * frameBytes,
      end * frameBytes,
    );
    await File(output).writeAsBytes(
      _encodeWav(sliced, parsed.sampleRate, parsed.channels, parsed.bitsPerSample),
      flush: true,
    );
  }

  static ({Uint8List pcm, int sampleRate, int channels, int bitsPerSample})
  _readWav(Uint8List bytes) {
    if (bytes.length < 44) throw const FileSystemException('语音文件不完整');
    final data = ByteData.sublistView(bytes);
    var offset = 12;
    var channels = 1;
    var sampleRate = 16000;
    var bitsPerSample = 16;
    while (offset + 8 <= bytes.length) {
      final id = String.fromCharCodes(bytes.sublist(offset, offset + 4));
      final size = data.getUint32(offset + 4, Endian.little);
      final body = offset + 8;
      if (id == 'fmt ' && body + 16 <= bytes.length) {
        channels = data.getUint16(body + 2, Endian.little);
        sampleRate = data.getUint32(body + 4, Endian.little);
        bitsPerSample = data.getUint16(body + 14, Endian.little);
      } else if (id == 'data') {
        final len = (size == 0 || size == 0xFFFFFFFF)
            ? (bytes.length - body)
            : math.min(size, bytes.length - body);
        return (
          pcm: Uint8List.sublistView(bytes, body, body + len),
          sampleRate: sampleRate,
          channels: channels,
          bitsPerSample: bitsPerSample,
        );
      }
      offset = body + size + (size.isOdd ? 1 : 0);
    }
    throw const FileSystemException('语音文件缺少音频数据');
  }

  static Uint8List _encodeWav(
    Uint8List pcm,
    int sampleRate,
    int channels,
    int bitsPerSample,
  ) {
    final byteRate = sampleRate * channels * (bitsPerSample ~/ 8);
    final blockAlign = channels * (bitsPerSample ~/ 8);
    final out = Uint8List(44 + pcm.length);
    final header = ByteData.sublistView(out, 0, 44);
    out.setRange(0, 4, 'RIFF'.codeUnits);
    header.setUint32(4, 36 + pcm.length, Endian.little);
    out.setRange(8, 12, 'WAVE'.codeUnits);
    out.setRange(12, 16, 'fmt '.codeUnits);
    header.setUint32(16, 16, Endian.little);
    header.setUint16(20, 1, Endian.little);
    header.setUint16(22, channels, Endian.little);
    header.setUint32(24, sampleRate, Endian.little);
    header.setUint32(28, byteRate, Endian.little);
    header.setUint16(32, blockAlign, Endian.little);
    header.setUint16(34, bitsPerSample, Endian.little);
    out.setRange(36, 40, 'data'.codeUnits);
    header.setUint32(40, pcm.length, Endian.little);
    out.setRange(44, 44 + pcm.length, pcm);
    return out;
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
