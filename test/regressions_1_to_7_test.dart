import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/app/app.dart';
import 'package:yunhugram/app/controller.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/controller.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/home/notification_banner.dart';
import 'package:yunhugram/features/messages/attachment_kind.dart';
import 'package:yunhugram/features/messages/bubbles/bubble.dart';
import 'package:yunhugram/features/messages/bubbles/bubble_markdown.dart';
import 'package:yunhugram/features/messages/bubbles/render_bubble.dart';
import 'package:yunhugram/features/messages/controller.dart';
import 'package:yunhugram/features/messages/info/sender_profile_modal.dart';
import 'package:yunhugram/features/messages/message.dart';
import 'package:yunhugram/features/messages/page.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/desktop/window_title_bar.dart';
import 'package:yunhugram/ui/theme/preferences.dart';
import 'package:yunhugram/ui/theme/theme.dart';
import 'package:yunhugram/ui/theme/window_chrome.dart';

class _RegressionClient implements CoreClient {
  _RegressionClient({
    this.conversations = const [],
    this.localMessages = const [],
    this.remoteMessages = const [],
    this.failSendNetwork = false,
  });

  List<Map<String, dynamic>> conversations;
  final List<Map<String, dynamic>> localMessages;
  final List<Map<String, dynamic>> remoteMessages;
  bool failSendNetwork;
  final _updates = StreamController<Map<String, dynamic>>.broadcast();
  final requests = <(String, Map<String, dynamic>)>[];
  Map<String, dynamic>? lastShareArgs;
  int sendCalls = 0;

  void emit(Map<String, dynamic> event) => _updates.add(event);

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    requests.add((type, Map<String, dynamic>.from(args)));
    switch (type) {
      case 'getConversations':
        return {'list': conversations};
      case 'getContacts':
        return {'list': const <Map<String, dynamic>>[]};
      case 'getStickyChats':
        return {'sticky': const <Map<String, dynamic>>[]};
      case 'getLocalMessages':
        return {'list': localMessages};
      case 'getMessages':
        return {'list': remoteMessages, 'hasMore': false};
      case 'getChatUser':
        return {
          'user': {
            'id': args['userId'] ?? '5655277',
            'name': '测试好友',
            'avatarUrl': '',
          },
        };
      case 'createShare':
        lastShareArgs = Map<String, dynamic>.from(args);
        return {'url': 'https://yhfx.jwznb.com/share?key=abc&ts=1'};
      case 'sendMessage':
        sendCalls++;
        if (failSendNetwork) {
          throw const ClientError('network', '网络未连接');
        }
        return {'messageId': 'sent_$sendCalls'};
      default:
        return {};
    }
  }

  @override
  void dispose() {
    _updates.close();
  }
}

Widget _wrap(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(1100, 740)),
    child: TgPreferences(
      data: const TgPreferencesData(),
      child: TgTheme(palette: TgTheme.day, child: child),
    ),
  ),
);

