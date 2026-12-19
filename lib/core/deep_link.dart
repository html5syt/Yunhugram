import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../features/home/models.dart';
import '../features/messages/info/chat_info.dart';
import '../l10n/strings.dart';
import '../ui/dialogs.dart';
import '../ui/theme/preferences.dart';
import 'client.dart';
import '../ui/toast.dart';

enum YunhuLinkKind { chatAdd, postDetail, alleyDetail, webExternal }

/// 解析后的云湖内置访问链接目标。
typedef YunhuDeepLinkTarget = ({
  YunhuLinkKind kind,
  String id,
  int chatType,
  Uri fallbackWebUri,
});

/// 解析 `yunhu://` 协议深链以及对应的 `yhchat.com` 分享网页链接。
YunhuDeepLinkTarget? parseYunhuDeepLink(Uri uri) {
  final scheme = uri.scheme.toLowerCase();
  if (scheme == 'yunhu') {
    final host = uri.host.toLowerCase();
    final qp = uri.queryParameters;
    final id = (qp['id'] ?? '').trim();
    if (host == 'chat-add' && id.isNotEmpty) {
      final rawType = (qp['type'] ?? '').trim().toLowerCase();
      final chatType = switch (rawType) {
        'user' || '1' => 1,
        'group' || '2' => 2,
        'bot' || '3' => 3,
        _ => 1,
      };
      final webPath = switch (chatType) {
        2 => 'group/homepage/$id',
        3 => 'bot/homepage/$id',
        _ => 'user/homepage/$id',
      };
      return (
        kind: YunhuLinkKind.chatAdd,
        id: id,
        chatType: chatType,
        fallbackWebUri: Uri.parse('https://www.yhchat.com/$webPath'),
      );
    }
    if (host == 'post-detail' && id.isNotEmpty) {
      return (
        kind: YunhuLinkKind.postDetail,
        id: id,
        chatType: 0,
        fallbackWebUri: Uri.parse('https://www.yhchat.com/c/p/$id'),
      );
    }
    if (host == 'alley-detail' && id.isNotEmpty) {
      return (
        kind: YunhuLinkKind.alleyDetail,
        id: id,
        chatType: 0,
        fallbackWebUri: Uri.parse('https://www.yhchat.com/c/$id'),
      );
    }
    return null;
  }

  if (scheme == 'http' || scheme == 'https') {
    final host = uri.host.toLowerCase();
    if (host == 'www.yhchat.com' || host == 'yhchat.com') {
      final segs = uri.pathSegments.where((s) => s.isNotEmpty).toList();
      if (segs.length >= 3 && segs[1] == 'homepage') {
        final id = segs[2].trim();
        if (id.isEmpty) return null;
        final chatType = switch (segs[0]) {
          'user' => 1,
          'group' => 2,
          'bot' => 3,
          _ => 0,
        };
        if (chatType != 0) {
          return (
            kind: YunhuLinkKind.chatAdd,
            id: id,
            chatType: chatType,
            fallbackWebUri: uri,
          );
        }
      }
    }
  }
  return null;
}

/// 统一处理聊天与富文本中的链接点击：优先应用内打开 `yunhu://` 对象资料卡，其余按外部网址打开。
Future<void> openChatLink(
  BuildContext context,
  Strings strings,
  Uri link, {
  CoreClient? client,
  int? generation,
  ValueChanged<Peer>? onOpenPeer,
}) async {
  final target = parseYunhuDeepLink(link);
  if (target != null && target.kind == YunhuLinkKind.chatAdd) {
    final peer = Peer(
      id: target.id,
      type: target.chatType,
      name: target.id,
      avatar: '',
    );
    final resolvedClient = client ?? YunhuDeepLinkBridge.instance.client;
    final resolvedOpenPeer = onOpenPeer ?? YunhuDeepLinkBridge.instance.onOpenPeer;
    if (resolvedClient != null) {
      await openChatInfo(
        context,
        resolvedClient,
        peer,
        strings,
      );
      return;
    }
    if (resolvedOpenPeer != null) {
      resolvedOpenPeer(peer);
      return;
    }
  }

  final externalUri = target?.fallbackWebUri ?? link;
  if (!const {'http', 'https'}.contains(externalUri.scheme.toLowerCase())) {
    if (context.mounted) {
      showTgToast(context, strings('openChatLinkFailed'), error: true);
    }
    return;
  }

  final ask = TgPreferences.readOf(context).confirmBeforeOpenLinks;
  if (ask) {
    final ok = await confirmTg(
      context,
      strings,
      strings('openChatLink'),
      externalUri.toString(),
      action: 'openChatLink',
    );
    if (!ok || !context.mounted) return;
  }
  if (!await launchUrl(externalUri, mode: LaunchMode.externalApplication) &&
      context.mounted) {
    showTgToast(context, strings('openChatLinkFailed'), error: true);
  }
}

/// 负责接收系统浏览器拉起或单实例转发的 `yunhu://` 深链，并在主页面就绪后派发处理。
class YunhuDeepLinkBridge {
  YunhuDeepLinkBridge._();

  static final YunhuDeepLinkBridge instance = YunhuDeepLinkBridge._();
  static const _channel = MethodChannel('yunhugram/deep_link');

  bool _initialized = false;
  String? _pendingUrl;
  CoreClient? client;
  int generation = 0;
  ValueChanged<Peer>? onOpenPeer;
  Future<void> Function(Uri uri)? _handler;

  /// 初始化系统深链通道并从启动参数提取可能携带的 `yunhu://` 地址。
  void initialize(List<String> startupArgs) {
    if (!_initialized) {
      _initialized = true;
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'openDeepLink' && call.arguments is String) {
          handleIncomingUrl(call.arguments as String);
        }
      });
      unawaited(_fetchInitialLink());
    }
    for (final arg in startupArgs) {
      final trimmed = arg.trim();
      if (trimmed.toLowerCase().startsWith('yunhu://')) {
        handleIncomingUrl(trimmed);
        break;
      }
    }
  }

  Future<void> _fetchInitialLink() async {
    try {
      final initial = await _channel.invokeMethod<String>('getInitialLink');
      if (initial != null && initial.trim().isNotEmpty) {
        handleIncomingUrl(initial);
      }
    } catch (_) {}
  }

  /// 绑定当前主页面处理上下文，若存在待处理深链则立即派发。
  void bindHost({
    required CoreClient? client,
    required int generation,
    required ValueChanged<Peer>? onOpenPeer,
    required Future<void> Function(Uri uri) onDeepLink,
  }) {
    this.client = client;
    this.generation = generation;
    this.onOpenPeer = onOpenPeer;
    _handler = onDeepLink;
    final pending = _pendingUrl;
    if (pending != null) {
      _pendingUrl = null;
      final uri = Uri.tryParse(pending);
      if (uri != null) {
        unawaited(onDeepLink(uri));
      }
    }
  }

  void unbindHost(Future<void> Function(Uri uri) onDeepLink) {
    if (_handler == onDeepLink) {
      _handler = null;
    }
  }

  void handleIncomingUrl(String raw) {
    final cleaned = raw.trim();
    if (cleaned.isEmpty) return;
    final uri = Uri.tryParse(cleaned);
    if (uri == null || uri.scheme.toLowerCase() != 'yunhu') return;
    final handler = _handler;
    if (handler == null) {
      _pendingUrl = cleaned;
      return;
    }
    unawaited(handler(uri));
  }
}
