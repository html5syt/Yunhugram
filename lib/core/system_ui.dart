import 'dart:io';

import 'package:flutter/services.dart';

/// 统一管理移动端系统状态栏显隐与全屏媒体自动横竖屏切换，确保正常页面始终显示状态栏。
class TgSystemUi {
  TgSystemUi._();

  static const _channel = MethodChannel('yunhugram/system_ui');

  /// 屏幕物理圆角半径（逻辑 dp），用于预见性返回卡片裁剪对齐屏幕圆角；不可读时回退 Telegram 默认 28dp。
  static double screenCornerRadius = 28.0;

  /// 首帧后触发一次自动刷新率窗口参数同步，修复部分国产 ROM 预见性返回进度回调缺失。
  static Future<void> applyDisplayModeAuto() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('applyDisplayModeAuto');
    } catch (_) {}
  }

  /// 读取 Android 12+ 屏幕物理圆角半径，供预见性返回动画对齐 Telegram 13.4 视觉参数。
  static Future<void> refreshScreenCornerRadius() async {
    if (!Platform.isAndroid) return;
    try {
      final radius = await _channel.invokeMethod<double>('getCornerRadius');
      if (radius != null && radius.isFinite && radius > 0) {
        screenCornerRadius = radius.clamp(8.0, 64.0);
      }
    } catch (_) {}
  }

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
