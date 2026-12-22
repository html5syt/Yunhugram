import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'dart:math' as math;
import 'live_icons.dart';
import '../../core/notifications.dart';
import '../../core/ui_sounds.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/motion.dart';
import '../../ui/theme/theme.dart';
import '../../ui/theme/window_chrome.dart';

const _incomingCallChannel = MethodChannel('yunhugram/incoming_call');

/// 收到语音/视频通话邀请时的结构化来电信息。
class IncomingCallInfo {
  const IncomingCallInfo({
    required this.roomId,
    required this.chatId,
    required this.chatType,
    required this.title,
    required this.callerName,
    this.callerAvatar = '',
    this.isVideo = false,
  });

  final String roomId;
  final String chatId;
  final int chatType;
  final String title;
  final String callerName;
  final String callerAvatar;
  final bool isVideo;

  static IncomingCallInfo? fromCallingApi(Map<String, dynamic> map) {
    final data = (map['data'] is Map)
        ? Map<String, dynamic>.from(map['data'] as Map)
        : map;
    final list = data['rooms'] ?? data['list'] ?? data['calling'] ?? data['liveList'];
    Map<String, dynamic>? item;
    if (list is List && list.isNotEmpty && list.first is Map) {
      item = Map<String, dynamic>.from(list.first as Map);
    } else if (data['message'] is Map) {
      item = data;
    } else if ((data['roomId'] as String?)?.isNotEmpty == true ||
        (data['roomName'] as String?)?.isNotEmpty == true ||
        (data['msgId'] as String?)?.isNotEmpty == true) {
      item = data;
    }
    if (item == null) return null;

    final msg = (item['message'] is Map)
        ? Map<String, dynamic>.from(item['message'] as Map)
        : const <String, dynamic>{};
    Map<String, dynamic> contentJson = const {};
    final rawContent = msg['content'] ?? item['content'];
    if (rawContent is Map) {
      contentJson = Map<String, dynamic>.from(rawContent);
    } else if (rawContent is String && rawContent.trim().startsWith('{')) {
      try {
        final decoded = jsonDecode(rawContent);
        if (decoded is Map) {
          contentJson = Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }

    final roomId =
        ((item['roomId'] ??
                    item['room_id'] ??
                    contentJson['liveRoomId'] ??
                    contentJson['roomId'] ??
                    msg['msgId'] ??
                    item['msgId'] ??
                    item['id'])
                as Object?)
            ?.toString()
            .trim() ??
        '';
    if (roomId.isEmpty) return null;

    final chatType =
        ((item['chatType'] ?? item['chat_type'] ?? msg['chatType'] ?? msg['chat_type'])
                as num?)
            ?.toInt() ??
        ((item['groupId'] != null || item['group_id'] != null) ? 2 : 1);

    final chatId =
        ((item['chatId'] ??
                    item['chat_id'] ??
                    msg['chatId'] ??
                    msg['chat_id'] ??
                    item['groupId'] ??
                    item['group_id'] ??
                    msg['senderId'] ??
                    item['senderId'])
                as Object?)
            ?.toString()
            .trim() ??
        '';

    final caller =
        ((item['senderNickname'] ??
                    item['callerName'] ??
                    item['inviterName'] ??
                    item['nickname'] ??
                    item['name'] ??
                    contentJson['senderNickname'])
                as String?)
            ?.trim() ??
        '';
    final title =
        ((item['title'] ??
                    item['roomName'] ??
                    item['groupName'] ??
                    contentJson['liveTitle'] ??
                    contentJson['title'] ??
                    caller)
                as String?)
            ?.trim() ??
        '';
    final avatar =
        ((item['senderAvatar'] ??
                    item['callerAvatar'] ??
                    item['inviterAvatar'] ??
                    item['avatarUrl'] ??
                    item['avatar'])
                as String?)
            ?.trim() ??
        '';
    final liveType =
        ((item['liveType'] ?? contentJson['liveType'] ?? '') as String)
            .toLowerCase();
    final isVideo =
        item['isVideo'] == true ||
        liveType.contains('video') ||
        liveType.contains('视频') ||
        title.contains('视频');
    return IncomingCallInfo(
      roomId: roomId,
      chatId: chatId,
      chatType: chatType,
      title: title.isNotEmpty ? title : (caller.isNotEmpty ? caller : '语音通话'),
      callerName: caller.isNotEmpty ? caller : title,
      callerAvatar: avatar,
      isVideo: isVideo,
    );
  }
}

/// 跨平台通话来电提醒桥接：
/// - Android：调用系统电话优先级通道（CATEGORY_CALL + CallStyle + FullScreenIntent + 铃声循环）；
/// - Windows/桌面端：置前提醒并循环播放来电铃声；
/// - 应用内弹出 Telegram 风格来电全屏接听/拒绝界面。
class IncomingCallBridge {
  static String? _activeDesktopNotifId;
  static VoidCallback? _activeDialogDismiss;

  /// 若应用内来电界面正在展示，收到原生通知按钮动作时立即关闭它以避免叠层与铃声残留。
  static void dismissActiveDialog() {
    final fn = _activeDialogDismiss;
    _activeDialogDismiss = null;
    fn?.call();
  }

  static Future<void> showSystemAlert(IncomingCallInfo info) async {
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        await _incomingCallChannel.invokeMethod<void>('showIncomingCall', {
          'roomId': info.roomId,
          'chatId': info.chatId,
          'chatType': info.chatType,
          'title': info.title,
          'callerName': info.callerName,
          'isVideo': info.isVideo,
        });
      } catch (_) {}
    } else if (Platform.isWindows || Platform.isMacOS || Platform.isLinux) {
      if (Platform.isWindows) {
        focusDesktopWindow();
      }
      final display = info.callerName.isNotEmpty ? info.callerName : info.title;
      final notifId = 'call_${info.roomId}';
      _activeDesktopNotifId = notifId;
      unawaited(
        NotificationService.instance.showMessageNotification(
          chatId: notifId,
          chatType: info.chatType,
          title: display,
          body: info.isVideo ? '邀请你加入视频通话' : '邀请你加入语音通话',
          sound: false,
          vibrate: true,
          useNative: true,
          corner: 'bottomRight',
          maxCount: 3,
          dark: true,
          avatarUrl: info.callerAvatar,
          flashTaskbar: true,
        ),
      );
    }
  }

