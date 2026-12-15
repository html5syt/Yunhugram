import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../attachment_kind.dart';
import '../media/transfer.dart';

/// 从语音文件提取真实语音包络波形并按地址缓存（支持 MP4/M4A `stsz`、WAV PCM 与通用能量估算）。
class VoiceWaveformCache {
  VoiceWaveformCache._();

  static final instance = VoiceWaveformCache._();
  static const int barCount = 48;
  static const int _maxDownloadBytes = 6 * 1024 * 1024;

  final _cache = <Uri, List<double>>{};
  final _pending = <Uri, Future<void>>{};
  final _listeners = <Uri, Set<VoidCallback>>{};

  /// 返回已缓存的归一化波形（0..1）；未就绪时返回 null。
  List<double>? peek(Uri uri) => _cache[uri];

  /// 订阅指定音频地址的波形就绪通知，并按需触发后台提取。
  void request(Uri uri, VoidCallback onReady) {
    if (_cache.containsKey(uri)) return;
    (_listeners[uri] ??= <VoidCallback>{}).add(onReady);
    _pending.putIfAbsent(uri, () => _load(uri));
  }

  /// 取消某地址的就绪监听，避免列表回收后回调已释放对象。
  void unsubscribe(Uri uri, VoidCallback onReady) {
    final set = _listeners[uri];
    if (set == null) return;
    set.remove(onReady);
    if (set.isEmpty) _listeners.remove(uri);
  }

  Future<void> _load(Uri uri) async {
    try {
      final bytes = await _fetchBytes(uri);
      if (bytes == null || bytes.isEmpty) return;
      final bars = extractFromAudioBytes(bytes);
      if (bars != null) {
        _cache[uri] = bars;
        final callbacks = _listeners.remove(uri)?.toList(growable: false);
        if (callbacks != null) {
          for (final cb in callbacks) {
            cb();
          }
        }
      }
    } catch (_) {
      // 网络或格式异常时保持基线波形，不阻断播放。
    } finally {
      _pending.remove(uri);
    }
  }