void main() {
  testWidgets('问题1：桌面自定义标题栏默认不显示窗口标题，系统标题仍同步未读数', (tester) async {
    addTearDown(() => setDesktopWindowTitle('Yunhugram'));
    await tester.pumpWidget(
      _wrap(const DesktopWindowTitleBar(title: 'Yunhugram')),
    );
    setDesktopWindowTitle('Yunhugram – (287)');
    await tester.pump();
    expect(find.text('Yunhugram – (287)'), findsNothing);
    expect(desktopWindowTitle.value, 'Yunhugram – (287)');
  });

  testWidgets('问题2：HTML 与 A2UI 富文本卡片均显示「全屏查看A2UI」文案', (tester) async {
    final s = Strings(const Locale('zh'));
    final htmlMsg = parseChatMessage({
      'msgId': 'h1',
      'msgSeq': 1,
      'sendTimestampMs': DateTime(2026, 12, 18, 17, 13).millisecondsSinceEpoch,
      'recallTimestamp': 0,
      'contentType': 8,
      'content': {'text': '<div>群规</div>'},
    });
    expect(htmlMsg.html, isNotNull);

    await tester.pumpWidget(
      _wrap(
        Align(
          alignment: Alignment.topLeft,
          child: MessageBubble(
            data: htmlMsg,
            strings: s,
            group: true,
            joinAbove: false,
            joinBelow: false,
            desktop: true,
          ),
        ),
      ),
    );
    await tester.pump();
    final semantics = tester.ensureSemantics();
    try {
      final label = tester.getSemantics(find.byType(MessageBubble)).label;
      expect(label, contains('全屏查看A2UI'));
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('问题3：语音消息在别名字段、HTTP链接及本地离线缓存下均保留语音卡片预览', (tester) async {
    final s = Strings(const Locale('zh'));

    final aliasMsg = parseChatMessage({
      'msgId': 'v1',
      'msgSeq': 1,
      'sendTimestampMs': DateTime(2026, 12, 18, 21, 6).millisecondsSinceEpoch,
      'recallTimestamp': 0,
      'contentType': 11,
      'content': {'audio': 'http://chat-audio.jwznb.com/a.m4a', 'audioTime': 9},
    });
    expect(aliasMsg.media?.kind, ChatAttachmentKind.audio);
    expect(aliasMsg.media?.uri, Uri.parse('https://chat-audio.jwznb.com/a.m4a'));

    final localVoice = parseChatMessage({
      'msgId': 'v2',
      'msgSeq': 2,
      'sendTimestampMs': DateTime(2026, 12, 18, 21, 6).millisecondsSinceEpoch,
      'recallTimestamp': 0,
      'contentType': 11,
      'content': {'audioUrl': '/voice_2.m4a', 'audioTime': 5},
    }, local: true);
    expect(localVoice.media?.kind, ChatAttachmentKind.audio);
    expect(localVoice.media?.uri, isNull);

    await tester.pumpWidget(
      _wrap(
        Align(
          alignment: Alignment.topLeft,
          child: MessageBubble(
            data: localVoice,
            strings: s,
            group: false,
            joinAbove: false,
            joinBelow: false,
            desktop: true,
          ),
        ),
      ),
    );
    await tester.pump();
    final render = tester.renderObject<RenderMessageBubble>(
      find.byType(MessageBubble),
    );
    // 语音卡片宽至少为 168dp，而非短纯文本「语音消息」。
    expect(render.size.width, greaterThanOrEqualTo(160));
  });

  test('问题4：独立会话窗口快照解析不含凭据，且先读取本地缓存消息', () async {
    final encoded = base64Url.encode(
      utf8.encode(
        jsonEncode({
          'id': '2885433',
          'type': 2,
          'name': '测试群',
          'locale': 'zh',
          'theme': 'night',
          'accent': 'blue',
          'prefs': '{"messageTextSize":15}',
          'deviceId': 'dev-1',
          'cacheDir': r'C:\tmp\cache',
          'accountId': 'u1',
          'userName': '小云',
          'userAvatar': '',
        }),
      ),
    );
    final launch = parseDetachedChatLaunchArg(['--chat-window=$encoded']);
    expect(launch, isNotNull);
    expect(launch!.peer.id, '2885433');
    expect(launch.deviceId, 'dev-1');
    expect(launch.cacheDir, r'C:\tmp\cache');
    expect(launch.accountId, 'u1');

    final client = _RegressionClient(
      localMessages: [
        {
          'msgId': 'cached_1',
          'msgSeq': 1,
          'sendTimestampMs': DateTime(2026, 12, 18, 12, 0).millisecondsSinceEpoch,
          'recallTimestamp': 0,
          'contentType': 1,
          'content': {'text': '本地缓存消息'},
        },
      ],
      remoteMessages: [
        {
          'msgId': 'remote_2',
          'msgSeq': 2,
          'sendTimestampMs': DateTime(2026, 12, 18, 12, 1).millisecondsSinceEpoch,
          'recallTimestamp': 0,
          'contentType': 1,
          'content': {'text': '云端新消息'},
        },
      ],
    );
    addTearDown(client.dispose);
    final model = MessageController(
      client,
      const Peer(id: '2885433', type: 2, name: '测试群'),
      1,
    );
    addTearDown(model.dispose);
    await model.primeLocal();
    expect(model.messages.map((m) => m.id), ['cached_1']);
    await model.load();
    expect(model.messages.map((m) => m.id), ['remote_2']);
    final types = client.requests.map((e) => e.$1).toList();
    expect(types, ['getLocalMessages', 'getMessages']);
  });

  testWidgets('问题5：资料卡二维码图标点击弹出二维码对话框，而非直接复制账号', (tester) async {
    final s = Strings(const Locale('zh'));
    final client = _RegressionClient();
    addTearDown(client.dispose);

    await tester.pumpWidget(
      _wrap(
        Navigator(
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (context, _, _) => Center(
              child: GestureDetector(
                onTap: () => showSenderProfileModal(
                  context,
                  client: client,
                  strings: s,
                  userId: '5655277',
                  initialName: '测试好友',
                  initialAvatar: '',
                ),
                child: const Text('打开资料卡'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开资料卡'));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('二维码'));
    await tester.pumpAndSettle();

    expect(client.lastShareArgs, isNotNull);
    expect(client.lastShareArgs!['chatId'], '5655277');
    expect(find.text('二维码'), findsOneWidget);
    expect(find.text('复制链接'), findsOneWidget);
  });

  testWidgets('问题6：横屏失去焦点并切回窗口后，按 Esc 仍可关闭当前聊天界面', (tester) async {
    tester.view.physicalSize = const Size(1100, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(() => desktopWindowFocused.value = true);

    final client = _RegressionClient(
      conversations: [
        {'chatId': '100', 'chatType': 1, 'name': '好友 100', 'unread': 0},
      ],
    );
    final app = AppController()
      ..locale = const Locale('zh')
      ..phase = AppPhase.home
      ..client = client
      ..user = {'id': '1', 'name': '小云', 'avatarUrl': ''}
      ..generation = 1;
    addTearDown(() {
      app.dispose();
      client.dispose();
    });

    await tester.pumpWidget(YunhugramApp(controller: app));
    await tester.pumpAndSettle();

    final semantics = tester.ensureSemantics();
    try {
      await tester.tap(find.bySemanticsLabel(RegExp('好友 100')));
    } finally {
      semantics.dispose();
    }
    await tester.pumpAndSettle();
    expect(find.byType(MessagePage), findsOneWidget);

    // 模拟窗口最小化/失去焦点导致焦点脱出页面子树，再切回窗口。
    desktopWindowFocused.value = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();

    desktopWindowFocused.value = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();

    expect(find.byType(MessagePage), findsNothing);
  });

  testWidgets('问题7：窗口失去焦点时，当前已打开会话收到新消息也会触发通知提醒', (tester) async {
    const channel = MethodChannel('yunhugram/notifications');
    final notified = <Map<dynamic, dynamic>>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (call) async {
        if (call.method == 'showNotification' && call.arguments is Map) {
          notified.add(Map<dynamic, dynamic>.from(call.arguments as Map));
        }
        return null;
      },
    );
    addTearDown(() {
      desktopWindowFocused.value = true;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      );
    });

    final t1 = DateTime(2026, 12, 18, 12, 0).millisecondsSinceEpoch ~/ 1000;
    final t2 = DateTime(2026, 12, 18, 12, 1).millisecondsSinceEpoch ~/ 1000;
    final t3 = DateTime(2026, 12, 18, 12, 2).millisecondsSinceEpoch ~/ 1000;
    final client = _RegressionClient(
      conversations: [
        {
          'chatId': '100',
          'chatType': 1,
          'name': '好友 100',
          'unreadMsg': 0,
          'chatContent': '旧消息',
          'sendTimestamp': t1,
        },
      ],
    );
    final home = HomeController(client, 1, accountId: 'u1');
    addTearDown(() {
      home.dispose();
      client.dispose();
    });

    await tester.pumpWidget(
      _wrap(
        HomeNotificationOverlay(
          home: home,
          selectedKey: '1:100',
          onOpen: (_) {},
          child: const SizedBox.expand(),
        ),
      ),
    );
    await home.refresh(force: true);
    await tester.pump();

    // 窗口聚焦时，当前打开会话不弹通知。
    desktopWindowFocused.value = true;
    client.conversations = [
      {
        'chatId': '100',
        'chatType': 1,
        'name': '好友 100',
        'unreadMsg': 1,
        'chatContent': '聚焦时新消息',
        'sendTimestamp': t2,
      },
    ];
    await home.refresh(force: true);
    await tester.pump();
    expect(notified, isEmpty);

    // 窗口失去焦点时，当前已打开会话收到新消息必须提醒。
    desktopWindowFocused.value = false;
    client.conversations = [
      {
        'chatId': '100',
        'chatType': 1,
        'name': '好友 100',
        'unreadMsg': 2,
        'chatContent': '后台收到新消息',
        'sendTimestamp': t3,
      },
    ];
    await home.refresh(force: true);
    await tester.pump();
    expect(notified, hasLength(1));
    expect(notified.single['chatId'], '100');
    expect(notified.single['body'], '后台收到新消息');
  });

  test('复查：含未加引号或中文引号说明的 Markdown 链接可解析并点击', () {
    final normalized = normalizeMarkdownLinks(
      '查看 [官网](https://example.com 官方首页) 与 [说明](https://example.com/a “详情”)',
    );
    expect(normalized, contains('[官网](https://example.com "官方首页")'));
    expect(normalized, contains('[说明](https://example.com/a "详情")'));
    final preview = buildBubbleMarkdownDocument(
      '查看 [官网](https://example.com 官方首页)',
      const TextStyle(fontSize: 15, color: Color(0xff000000)),
      linkColor: const Color(0xff229af0),
      codeBackground: const Color(0x11000000),
    );
    expect(preview.links, hasLength(1));
    expect(preview.links.single.href, 'https://example.com');
  });

  test('复查：断网发送保留待发时钟消息，重连后自动补发并清理待发状态', () async {
    final client = _RegressionClient(failSendNetwork: true);
    addTearDown(client.dispose);
    final model = MessageController(
      client,
      const Peer(id: '100', type: 1, name: '好友 100'),
      1,
    );
    addTearDown(model.dispose);

    final ok = await model.send('断网测试消息');
    expect(ok, isFalse);
    expect(model.messages.any((m) => m.pending && m.text == '断网测试消息'), isTrue);

    client.failSendNetwork = false;
    client.emit({'@type': 'updateConnection', 'generation': 1, 'state': 'connected'});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(client.sendCalls, 2);
    expect(model.messages.any((m) => m.pending), isFalse);
  });
}