  static Future<void> dismissSystemAlert() async {
    if (Platform.isAndroid || Platform.isIOS) {
      try {
        await _incomingCallChannel.invokeMethod<void>('dismissIncomingCall');
      } catch (_) {}
    } else {
      final notifId = _activeDesktopNotifId;
      _activeDesktopNotifId = null;
      if (notifId != null && notifId.isNotEmpty) {
        unawaited(NotificationService.instance.cancelChat(notifId));
      }
    }
  }

  static void bindNativeActions(
    void Function(String action, IncomingCallInfo info)? handler,
  ) {
    if (!Platform.isAndroid && !Platform.isIOS) return;
    if (handler == null) {
      _incomingCallChannel.setMethodCallHandler(null);
      return;
    }
    _incomingCallChannel.setMethodCallHandler((call) async {
      if (call.method == 'onIncomingCallAction' && call.arguments is Map) {
        final map = Map<String, dynamic>.from(call.arguments as Map);
        final action = (map['action'] as String?) ?? '';
        final roomId = (map['roomId'] as String?) ?? '';
        if (action.isEmpty || roomId.isEmpty) return;
        handler(
          action,
          IncomingCallInfo(
            roomId: roomId,
            chatId: (map['chatId'] as String?) ?? '',
            chatType: (map['chatType'] as num?)?.toInt() ?? 1,
            title: (map['title'] as String?) ?? '',
            callerName: (map['callerName'] as String?) ?? '',
            isVideo: map['isVideo'] == true,
          ),
        );
      }
    });
  }

  static Future<({String action, IncomingCallInfo info})?>
  consumePendingAction() async {
    if (!Platform.isAndroid && !Platform.isIOS) return null;
    try {
      final raw = await _incomingCallChannel.invokeMethod<dynamic>(
        'consumePendingAction',
      );
      if (raw is Map) {
        final map = Map<String, dynamic>.from(raw);
        final action = (map['action'] as String?) ?? '';
        final roomId = (map['roomId'] as String?) ?? '';
        if (action.isNotEmpty && roomId.isNotEmpty) {
          return (
            action: action,
            info: IncomingCallInfo(
              roomId: roomId,
              chatId: (map['chatId'] as String?) ?? '',
              chatType: (map['chatType'] as num?)?.toInt() ?? 1,
              title: (map['title'] as String?) ?? '',
              callerName: (map['callerName'] as String?) ?? '',
              isVideo: map['isVideo'] == true,
            ),
          );
        }
      }
    } catch (_) {}
    return null;
  }
}

/// 弹出 Telegram 风格来电邀请提示界面，返回 true 表示接听，false 表示拒绝，null 表示被取消。
Future<bool?> showIncomingCallDialog({
  required BuildContext context,
  required IncomingCallInfo info,
  required Strings strings,
}) async {
  unawaited(IncomingCallBridge.showSystemAlert(info));
  unawaited(TgUiSounds.instance.startIncomingRing());
  try {
    return await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierLabel: strings('liveIncomingCallTitle'),
      barrierColor: const Color(0xcc090f17),
      transitionDuration: TgMotion.of(context, TgMotion.modal),
      pageBuilder: (dialogCtx, _, _) {
        IncomingCallBridge._activeDialogDismiss = () {
          if (dialogCtx.mounted && Navigator.of(dialogCtx).canPop()) {
            Navigator.of(dialogCtx).pop(null);
          }
        };
        return _IncomingCallSurface(
          info: info,
          strings: strings,
          onAccept: () => Navigator.of(dialogCtx).pop(true),
          onDecline: () => Navigator.of(dialogCtx).pop(false),
        );
      },
      transitionBuilder: (_, anim, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
        child: child,
      ),
    );
  } finally {
    IncomingCallBridge._activeDialogDismiss = null;
    await TgUiSounds.instance.stopLoop();
    await IncomingCallBridge.dismissSystemAlert();
  }
}

