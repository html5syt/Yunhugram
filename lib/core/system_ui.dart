import 'dart:io';

import 'package:flutter/services.dart';

/// 统一管理移动端系统状态栏显隐与全屏媒体自动横竖屏切换，确保正常页面始终显示状态栏。
class TgSystemUi {
  TgSystemUi._();

  static const _channel = MethodChannel('yunhugram/system_ui');

  /// 确保普通页面始终展示系统状态栏并恢复默认屏幕方向。
  static Future<void> restoreNormalBars() async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    try {
      await SystemChrome.setPreferredOrientations(const []);
    } catch (_) {}
    try {
      await SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.edgeToEdge,
        overlays: SystemUiOverlay.values,
      );
    } catch (_) {}
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod<void>('setFullscreen', {'enabled': false});
      } catch (_) {}
    }
  }

  /// 进入全屏媒体/视频通话画面：隐藏系统栏并按画面宽高比智能开放或切换屏幕方向。
  static Future<void> enterFullscreenMedia({double? aspectRatio}) async {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    if (Platform.isAndroid) {
      try {
        await _channel.invokeMethod<void>('setFullscreen', {'enabled': true});
      } catch (_) {}
    } else {
      try {
        await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
      } catch (_) {}
    }
    try {
      if (aspectRatio != null && aspectRatio > 1.15) {
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      } else {
        await SystemChrome.setPreferredOrientations(const [
          DeviceOrientation.portraitUp,
          DeviceOrientation.landscapeLeft,
          DeviceOrientation.landscapeRight,
        ]);
      }
    } catch (_) {}
  }

  /// 退出全屏媒体/视频通话画面：立即恢复状态栏可见与默认方向策略。
  static Future<void> exitFullscreenMedia() => restoreNormalBars();
}
