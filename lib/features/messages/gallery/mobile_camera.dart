import 'dart:io';

import 'package:flutter/services.dart';

const _mobileCameraChannel = MethodChannel('yunhugram/camera');

typedef MobileCameraSession = ({
  int textureId,
  int width,
  int height,
  int deviceCount,
});

/// Android 与 iOS 附件面板实时相机通道封装（自动申请相机权限、纹理预览与直接拍照）。
class MobileCameraService {
  MobileCameraService._();

  static bool get isSupported => Platform.isAndroid || Platform.isIOS;

  static Future<MobileCameraSession?> start({int deviceIndex = 0}) async {
    if (!isSupported) return null;
    try {
      final raw = await _mobileCameraChannel.invokeMapMethod<String, dynamic>(
        'start',
        {'deviceIndex': deviceIndex},
      );
      if (raw == null || raw['ok'] != true) return null;
      final id = (raw['textureId'] as num?)?.toInt() ?? -1;
      if (id < 0) return null;
      return (
        textureId: id,
        width: (raw['width'] as num?)?.toInt() ?? 720,
        height: (raw['height'] as num?)?.toInt() ?? 1280,
        deviceCount: (raw['deviceCount'] as num?)?.toInt() ?? 1,
      );
    } catch (_) {
      return null;
    }
  }

  static Future<String?> capturePhotoFile() async {
    if (!isSupported) return null;
    try {
      final path = await _mobileCameraChannel.invokeMethod<String>(
        'capturePhoto',
      );
      if (path == null || path.isEmpty) return null;
      return path;
    } catch (_) {
      return null;
    }
  }

  static Future<void> stop() async {
    if (!isSupported) return;
    try {
      await _mobileCameraChannel.invokeMethod<void>('stop');
    } catch (_) {}
  }

  /// 释放预览占用后调用系统原生相机（支持拍照与录像，返回保存到本地的临时文件路径与是否为视频）。
  static Future<({String path, bool isVideo})?> openSystemCamera({
    String mode = 'photo',
  }) async {
    if (!isSupported) return null;
    try {
      final raw = await _mobileCameraChannel.invokeMapMethod<String, dynamic>(
        'openSystemCamera',
        {'mode': mode},
      );
      if (raw == null) return null;
      final path = '${raw['path'] ?? ''}'.trim();
      if (path.isEmpty) return null;
      return (path: path, isVideo: raw['isVideo'] == true);
    } catch (_) {
      return null;
    }
  }
}
