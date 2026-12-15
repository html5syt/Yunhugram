import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/app/app.dart';
import 'package:yunhugram/app/controller.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/bots/bot_menu_button.dart';
import 'package:yunhugram/features/messages/bubbles/bubble.dart';
import 'package:yunhugram/features/messages/bubbles/bubble_markdown.dart';
import 'package:yunhugram/features/messages/bubbles/chat_markdown.dart';
import 'package:yunhugram/features/messages/emoji/dock.dart';
import 'package:yunhugram/features/messages/info/chat_board.dart';
import 'package:yunhugram/features/messages/page.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/theme/theme.dart';

class _PolishFakeClient implements CoreClient {
  final _updates = StreamController<Map<String, dynamic>>.broadcast();

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  @override
  Future<Map<String, dynamic>> request(
    String kind, [
    Map<String, dynamic> args = const {},
  ]) async {
    return switch (kind) {
      'getConversations' => {
        'list': [
          {
            'chatId': 'bot1',
            'chatType': 3,
            'name': '每日登录金币bot',
            'avatarUrl': '',
            'chatContent': '今日奖励已到账',
            'timestampMs': DateTime(2026, 12, 12, 9, 0).millisecondsSinceEpoch,
            'unreadMessage': 0,
            'doNotDisturb': 0,
          },
        ],
      },
      'getContacts' => {'list': <Map<String, dynamic>>[]},
      'getMessages' => {
        'list': [
          {
            'msgId': 'm3',
            'msgSeq': 3,
            'sendTimestampMs':
                DateTime(2026, 12, 12, 9, 0).millisecondsSinceEpoch,
            'contentType': 3,
            'direction': 'left',
            'recallTimestamp': 0,
            'sender': {'chatId': 'bot1', 'name': '每日登录金币bot'},
            'content': {
              'text':
                  '# 每日登录奖励\n已领取 **10 金币**\n- 连续登录 3 天\n- 明日可领 15 金币\n- 更多说明\n- 第六行\n- 第七行',
              'buttons': '[[{"text":"领取奖励","actionType":3,"value":"claim"}]]',
              'parent': '值班助手: **重要通知** 请查看 `README.md`',
            },
          },
          {
            'msgId': 'm2',
            'msgSeq': 2,
            'sendTimestampMs':
                DateTime(2026, 12, 9, 9, 0).millisecondsSinceEpoch,
            'contentType': 1,
            'direction': 'left',
            'recallTimestamp': 0,
            'sender': {'chatId': 'bot1', 'name': '每日登录金币bot'},
            'content': {
              'text': '欢迎使用每日登录金币机器人！',
              'buttons': '[[{"text":"签到","actionType":3,"value":"sign"}]]',
            },
          },
          {
            'msgId': 'm1',
            'msgSeq': 1,
            'sendTimestampMs':
                DateTime(2026, 12, 5, 9, 0).millisecondsSinceEpoch,
            'contentType': 14,
            'direction': 'left',
            'recallTimestamp': 0,
            'sender': {'chatId': 'bot1', 'name': '每日登录金币bot'},
            'content': {'text': '卡片内容', 'form': '{"components":[]}'},
          },
        ],
        'hasMore': false,
      },
      'getBotCommands' => {
        'commands': [
          {
            'id': 1,
            'kind': 1,
            'name': '签到',
            'description': '每日签到',
            'botName': '每日登录金币bot',
            'hint': '',
            'defaultText': '',
            'form': '',
          },
        ],
      },
      _ => const {},
    };
  }

  @override
  void dispose() => _updates.close();
}

