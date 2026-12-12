import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 跨平台系统通知与桌面独立通知窗口管理服务：
/// - Android：申请 Android 13+ POST_NOTIFICATIONS 权限并发送到系统通知通道；
/// - Windows：支持 Telegram Desktop 风格独立置顶悬浮通知窗口（位于主窗口外）或系统通知。
class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();
  static const _channel = MethodChannel('yunhugram/notifications');

  bool _bound = false;
  void Function(String chatId, int chatType)? onOpenChat;

  void bind({void Function(String chatId, int chatType)? onOpenChat}) {
    this.onOpenChat = onOpenChat;
    if (_bound) return;
    _bound = true;
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'openChat' && call.arguments is Map) {
      final map = Map<String, dynamic>.from(call.arguments as Map);
      final chatId = (map['chatId'] as String?) ?? '';
      final chatType = (map['chatType'] as num?)?.toInt() ?? 1;
      if (chatId.isNotEmpty) {
        onOpenChat?.call(chatId, chatType);
      }
    }
  }

  /// 查询当前系统通知权限状态（Android 13+ 返回真实授权状态，桌面默认已允许）。
  Future<bool> hasPermission() async {
    if (kIsWeb) return false;
    if (defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      return await _channel.invokeMethod<bool>('hasPermission') ?? false;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return false;
    }
  }

  /// 向系统发起通知权限请求（Android 13+ 弹出系统授权框）。
  Future<bool> requestPermission() async {
    if (kIsWeb) return false;
    if (defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      return await _channel.invokeMethod<bool>('requestPermission') ?? false;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return false;
    }
  }

  /// 申请 Android 麦克风或媒体存储等运行时权限。
  Future<bool> requestRuntimePermission(String kind) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      return await _channel.invokeMethod<bool>('requestRuntimePermission', {
            'kind': kind,
          }) ??
          false;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return false;
    }
  }

  /// 跳转到系统应用通知设置页（权限被永久拒绝时使用）。
  Future<void> openSystemSettings() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<void>('openNotificationSettings');
    } catch (_) {}
  }

  /// 发送一条消息通知到系统通知栏（Android）或独立悬浮桌面通知窗口/系统通知（Windows）。
  Future<void> showMessageNotification({
    required String chatId,
    required int chatType,
    required String title,
    required String body,
    required bool sound,
    required bool vibrate,
    required bool useNative,
    required String corner,
    required int maxCount,
    required bool dark,
    int? accentRgb,
  }) async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<void>('showNotification', {
        'chatId': chatId,
        'chatType': chatType,
        'title': title,
        'body': body,
        'sound': sound,
        'vibrate': vibrate,
        'useNative': useNative,
        'corner': corner,
        'maxCount': maxCount,
        'dark': dark,
        'accentRgb': accentRgb ?? 0x229af0,
      });
    } on MissingPluginException {
      // 无原生实现的测试或预览环境静默跳过。
    } on PlatformException {
      // 忽略单次发送失败。
    }
  }

  /// 打开对应会话时清除该会话的系统或悬浮通知。
  Future<void> cancelChat(String chatId) async {
    if (kIsWeb || chatId.isEmpty) return;
    try {
      await _channel.invokeMethod<void>('cancelChat', {'chatId': chatId});
    } catch (_) {}
  }
}
