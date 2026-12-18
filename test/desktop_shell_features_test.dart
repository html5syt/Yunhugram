import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/app/app.dart';
import 'package:yunhugram/app/controller.dart';
import 'package:yunhugram/app/instance_lock.dart';
import 'package:yunhugram/core/account_vault.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/auth/account_conflict_page.dart';
import 'package:yunhugram/features/home/controller.dart';
import 'package:yunhugram/features/home/draft_store.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/home/notification_banner.dart';
import 'package:yunhugram/features/home/search.dart';
import 'package:yunhugram/features/home/search_tabs.dart';
import 'package:yunhugram/features/messages/attachment_kind.dart';
import 'package:yunhugram/features/messages/controller.dart';
import 'package:yunhugram/features/messages/media/desktop_media_window.dart';
import 'package:yunhugram/features/messages/page.dart';
import 'package:yunhugram/features/settings/chat_messages_section.dart';
import 'package:yunhugram/features/settings/preferences_pages.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/desktop/desktop_drop.dart';
import 'package:yunhugram/ui/desktop/window_title_bar.dart';
import 'package:yunhugram/ui/toast.dart';
import 'package:yunhugram/ui/theme/preferences.dart';
import 'package:yunhugram/ui/theme/theme.dart';
import 'package:yunhugram/ui/theme/theme_reveal.dart';
import 'package:yunhugram/ui/theme/window_chrome.dart';

class _ShellFakeClient implements CoreClient {
  _ShellFakeClient({
    this.conversations = const [],
    this.localMessages = const [],
    this.remoteMessages = const [],
  });

  List<Map<String, dynamic>> conversations;
  final List<Map<String, dynamic>> localMessages;
  final List<Map<String, dynamic>> remoteMessages;
  final _updates = StreamController<Map<String, dynamic>>.broadcast();
  final requests = <(String, Map<String, dynamic>)>[];

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    requests.add((type, Map<String, dynamic>.from(args)));
    return switch (type) {
      'getConversations' => {'list': conversations},
      'getContacts' => {'list': const <Map<String, dynamic>>[]},
      'getStickyChats' => {'sticky': const <Map<String, dynamic>>[]},
      'getLocalMessages' => {'list': localMessages},
      'getMessages' => {'list': remoteMessages, 'hasMore': false},
      _ => {},
    };
  }

  @override
  void dispose() => _updates.close();
}

Widget _shell(Widget child, {TgPalette? palette}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(1100, 740)),
    child: TgPreferences(
      data: const TgPreferencesData(),
      child: TgTheme(palette: palette ?? TgTheme.day, child: child),
    ),
  ),
);

