import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/app/app.dart';
import 'package:yunhugram/app/controller.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/controller.dart';
import 'package:yunhugram/features/home/notification_banner.dart';
import 'package:yunhugram/features/messages/attachment_kind.dart';
import 'package:yunhugram/features/messages/bubbles/bubble.dart';
import 'package:yunhugram/features/messages/bubbles/chat_markdown.dart';
import 'package:yunhugram/features/messages/info/chat_board_page.dart';
import 'package:yunhugram/features/messages/info/chat_board_tabs.dart';
import 'package:yunhugram/features/messages/media/desktop_media_window.dart';
import 'package:yunhugram/features/settings/appearance.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/controls/selection_marks.dart';
import 'package:yunhugram/ui/motion.dart';
import 'package:yunhugram/ui/theme/preferences.dart';
import 'package:yunhugram/ui/theme/theme.dart';

class _NineFakeClient implements CoreClient {
  final _updates = StreamController<Map<String, dynamic>>.broadcast();
  List<Map<String, dynamic>> conversations = [
    {
      'chatId': 'u10',
      'chatType': 1,
      'name': '好友小陈',
      'avatarUrl': '',
      'chatContent': '早上好',
      'sendTimestamp': DateTime(2026, 12, 12, 8, 0).millisecondsSinceEpoch ~/ 1000,
      'unreadMsg': 0,
      'doNotDisturb': false,
    },
  ];

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  @override
  Future<Map<String, dynamic>> request(
    String kind, [
    Map<String, dynamic> args = const {},
  ]) async {
    return switch (kind) {
      'getConversations' => {'list': conversations},
      'getContacts' => {'list': <Map<String, dynamic>>[]},
      _ => const {},
    };
  }

  void pushUpdate(Map<String, dynamic> event) => _updates.add(event);

  @override
  void dispose() => _updates.close();
}

