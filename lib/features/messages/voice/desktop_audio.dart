import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';

typedef DesktopAudioInput = ({String id, String name, bool isDefault});

/// Windows 桌面端原生 WASAPI 麦克风枚举、录音与实时电平采集通道。
abstract final class DesktopAudioCapture {
  static const _channel = MethodChannel('yunhugram/desktop_audio');

  static bool get supported =>
      Platform.isWindows && defaultTargetPlatform == TargetPlatform.windows;

  static Future<List<DesktopAudioInput>> listInputs() async {
    if (!supported) return const [];
    try {
      final raw = await _channel.invokeMethod<List<dynamic>>('listInputs');
      if (raw == null) return const [];
      return [
        for (final entry in raw)
          if (entry is Map)
            (
              id: (entry['id'] as String?) ?? '',
              name: (entry['name'] as String?) ?? '',
              isDefault: entry['isDefault'] == true,
            ),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// 开始采集；当 `path` 为空字符串时仅做设置页电平预览，不写文件。
  static Future<bool> startCapture({
    String deviceId = '',
    String path = '',
  }) async {
    if (!supported) return false;
    try {
      return await _channel.invokeMethod<bool>('startCapture', {
            'deviceId': deviceId,
            'path': path,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<double> getLevel() async {
    if (!supported) return 0;
    try {
      final value = await _channel.invokeMethod<double>('getLevel');
      return (value ?? 0).clamp(0.0, 1.0);
    } catch (_) {
      return 0;
    }
  }

  static Future<({String path, int bytes, int durationMs})?>
  stopCapture() async {
    if (!supported) return null;
    try {
      final raw = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'stopCapture',
      );
      if (raw == null) return null;
      return (
        path: (raw['path'] as String?) ?? '',
        bytes: (raw['bytes'] as num?)?.toInt() ?? 0,
        durationMs: (raw['durationMs'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<void> cancelCapture() async {
    if (!supported) return;
    try {
      await _channel.invokeMethod<void>('cancelCapture');
    } catch (_) {}
  }
}