void main() {
  testWidgets('桌面标题栏默认隐藏标题文案，系统标题同步未读数且聊天设置无铃铛图标', (tester) async {
    addTearDown(() => setDesktopWindowTitle('Yunhugram'));
    final app = AppController()..locale = const Locale('zh');
    addTearDown(app.dispose);

    await tester.pumpWidget(
      _shell(
        Column(
          children: [
            const DesktopWindowTitleBar(title: 'Yunhugram'),
            Expanded(
              child: SingleChildScrollView(
                child: ChatMessagesSettingsSection(app: app),
              ),
            ),
          ],
        ),
      ),
    );
    setDesktopWindowTitle('Yunhugram – (287)');
    await tester.pump();

    expect(find.text('Yunhugram – (287)'), findsNothing);
    expect(desktopWindowTitle.value, 'Yunhugram – (287)');
    expect(find.byType(SettingsBellIcon), findsNothing);
  });

  testWidgets('横屏失焦并切回窗口后按 Esc 可关闭聊天，且失焦时当前已打开会话新消息触发提醒', (tester) async {
    tester.view.physicalSize = const Size(1100, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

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
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    });

    final t1 = DateTime(2026, 12, 18, 12, 0).millisecondsSinceEpoch ~/ 1000;
    final t2 = DateTime(2026, 12, 18, 12, 1).millisecondsSinceEpoch ~/ 1000;
    final t3 = DateTime(2026, 12, 18, 12, 2).millisecondsSinceEpoch ~/ 1000;
    final client = _ShellFakeClient(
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

    // 验证窗口失焦再恢复后 Esc 依然可关闭聊天。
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

    // 验证通知协调器：聚焦时静默当前打开会话，失焦时提醒当前打开会话。
    final home = HomeController(client, 1, accountId: 'u1');
    addTearDown(home.dispose);
    await tester.pumpWidget(
      _shell(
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

    desktopWindowFocused.value = true;
    client.conversations = [
      {
        'chatId': '100',
        'chatType': 1,
        'name': '好友 100',
        'unreadMsg': 1,
        'chatContent': '聚焦新消息',
        'sendTimestamp': t2,
      },
    ];
    await home.refresh(force: true);
    await tester.pump();
    expect(notified, isEmpty);

    desktopWindowFocused.value = false;
    client.conversations = [
      {
        'chatId': '100',
        'chatType': 1,
        'name': '好友 100',
        'unreadMsg': 2,
        'chatContent': '失焦新消息',
        'sendTimestamp': t3,
      },
    ];
    await home.refresh(force: true);
    await tester.pump();
    expect(notified, hasLength(1));
    expect(notified.single['chatId'], '100');
    expect(notified.single['body'], '失焦新消息');
  });

  test('独立会话窗口参数解析不含凭据，优先读取本地缓存消息', () async {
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

    final client = _ShellFakeClient(
      localMessages: [
        {
          'msgId': 'cached_1',
          'msgSeq': 1,
          'sendTimestampMs': DateTime(2026, 12, 18, 12, 0).millisecondsSinceEpoch,
          'recallTimestamp': 0,
          'contentType': 1,
          'content': {'text': '本地缓存'},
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
    expect(client.requests.map((e) => e.$1), ['getLocalMessages', 'getMessages']);
  });

  test('视频与动态图统一路由至独立全屏置顶窗口，参数往返编解码并自动清理临时文件', () async {
    expect(
      shouldUseStandaloneFullscreenViewer(
        isVideo: true,
        kind: ChatAttachmentKind.video,
      ),
      isTrue,
    );
    expect(
      shouldUseStandaloneFullscreenViewer(
        isVideo: false,
        kind: ChatAttachmentKind.image,
        animatedWebpOrApng: true,
      ),
      isTrue,
    );
    expect(
      shouldUseStandaloneFullscreenViewer(
        isVideo: false,
        kind: ChatAttachmentKind.image,
      ),
      isFalse,
    );

    final payload = DesktopMediaWindowPayload(
      media: (
        kind: ChatAttachmentKind.video,
        uri: Uri.parse('https://chat-video1.jwznb.com/demo.mp4'),
        name: 'demo.mp4',
        seconds: 12,
        bytes: 4096,
        aspect: 16 / 9,
      ),
      localeCode: 'zh',
      sender: '小云',
      sentAtMs: DateTime(2026, 12, 18, 18, 0).millisecondsSinceEpoch,
      isVideo: true,
    );
    final tmp = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}'
      'yh_test_media_${DateTime.now().microsecondsSinceEpoch}.json',
    );
    await tmp.writeAsString(jsonEncode(payload.toJson()));
    final parsed = parseMediaViewerArg(['--media-viewer=${tmp.path}']);
    expect(parsed, isNotNull);
    expect(parsed!.isVideo, isTrue);
    expect(parsed.media.uri, Uri.parse('https://chat-video1.jwznb.com/demo.mp4'));
    expect(parsed.sender, '小云');
    expect(tmp.existsSync(), isFalse);
  });

  test('偏好设置 JSON 往返、草稿 60ms 节流同步与桌面账号排他锁准确工作', () async {
    const prefs = TgPreferencesData(
      messageTextSize: 16,
      bubbleRadius: 14,
      alignMessagesLeftWide: true,
      preferredMicId: 'mic-1',
      chatWallpaperUrl: 'https://example.test/wp.jpg',
      antiRecall: true,
    );
    expect(TgPreferencesData.fromJson(prefs.toJson()), prefs);

    final client = _ShellFakeClient();
    addTearDown(client.dispose);
    final store = ChatDraftStore.instance;
    store.setLocal(client, 'chat_d1', '你好');
    store.setLocal(client, 'chat_d1', '你好世界');
    await Future<void>.delayed(const Duration(milliseconds: 90));
    final syncCalls = client.requests.where((e) => e.$1 == 'syncDraft').toList();
    expect(syncCalls, isNotEmpty);
    expect(syncCalls.last.$2['input'], '你好世界');
    store.clearAndSync(client, 'chat_d1');

    final dir = await Directory.systemTemp.createTemp('yh_lock_test_');
    final lockA = AccountInstanceLock(directory: dir);
    final lockB = AccountInstanceLock(directory: dir);
    final accountId = 'lock_test_${DateTime.now().microsecondsSinceEpoch}';
    addTearDown(() async {
      await lockA.release();
      await lockB.release();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });
    expect(await lockA.tryAcquire(accountId), isTrue);
    expect(await lockB.tryAcquire(accountId), isFalse);
    await lockA.release();
    expect(await lockB.tryAcquire(accountId), isTrue);
  });

  testWidgets('桌面拖放覆盖层、日夜切换宿主、底部轻提示与账号冲突页正常运作', (tester) async {
    final s = Strings(const Locale('zh'));
    var themeToggles = 0;
    var switchedDark = false;

    await tester.pumpWidget(
      _shell(
        Navigator(
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (_, _, _) => TgThemeRevealHost(
              brightness: Brightness.light,
              child: Builder(
                builder: (context) => Stack(
              children: [
                Column(
                  children: [
                    GestureDetector(
                      onTap: () => TgThemeRevealHost.run(
                        context,
                        () {
                          themeToggles++;
                          switchedDark = !switchedDark;
                        },
                        toDark: !switchedDark,
                      ),
                      child: const Text('切换主题'),
                    ),
                    GestureDetector(
                      onTap: () => showTgToast(context, '已保存提示'),
                      child: const Text('弹出提示'),
                    ),
                  ],
                ),
                const DesktopFileDropOverlay(
                  title: '松手发送文件',
                  subtitle: '支持图片、视频和文档',
                ),
              ],
            ),
          ),
        ),
      ),
    ),
      ),
    );

    await tester.tap(find.text('切换主题'));
    await tester.pump();
    await tester.tap(find.text('切换主题'));
    await tester.pump();
    expect(themeToggles, 2);
    expect(switchedDark, isFalse);

    DesktopFileDrop.instance.handleDragEnter(2);
    await tester.pump();
    expect(find.text('松手发送文件'), findsOneWidget);
    DesktopFileDrop.instance.handleDragLeave();
    await tester.pump();

    await tester.tap(find.text('弹出提示'));
    await tester.pump();
    expect(find.text('已保存提示'), findsOneWidget);
    await tester.pump(const Duration(seconds: 3));

    await tester.pumpWidget(
      _shell(
        AccountConflictPage(
          strings: s,
          conflictAccountId: '100',
          accounts: const [
            AccountProfile('100', '当前账号', ''),
            AccountProfile('200', '备用账号', ''),
          ],
          lockedIds: const {'100'},
          busy: false,
          onRecheck: () {},
          onSelectAccount: (_) {},
          onLoginNew: () {},
        ),
      ),
    );
    await tester.pump();
    expect(find.text('备用账号'), findsOneWidget);

    // 验证搜索子串、云湖号与分类过滤。
    const groupPeer = Peer(id: '2885433', type: 2, name: 'Yunhugram测试群');
    const botPeer = Peer(id: '9001', type: 3, name: '留声机');
    expect(HomeSearch.matchesPeer(groupPeer, '测试'), isTrue);
    expect(HomeSearch.matchesPeer(groupPeer, '2885'), isTrue);
    expect(HomeSearch.matchesTab(groupPeer, HomeSearchTab.groups), isTrue);
    expect(HomeSearch.matchesTab(botPeer, HomeSearchTab.bots), isTrue);
  });
}
