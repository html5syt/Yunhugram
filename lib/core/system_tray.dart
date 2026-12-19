import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 桌面系统托盘管理服务：对照 Telegram Desktop 同步托盘图标、未读计数提示、通知快捷开关与关闭到托盘行为。
class SystemTrayService {
  SystemTrayService._();

  static final SystemTrayService instance = SystemTrayService._();
  static const _channel = MethodChannel('yunhugram/tray');

  bool _bound = false;
  VoidCallback? onToggleNotifications;
  VoidCallback? onOpenSettings;

  void bind({
    VoidCallback? onToggleNotifications,
    VoidCallback? onOpenSettings,
  }) {
    this.onToggleNotifications = onToggleNotifications;
    this.onOpenSettings = onOpenSettings;
    if (_bound) return;
    _bound = true;
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    switch (call.method) {
      case 'toggleNotifications':
        onToggleNotifications?.call();
      case 'openSettings':
        onOpenSettings?.call();
    }
  }

  /// 同步托盘显示状态、关闭行为、通知开关、未读数与多语言菜单文案。
  Future<void> sync({
    required bool enabled,
    required bool closeToTray,
    required bool notificationsEnabled,
    required int unreadCount,
    required String openLabel,
    required String hideLabel,
    required String muteLabel,
    required String unmuteLabel,
    required String settingsLabel,
    required String quitLabel,
    required String tooltip,
    String accountLabel = '',
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
    try {
      await _channel.invokeMethod<void>('syncTray', {
        'enabled': enabled,
        'closeToTray': closeToTray,
        'notificationsEnabled': notificationsEnabled,
        'unreadCount': unreadCount,
        'openLabel': openLabel,
        'hideLabel': hideLabel,
        'muteLabel': muteLabel,
        'unmuteLabel': unmuteLabel,
        'settingsLabel': settingsLabel,
        'quitLabel': quitLabel,
        'tooltip': tooltip,
        'accountLabel': accountLabel,
      });
    } on MissingPluginException {
      // 测试环境或不支持托盘的平台忽略。
    } on PlatformException {
      // 忽略临时平台调用异常。
    }
  }

  Future<void> quit() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
    try {
      await _channel.invokeMethod<void>('quitApp');
    } catch (_) {}
  }
}
