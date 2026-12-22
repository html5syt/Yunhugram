import 'dart:async';
import 'dart:io';

import 'package:fvp/mdk.dart' as mdk;
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../features/messages/media/transfer.dart';

/// 跨平台系统通知与桌面独立通知窗口管理服务：
/// - Android：申请 Android 13+ POST_NOTIFICATIONS 权限并以聊天头像大图标发送到系统通知通道；
/// - Windows：支持独立悬浮通知窗口或系统通知（含聊天头像图标与任务栏闪动），并播放 Telegram 默认或自定义提示音。
class NotificationService {
  NotificationService._();

  static final NotificationService instance = NotificationService._();
  static const _channel = MethodChannel('yunhugram/notifications');
  static const _networkChannel = MethodChannel('yunhugram/network');

  bool _bound = false;
  mdk.Player? _soundPlayer;
  final _avatarCache = <String, String>{};
  void Function(String chatId, int chatType)? onOpenChat;
  VoidCallback? onNetworkAvailable;

  void bind({
    void Function(String chatId, int chatType)? onOpenChat,
    VoidCallback? onNetworkAvailable,
  }) {
    this.onOpenChat = onOpenChat;
    this.onNetworkAvailable = onNetworkAvailable;
    if (!_bound) {
      _bound = true;
      _channel.setMethodCallHandler(_handleNativeCall);
      _networkChannel.setMethodCallHandler((call) async {
        if (call.method == 'onNetworkAvailable') {
          this.onNetworkAvailable?.call();
        }
      });
    }
    if (onOpenChat != null && !kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      unawaited(_consumeInitialChat());
    }
  }

  Future<void> _consumeInitialChat() async {
    try {
      final raw = await _channel.invokeMethod<dynamic>('consumeInitialChat');
      if (raw is Map) {
        final map = Map<String, dynamic>.from(raw);
        final chatId = (map['chatId'] as String?) ?? '';
        final chatType = (map['chatType'] as num?)?.toInt() ?? 1;
        if (chatId.isNotEmpty) {
          onOpenChat?.call(chatId, chatType);
        }
      }
    } catch (_) {}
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

  /// 查询 Android 指定运行时权限（如相机、麦克风、媒体、通话）是否已授权。
  Future<bool> hasRuntimePermission(String kind) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    try {
      return await _channel.invokeMethod<bool>('hasRuntimePermission', {
            'kind': kind,
          }) ??
          false;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return false;
    }
  }

  /// 申请 Android 相机、麦克风、通话或媒体读取等运行时权限。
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

  /// 跳转到系统应用详情与权限设置页。
  Future<void> openAppSettings() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<void>('openAppSettings');
    } catch (_) {}
  }

  /// 读取 Android 应用专属目录（当 path_provider 插件通道不可用时作为直接原生读取方式）。
  Future<Map<String, String>?> resolveAndroidDirectories() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return null;
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'appDirectories',
      );
      if (raw == null) return null;
      return {
        for (final entry in raw.entries)
          if (entry.value is String && (entry.value as String).isNotEmpty)
            entry.key: entry.value as String,
      };
    } catch (_) {
      return null;
    }
  }

  /// 播放自定义提示音或内置 Telegram 默认提示音。
  Future<void> playNotificationSound([String customPath = '']) async {
    if (kIsWeb) return;
    if (WidgetsBinding.instance.runtimeType.toString().contains('Test')) return;
    try {
      final player = _soundPlayer ??= () {
        final p = mdk.Player();
        p.activeVideoTracks = const [];
        p.activeSubtitleTracks = const [];
        return p;
      }();
      player.state = mdk.PlaybackState.stopped;
      player.loop = 0;
      player.volume = 0.9;
      if (customPath.isNotEmpty && await File(customPath).exists()) {
        player.media = customPath;
      } else {
        player.setAsset('assets/telegram/notification_default.wav');
      }
      player.state = mdk.PlaybackState.playing;
    } catch (_) {
      // 音频设备不可用时不影响通知展示。
    }
  }

  /// 将聊天头像下载缓存到本地供原生系统/悬浮通知直接绘制。
  Future<String> _resolveAvatarPath(String avatarUrl) async {
    if (kIsWeb || avatarUrl.trim().isEmpty) return '';
    if (WidgetsBinding.instance.runtimeType.toString().contains('Test')) {
      return '';
    }
    final cached = _avatarCache[avatarUrl];
    if (cached != null && await File(cached).exists()) return cached;
    final uri = Uri.tryParse(avatarUrl);
    if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
      return '';
    }
    try {
      final tempRoot = await getTemporaryDirectory();
      final dir = Directory(
        '${tempRoot.path}${Platform.pathSeparator}yunhugram_cache',
      );
      if (!await dir.exists()) await dir.create(recursive: true);
      final hash = avatarUrl.hashCode.toUnsigned(32).toRadixString(16);
      final file = File('${dir.path}${Platform.pathSeparator}avatar_$hash.img');
      if (!await file.exists() || await file.length() == 0) {
        final transfer = ChatMediaTransfer();
        try {
          await transfer.save(uri, file, (_) {});
        } finally {
          transfer.close();
        }
      }
      _avatarCache[avatarUrl] = file.path;
      return file.path;
    } catch (_) {
      return '';
    }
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
    String avatarUrl = '',
    String customSoundPath = '',
    bool flashTaskbar = true,
    int? accentRgb,
  }) async {
    if (kIsWeb) return;
    final avatarPath = await _resolveAvatarPath(avatarUrl);
    if (sound) {
      unawaited(playNotificationSound(customSoundPath));
    }
    try {
      await _channel.invokeMethod<void>('showNotification', {
        'chatId': chatId,
        'chatType': chatType,
        'title': title,
        'body': body,
        'sound': false,
        'vibrate': vibrate,
        'useNative': useNative,
        'corner': corner,
        'maxCount': maxCount,
        'dark': dark,
        'avatarPath': avatarPath,
        'flashTaskbar': flashTaskbar,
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
