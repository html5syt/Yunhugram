import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

/// 从 MP4/M4A 音频的 `stsz` 帧大小表提取真实语音包络波形并按地址缓存。
///
/// 变码率 AAC 每帧字节数直接反映语音能量起伏，无需平台解码即可在全平台快速生成真实波形。
class VoiceWaveformCache {
  VoiceWaveformCache._();

  static final instance = VoiceWaveformCache._();
  static const int barCount = 48;
  static const int _maxDownloadBytes = 4 * 1024 * 1024;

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
      final bars = extractFromMp4Bytes(bytes);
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
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.getUrl(uri);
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
      // 轻度抬升语音中低段细节，使视觉起伏贴近 Telegram 原版。
      final normalized = ((out[i] - minVal) / span).clamp(0.0, 1.0);
      out[i] = math.pow(normalized, 0.78).toDouble();
    }
    return out;
  }

  static List<int>? _readStszSizes(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    return _scanBoxes(data, 0, bytes.length);
  }

  static const _containers = {'moov', 'trak', 'mdia', 'minf', 'stbl'};

  static List<int>? _scanBoxes(ByteData data, int start, int end) {
    var offset = start;
    while (offset + 8 <= end) {
      var size = data.getUint32(offset);
      final type = String.fromCharCodes([
        data.getUint8(offset + 4),
        data.getUint8(offset + 5),
        data.getUint8(offset + 6),
        data.getUint8(offset + 7),
      ]);
      var header = 8;
      if (size == 1) {
        if (offset + 16 > end) return null;
        size = data.getUint64(offset + 8);
        header = 16;
      } else if (size == 0) {
        size = end - offset;
      }
      if (size < header || offset + size > end) return null;
      final bodyStart = offset + header;
      final boxEnd = offset + size;
      if (type == 'stsz') {
        // version(1) + flags(3) + sampleSize(4) + sampleCount(4)
        if (bodyStart + 12 > boxEnd) return null;
        final fixedSize = data.getUint32(bodyStart + 4);
        final count = data.getUint32(bodyStart + 8);
        if (count == 0) return null;
        if (fixedSize > 0) {
          return List<int>.filled(math.min(count, 4096), fixedSize);
        }
        final tableStart = bodyStart + 12;
        final available = (boxEnd - tableStart) ~/ 4;
        final actual = math.min(count, available);
        if (actual <= 0) return null;
        return List<int>.generate(
          actual,
          (i) => data.getUint32(tableStart + i * 4),
          growable: false,
        );
      }
      if (_containers.contains(type)) {
        final found = _scanBoxes(data, bodyStart, boxEnd);
        if (found != null) return found;
      }
      offset = boxEnd;
    }
    return null;
  }
}