void main() {
  test('被引用消息的 Markdown 文本会正确解析为粗体与行内代码样式', () {
    final span = buildInlineMarkdownSpan(
      '**重要通知** 请查看 `README.md` 与 [文档](https://example.com)',
      const TextStyle(fontSize: 13, color: Color(0xff222222)),
      linkColor: const Color(0xff168acd),
      codeBackground: const Color(0x1a000000),
    );
    var hasBold = false;
    var hasCode = false;
    var hasLink = false;
    void walk(InlineSpan node) {
      if (node is TextSpan) {
        if (node.style?.fontWeight == FontWeight.w700) hasBold = true;
        if (node.style?.fontFamily == 'monospace') hasCode = true;
        if (node.style?.decoration == TextDecoration.underline) hasLink = true;
        for (final child in node.children ?? const <InlineSpan>[]) {
          walk(child);
        }
      }
    }

    walk(span);
    expect(hasBold, isTrue);
    expect(hasCode, isTrue);
    expect(hasLink, isTrue);
    expect(span.toPlainText(), contains('重要通知'));
    expect(span.toPlainText(), isNot(contains('**')));
  });

  testWidgets('竖屏机器人消息正常绘制无重绘边界异常，且底部指令按钮与表情按钮尺寸一致', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(450, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = _PolishFakeClient();
    addTearDown(client.dispose);

    await tester.pumpWidget(
      TgTheme(
        palette: tgAccentPalette(
          Brightness.dark,
          TgAccent.classic,
          desktop: false,
        ),
        child: WidgetsApp(
          color: const Color(0xff000000),
          home: MessagePage(
            client: client,
            peer: const Peer(id: 'bot1', type: 3, name: '每日登录金币bot'),
            generation: 1,
            strings: const Strings(Locale('zh')),
          ),
          pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
            settings: settings,
            pageBuilder: (context, _, _) => builder(context),
          ),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(MessageBubble), findsNWidgets(3));
    final botBtnSize = tester.getSize(find.byType(BotMenuButton));
    final emojiBtnSize = tester.getSize(find.byType(ChatEmojiToggle));
    expect(botBtnSize, const Size(42, 44));
    expect(emojiBtnSize, const Size(42, 44));
  });

  testWidgets('右键消息菜单展示全屏查看入口，并可进入全屏阅读页', (tester) async {
    tester.view.physicalSize = const Size(1100, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = _PolishFakeClient();
    addTearDown(client.dispose);

    await tester.pumpWidget(
      TgTheme(
        palette: tgAccentPalette(
          Brightness.dark,
          TgAccent.classic,
          style: TgThemeStyle.tinted,
          desktop: true,
        ),
        child: WidgetsApp(
          color: const Color(0xff000000),
          home: MessagePage(
            client: client,
            peer: const Peer(id: 'bot1', type: 3, name: '每日登录金币bot'),
            generation: 1,
            strings: const Strings(Locale('zh')),
          ),
          pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
            settings: settings,
            pageBuilder: (context, _, _) => builder(context),
          ),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    final targetBubble = find.byType(MessageBubble).first;
    final rect = tester.getRect(targetBubble);
    final gesture = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.addPointer(location: Offset(rect.left + 80, rect.top + 30));
    await gesture.down(Offset(rect.left + 80, rect.top + 30));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.bySemanticsLabel('全屏查看'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('全屏查看'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 150)),
    );
    await tester.pump();
    expect(find.text('全屏查看'), findsOneWidget);
    expect(find.text('每日登录金币bot'), findsAtLeastNWidgets(1));
  });

  testWidgets('群看板子界面按话题分区展示各看板，并用群消息气泡渲染支持右键全屏查看', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const strings = Strings(Locale('zh'));
    final boards = [
      {
        'botId': 'b1',
        'botName': '值班助手',
        'content': '**今日值班**：张三',
        'contentType': 2,
      },
      {
        'botId': 'b2',
        'botName': '发布助手',
        'content': '新版本已发布，欢迎体验',
        'contentType': 1,
      },
    ];

    await tester.pumpWidget(
      TgTheme(
        palette: tgAccentPalette(
          Brightness.dark,
          TgAccent.classic,
          style: TgThemeStyle.tinted,
          desktop: true,
        ),
        child: WidgetsApp(
          color: const Color(0xff000000),
          home: ChatBoardsPage(
            strings: strings,
            boards: boards,
            groupTitle: '研发交流群',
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

    // 默认在「全部」分区显示 2 条群消息样式看板气泡
    expect(find.text('研发交流群'), findsOneWidget);
    expect(find.text('全部'), findsOneWidget);
    expect(find.text('值班助手'), findsOneWidget);
    expect(find.text('发布助手'), findsOneWidget);
    expect(find.byType(MessageBubble), findsNWidgets(2));

    // 「全部」选项卡下右键看板气泡弹出包含「全屏查看」的菜单，且气泡下方无内联「全屏查看」按钮
    expect(find.text('全屏查看'), findsNothing);
    final bubbleRect = tester.getRect(find.byType(MessageBubble).first);
    final gesture = await tester.createGesture(
      kind: PointerDeviceKind.mouse,
      buttons: kSecondaryMouseButton,
    );
    await gesture.addPointer(
      location: Offset(bubbleRect.left + 120, bubbleRect.top + 30),
    );
    await gesture.down(Offset(bubbleRect.left + 120, bubbleRect.top + 30));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('全屏查看'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // 切换到第二个看板话题分区，原地替换为全屏文档容器（不新开页面）
    await tester.tap(find.byKey(const ValueKey('board_tab_1')));
    await tester.pumpAndSettle();
    expect(find.byType(MessageBubble), findsNothing);
    expect(find.byType(ChatDocumentView), findsOneWidget);
  });

  testWidgets('桌面设置弹窗包含通知与声音、高级设置、字号圆角滑块及全部活动入口', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = _PolishFakeClient();
    final app = AppController()
      ..phase = AppPhase.home
      ..client = client
      ..user = {'id': 'u1', 'name': '测试用户', 'avatarUrl': '', 'phone': ''}
      ..generation = 1;
    addTearDown(app.dispose);

    await tester.pumpWidget(YunhugramApp(controller: app));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('desktop_menu_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();

    expect(find.text('通知与声音'), findsOneWidget);
    expect(find.text('隐私与安全'), findsOneWidget);
    expect(find.text('高级设置'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -180));
    await tester.pumpAndSettle();
    expect(find.text('邀请好友'), findsOneWidget);
    expect(find.text('任务中心'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, 180));
    await tester.pumpAndSettle();

    // 进入通知与声音并切换开关
    await tester.tap(find.text('通知与声音'));
    await tester.pumpAndSettle();
    expect(find.text('应用内提示音'), findsOneWidget);
    await tester.tap(find.text('应用内提示音'));
    await tester.pumpAndSettle();
    expect(app.preferences.inAppSounds, isFalse);

    // 返回并进入高级设置切换快捷键与减弱动画
    await tester.tap(find.bySemanticsLabel('返回'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('高级设置'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('减弱界面动画'),
      180,
      scrollable: find.byType(Scrollable).last,
    );
    await tester.tap(find.text('减弱界面动画'));
    await tester.pumpAndSettle();
    expect(app.preferences.reduceAnimations, isTrue);

    // 高级设置不再重复显示发送快捷键，并提供网络连接超时选项。
    expect(find.text('按 Ctrl+Enter 发送'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('连接超时'),
      180,
      scrollable: find.byType(Scrollable).last,
    );
    final beforeTimeout = app.preferences.connectTimeoutSec;
    await tester.tap(find.text('连接超时'));
    await tester.pumpAndSettle();
    expect(app.preferences.connectTimeoutSec, isNot(beforeTimeout));

    await tester.tap(find.byKey(const ValueKey('settings_back')));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });
}