  Future<Uint8List?> _fetchBytes(Uri uri) async {
    if (uri.scheme == 'file') {
      final file = File.fromUri(uri);
      if (!await file.exists()) return null;
      return file.readAsBytes();
    }
    if (uri.scheme != 'http' && uri.scheme != 'https') return null;
    if (validChatMediaUri(uri)) {
      final transfer = ChatMediaTransfer();
      try {
        return await transfer.bytes(uri, limit: _maxDownloadBytes);
      } finally {
        transfer.close();
      }
    }
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(uri);
      chatMediaHeaders.forEach(req.headers.set);
      final res = await req.close().timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) return null;
      final builder = BytesBuilder(copy: false);
      var total = 0;
      await for (final chunk in res) {
        total += chunk.length;
        if (total > _maxDownloadBytes) return null;
        builder.add(chunk);
      }
      return builder.takeBytes();
    } finally {
      client.close(force: true);
    }
  }

  /// 按格式自动提取波形：优先解析 WAV PCM 与 MP4 `stsz`，其他编码使用字节能量包络。
  static List<double>? extractFromAudioBytes(
    Uint8List bytes, {
    int bars = barCount,
  }) {
    final wav = extractFromWavBytes(bytes, bars: bars);
    if (wav != null) return wav;
    final mp4 = extractFromMp4Bytes(bytes, bars: bars);
    if (mp4 != null) return mp4;
    if (bytes.length < 64) return null;
    final step = math.max(1, (bytes.length - 32) ~/ (bars * 4));
    final energy = <int>[];
    for (var i = 32; i < bytes.length; i += step) {
      final end = math.min(bytes.length, i + step);
      var acc = 0;
      for (var j = i; j < end; j++) {
        acc += (bytes[j] - 128).abs();
      }
      energy.add(acc ~/ math.max(1, end - i));
    }
    return energy.isEmpty ? null : bucketWaveform(energy, bars: bars);
  }

  /// 解析 WAV 16 位 PCM 音频数据块，按分段均方根计算真实响度波形。
  static List<double>? extractFromWavBytes(
    Uint8List bytes, {
    int bars = barCount,
  }) {
    if (bytes.length < 44) return null;
    if (bytes[0] != 0x52 ||
        bytes[1] != 0x49 ||
        bytes[2] != 0x46 ||
        bytes[3] != 0x46 ||
        bytes[8] != 0x57 ||
        bytes[9] != 0x41 ||
        bytes[10] != 0x56 ||
        bytes[11] != 0x45) {
      return null;
    }
    final data = ByteData.sublistView(bytes);
    var offset = 12;
    var audioFormat = 1;
    var bitsPerSample = 16;
    int? dataStart;
    int dataLen = 0;
    while (offset + 8 <= bytes.length) {
      final id = String.fromCharCodes(bytes.sublist(offset, offset + 4));
      final size = data.getUint32(offset + 4, Endian.little);
      final body = offset + 8;
      if (id == 'fmt ' && body + 16 <= bytes.length) {
        audioFormat = data.getUint16(body, Endian.little);
        bitsPerSample = data.getUint16(body + 14, Endian.little);
      } else if (id == 'data') {
        dataStart = body;
        dataLen = (size == 0 || size == 0xFFFFFFFF)
            ? (bytes.length - body)
            : math.min(size, bytes.length - body);
        break;
      }
      offset = body + size + (size.isOdd ? 1 : 0);
    }
    final isPcm16 = audioFormat == 1 && bitsPerSample == 16;
    final isFloat32 = audioFormat == 3 && bitsPerSample == 32;
    if (dataStart == null || dataLen < 4 || (!isPcm16 && !isFloat32)) {
      return null;
    }
    final sampleBytes = isFloat32 ? 4 : 2;
    final sampleCount = dataLen ~/ sampleBytes;
    if (sampleCount < 2) return null;
    final out = List<double>.filled(bars, 0);
    var maxRms = 0.0;
    for (var i = 0; i < bars; i++) {
      final s0 = (i * sampleCount) ~/ bars;
      final s1 = math.max(s0 + 1, ((i + 1) * sampleCount) ~/ bars);
      final stride = math.max(1, (s1 - s0) ~/ 128);
      var sumSq = 0.0;
      var count = 0;
      for (var s = s0; s < s1 && s < sampleCount; s += stride) {
        final v = isFloat32
            ? data.getFloat32(dataStart + s * 4, Endian.little).clamp(-1.0, 1.0)
            : data.getInt16(dataStart + s * 2, Endian.little) / 32768.0;
        sumSq += v * v;
        count++;
      }
      final rms = count == 0 ? 0.0 : math.sqrt(sumSq / count);
      out[i] = rms;
      if (rms > maxRms) maxRms = rms;
    }
    if (maxRms <= 1e-5) return List<double>.filled(bars, 0.12);
    for (var i = 0; i < bars; i++) {
      out[i] = math.pow((out[i] / maxRms).clamp(0.0, 1.0), 0.7).toDouble();
    }
    return out;
  }

  /// 解析 MP4/M4A 字节流中的 `stsz` 原子，采样为固定数量的归一化柱状高度（0..1）。
  static List<double>? extractFromMp4Bytes(
    Uint8List bytes, {
    int bars = barCount,
  }) {
    final sizes = _readStszSizes(bytes);
    if (sizes == null || sizes.isEmpty) return null;
    return bucketWaveform(sizes, bars: bars);
  }

  /// 将任意长度的帧能量序列按分段均方根压缩并归一化到 0..1。
  static List<double> bucketWaveform(List<int> sizes, {int bars = barCount}) {
    final out = List<double>.filled(bars, 0);
    var minVal = double.infinity;
    var maxVal = 0.0;
    for (var i = 0; i < bars; i++) {
      final start = (i * sizes.length) ~/ bars;
      final end = math.max(start + 1, ((i + 1) * sizes.length) ~/ bars);
      var sum = 0.0;
      for (var j = start; j < end && j < sizes.length; j++) {
        sum += sizes[j];
      }
      final avg = sum / math.max(1, end - start);
      out[i] = avg;
      if (avg < minVal) minVal = avg;
      if (avg > maxVal) maxVal = avg;
    }
    final span = maxVal - minVal;
    if (span <= 1e-6) {
      return List<double>.filled(bars, maxVal > 0 ? 0.35 : 0.0);
    }
    for (var i = 0; i < bars; i++) {
      final normalized = ((out[i] - minVal) / span).clamp(0.0, 1.0);
      out[i] = math.pow(normalized, 0.72).toDouble();
    }
    return out;
  }

  static List<int>? _readStszSizes(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    for (var i = 4; i + 16 <= bytes.length; i++) {
      if (bytes[i] == 0x73 &&
          bytes[i + 1] == 0x74 &&
          bytes[i + 2] == 0x73 &&
          bytes[i + 3] == 0x7a) {
        final boxSize = data.getUint32(i - 4, Endian.big);
        if (boxSize < 20 || i - 4 + boxSize > bytes.length) continue;
        final uniformSize = data.getUint32(i + 8, Endian.big);
        final count = data.getUint32(i + 12, Endian.big);
        if (count == 0 || count > 200000) continue;
        if (uniformSize > 0) {
          return List<int>.filled(math.min(count, barCount), uniformSize);
        }
        final tableStart = i + 16;
        if (tableStart + count * 4 > i - 4 + boxSize) continue;
        final sizes = List<int>.filled(count, 0);
        for (var k = 0; k < count; k++) {
          sizes[k] = data.getUint32(tableStart + k * 4, Endian.big);
        }
        return sizes;
      }
    }
    return null;
  }
}