class _IncomingCallSurface extends StatefulWidget {
  const _IncomingCallSurface({
    required this.info,
    required this.strings,
    required this.onAccept,
    required this.onDecline,
  });

  final IncomingCallInfo info;
  final Strings strings;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  State<_IncomingCallSurface> createState() => _IncomingCallSurfaceState();
}

class _IncomingCallSurfaceState extends State<_IncomingCallSurface>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  )..repeat();

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final info = widget.info;
    final size = MediaQuery.sizeOf(context);
    final compact = size.width >= 600;
    final content = DecoratedBox(
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xff1b3a5c),
            Color(0xff132741),
            Color(0xff0c1726),
          ],
        ),
        borderRadius: compact ? BorderRadius.circular(18) : BorderRadius.zero,
        boxShadow: compact
            ? const [
                BoxShadow(
                  color: Color(0x66000000),
                  blurRadius: 32,
                  offset: Offset(0, 14),
                ),
              ]
            : null,
      ),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                children: [
                  Text(
                    s('liveIncomingCallTitle'),
                    style: Tg.text(
                      13.5,
                      color: const Color(0xb3ffffff),
                      weight: FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 28),
                  SizedBox.square(
                    dimension: 156,
                    child: AnimatedBuilder(
                      animation: _pulse,
                      builder: (_, child) {
                        final v1 = _pulse.value;
                        final v2 = (_pulse.value + 0.5) % 1.0;
                        return Stack(
                          alignment: Alignment.center,
                          children: [
                            _PulseRing(progress: v1),
                            _PulseRing(progress: v2),
                            child!,
                          ],
                        );
                      },
                      child: TgAvatar(
                        id: info.chatId.isNotEmpty ? info.chatId : info.roomId,
                        name: info.callerName.isNotEmpty
                            ? info.callerName
                            : info.title,
                        url: info.callerAvatar,
                        size: 104,
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Text(
                    info.callerName.isNotEmpty ? info.callerName : info.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Tg.text(
                      24,
                      color: const Color(0xffffffff),
                      weight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    s(
                      info.isVideo
                          ? 'liveIncomingVideoCall'
                          : 'liveIncomingVoiceCall',
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: Tg.text(15, color: const Color(0xccffffff)),
                  ),
                ],
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  _CallActionCircle(
                    label: s('liveDeclineCall'),
                    color: const Color(0xffe53935),
                    accept: false,
                    onPressed: widget.onDecline,
                  ),
                  _CallActionCircle(
                    label: s('liveAcceptCall'),
                    color: const Color(0xff2fb35d),
                    accept: true,
                    onPressed: widget.onAccept,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (!compact) return SizedBox.expand(child: content);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380, maxHeight: 540),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: content,
        ),
      ),
    );
  }
}

class _PulseRing extends StatelessWidget {
  const _PulseRing({required this.progress});
  final double progress;

  @override
  Widget build(BuildContext context) {
    final dim = 104.0 + 52.0 * progress;
    final alpha = ((1.0 - progress) * 0.35).clamp(0.0, 0.35);
    return Container(
      width: dim,
      height: dim,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: Color.fromRGBO(255, 255, 255, alpha),
          width: 2.0,
        ),
      ),
    );
  }
}

class _CallActionCircle extends StatelessWidget {
  const _CallActionCircle({
    required this.label,
    required this.color,
    required this.accept,
    required this.onPressed,
  });

  final String label;
  final bool accept;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: color.withValues(alpha: 0.42),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: SizedBox.square(
          dimension: 68,
          child: TgButton(
            label: label,
            radius: 34,
            padding: EdgeInsets.zero,
            onPressed: onPressed,
            child: Center(
              child: Transform.rotate(
                angle: accept ? -math.pi * 0.75 : 0.0,
                child: const LiveVectorIcon(
                  LiveVectorIconKind.hangUp,
                  size: 30,
                  color: Color(0xffffffff),
                ),
              ),
            ),
          ),
        ),
      ),
      const SizedBox(height: 10),
      Text(
        label,
        style: Tg.text(
          13.5,
          color: const Color(0xe6ffffff),
          weight: FontWeight.w500,
        ),
      ),
    ],
  );
}