void main() {
  test('TgPreferencesData 完整覆盖非会员 Telegram 设置项并支持 JSON 往返', () {
    const original = TgPreferencesData(
      messageTextSize: 18,
      bubbleRadius: 12,
      sendWithEnter: false,
      doubleClickReply: false,
      showQuickReplyButton: false,
      largeEmoji: false,
      replaceEmoji: false,
      use24HourTime: false,
      compactChatList: true,
      desktopNotifications: false,
      notifyPrivate: false,
      notifyGroups: true,
      notifyBots: false,
      showNotificationName: false,
      inAppPreview: false,
      inAppSounds: false,
      inAppVibrate: false,
      useNativeNotifications: true,
      notificationCorner: 'topLeft',
      notificationMaxCount: 5,
      countMutedUnread: true,
      countUnreadChats: true,
      confirmBeforeOpenLinks: false,
      autoDownloadPhotos: false,
      autoDownloadVideos: false,
      autoDownloadFiles: true,
      autoPlayMedia: false,
      loopAnimatedStickers: false,
      showTrayIcon: false,
      closeToTray: false,
      interfaceScale: 1.1,
      reduceAnimations: true,
      powerSavingMode: true,
    );
    final restored = TgPreferencesData.fromJson(original.toJson());
    expect(restored, original);
    expect(restored.animationsDisabled, isTrue);
  });

  test('独立媒体查看器启动参数可完整读写并自动清理临时 JSON 文件', () {
    final media = (
      kind: ChatAttachmentKind.image,
      uri: Uri.parse('https://example.com/a.jpg'),
      name: 'a.jpg',
      seconds: 0,
      bytes: 2048,
      aspect: 1.5,
    );
    final payload = DesktopMediaWindowPayload(
      media: media,
      localeCode: 'zh',
      sender: '测试群友',
      sentAtMs: 1700000000000,
      initialIndex: 0,
      gallery: [
        (
          media: media,
          sender: '测试群友',
          sentAt: DateTime.fromMillisecondsSinceEpoch(1700000000000),
        ),
      ],
    );
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}'
      'yunhugram_test_viewer_${DateTime.now().microsecondsSinceEpoch}.json',
    );
    file.writeAsStringSync(jsonEncode(payload.toJson()), encoding: utf8);
    final parsed = parseMediaViewerArg(['--media-viewer=${file.path}']);
    expect(parsed, isNotNull);
    expect(parsed!.media.name, 'a.jpg');
    expect(parsed.sender, '测试群友');
    expect(parsed.gallery.length, 1);
    expect(file.existsSync(), isFalse);
  });

  testWidgets('群看板左侧布局按钮可切换顶部横条与左侧栏，选中单个看板原地切换为全屏文档容器', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final boards = [
      {
        'botId': 'b1',
        'botName': '值班助手',
        'content': '**今日值班**：张三',
        'contentType': 2,
      },
      {
        'botId': 'b2',
        'botName': '欢迎助手',
        'content': '成员：25 人\n最近变动：测试加入',
        'contentType': 1,
      },
    ];

    await tester.pumpWidget(
      TgTheme(
        palette: tgAccentPalette(
          Brightness.light,
          TgAccent.classic,
          desktop: true,
        ),
        child: WidgetsApp(
          color: const Color(0xffffffff),
          home: ChatBoardsPage(
            strings: const Strings(Locale('zh')),
            boards: boards,
            groupTitle: '假的全员群',
            onBack: () {},
          ),
          pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
            settings: settings,
            pageBuilder: (context, _, _) => builder(context),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 默认顶部横条 + 全部选项卡以群消息气泡样式渲染，且无内联「全屏查看」按钮
    expect(find.byType(ChatBoardTopicStrip), findsOneWidget);
    expect(find.byType(ChatBoardTopicSidebar), findsNothing);
    expect(find.byType(MessageBubble), findsNWidgets(2));
    expect(find.text('全屏查看'), findsNothing);

    // 点击左侧分栏图标切换到左侧竖排话题栏
    await tester.tap(find.byKey(const ValueKey('board_layout_toggle')));
    await tester.pumpAndSettle();
    expect(find.byType(ChatBoardTopicSidebar), findsOneWidget);
    expect(find.byType(ChatBoardTopicStrip), findsNothing);

    // 选择对应看板，原地切换为全屏文档容器（替换消息容器，而非新开页面）
    await tester.tap(find.byKey(const ValueKey('board_tab_1')));
    await tester.pumpAndSettle();
    expect(find.byType(MessageBubble), findsNothing);
    expect(find.byType(ChatDocumentView), findsOneWidget);
    expect(find.textContaining('成员：25 人'), findsOneWidget);

    // 切回顶部横条 + 全部选项卡，恢复群消息气泡视图
    await tester.tap(find.byKey(const ValueKey('board_layout_toggle')));
    await tester.pumpAndSettle();
    expect(find.byType(ChatBoardTopicStrip), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('board_tab_all')));
    await tester.pumpAndSettle();
    expect(find.byType(MessageBubble), findsNWidgets(2));
  });

  testWidgets('通知协调器不在窗口内绘制自定义通知横幅，而是同步托盘并发送到原生通知通道', (
    tester,
  ) async {
    final trayCalls = <MethodCall>[];
    final notifCalls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('yunhugram/tray'),
          (call) async {
            trayCalls.add(call);
            return null;
          },
        );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('yunhugram/notifications'),
          (call) async {
            notifCalls.add(call);
            if (call.method == 'hasPermission' ||
                call.method == 'requestPermission') {
              return true;
            }
            return null;
          },
        );
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('yunhugram/tray'), null);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            const MethodChannel('yunhugram/notifications'),
            null,
          );
    });

    final client = _NineFakeClient();
    final app = AppController()
      ..phase = AppPhase.home
      ..client = client
      ..generation = 1;
    final home = HomeController(client, 1, accountId: 'u1');
    addTearDown(() {
      home.dispose();
      app.dispose();
      client.dispose();
    });

    await home.refresh();

    await tester.pumpWidget(
      TgPreferences(
        data: app.preferences,
        child: TgTheme(
          palette: tgAccentPalette(
            Brightness.light,
            TgAccent.classic,
            desktop: false,
          ),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: HomeNotificationOverlay(
              home: home,
              app: app,
              selectedKey: null,
              onOpen: (_) {},
              child: const Text('主内容区'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 模拟新消息到来
    client.conversations = [
      {
        'chatId': 'u10',
        'chatType': 1,
        'name': '好友小陈',
        'avatarUrl': '',
        'chatContent': '你看到了吗？',
        'sendTimestamp': DateTime(2026, 12, 12, 9, 30).millisecondsSinceEpoch ~/ 1000,
        'unreadMsg': 1,
        'doNotDisturb': false,
      },
    ];
    await home.refresh();
    await tester.pumpAndSettle();

    // 窗口内不会出现旧版自定义应用内通知横幅，而是发往系统/独立通知通道
    expect(find.text('你看到了吗？'), findsNothing);
    final shown = notifCalls.where((c) => c.method == 'showNotification');
    expect(shown.length, 1);
    final args = Map<String, dynamic>.from(shown.first.arguments as Map);
    expect(args['title'], '好友小陈');
    expect(args['body'], '你看到了吗？');
  });

  testWidgets('聊天设置页包含发送消息方式单选与复选框，且桌面抽屉采用清爽抬头与底部关于栏', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = _NineFakeClient();
    final app = AppController()
      ..phase = AppPhase.home
      ..client = client
      ..user = {'id': '2885433', 'name': 'Mr. Tim', 'avatarUrl': '', 'phone': ''}
      ..generation = 1;
    addTearDown(() {
      app.dispose();
      client.dispose();
    });

    await tester.pumpWidget(
      TgPreferences(
        data: app.preferences,
        child: TgTheme(
          palette: tgAccentPalette(
            Brightness.light,
            TgAccent.classic,
            desktop: true,
          ),
          child: WidgetsApp(
            color: const Color(0xffffffff),
            home: AppearancePage(app: app, embedded: true),
            pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
              settings: settings,
              pageBuilder: (context, _, _) => builder(context),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('按 Ctrl+Enter 键发送消息'),
      220,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('按回车键发送消息'), findsOneWidget);
    expect(find.text('按 Ctrl+Enter 键发送消息'), findsOneWidget);
    expect(find.byType(TgRadioMark), findsAtLeastNWidgets(4));
    expect(find.byType(TgCheckboxMark), findsAtLeastNWidgets(4));

    await tester.tap(find.text('按 Ctrl+Enter 键发送消息'));
    await tester.pumpAndSettle();
    expect(app.preferences.sendWithEnter, isFalse);

    // 验证桌面抽屉含 Yunhugram Desktop 版本底栏与清爽抬头
    await tester.pumpWidget(YunhugramApp(controller: app));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('desktop_menu_button')));
    await tester.pumpAndSettle();
    expect(find.text('Yunhugram Desktop'), findsOneWidget);
    expect(find.text('Mr. Tim'), findsOneWidget);
    expect(TgMotion.easeOutQuint, const Cubic(0.23, 1.0, 0.32, 1.0));
    await tester.pumpWidget(const SizedBox());
  });
}
