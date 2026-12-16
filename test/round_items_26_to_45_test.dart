import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/core/connection_status.dart';
import 'package:yunhugram/features/contacts/add_button.dart';
import 'package:yunhugram/features/contacts/page.dart';
import 'package:yunhugram/features/home/controller.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/home/toolbar.dart';
import 'package:yunhugram/features/messages/a2ui/document.dart';
import 'package:yunhugram/features/messages/bubbles/bubble.dart';
import 'package:yunhugram/features/messages/controller.dart';
import 'package:yunhugram/features/messages/emoji/data.dart';
import 'package:yunhugram/features/messages/emoji/panel.dart';
import 'package:yunhugram/features/messages/emoji/preferences.dart';
import 'package:yunhugram/features/messages/history/history.dart';
import 'package:yunhugram/features/messages/history/recall_particles.dart';
import 'package:yunhugram/features/messages/info/chat_board.dart';
import 'package:yunhugram/features/messages/message.dart';
import 'package:yunhugram/features/messages/message_actions.dart';
import 'package:yunhugram/features/messages/page.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/theme/theme.dart';
import 'package:yunhugram/ui/theme/theme_reveal.dart';

const _sampleA2ui =
    '[{"version":"v0.9","createSurface":{"surfaceId":"s1","catalogId":"${A2uiDocument.catalog}"}},'
    '{"version":"v0.9","updateComponents":{"surfaceId":"s1","components":[{"id":"root","component":"Text","text":"你好"}]}}]';

class _MockClient implements CoreClient {
  _MockClient({
    this.messages = const [],
    this.sticky = const [],
    this.expressions = const [],
  });

  final List<Map<String, dynamic>> messages;
  final List<Map<String, dynamic>> sticky;
  final List<Map<String, dynamic>> expressions;
  final calls = <(String, Map<String, dynamic>)>[];

  @override
  Stream<Map<String, dynamic>> get updates => const Stream.empty();

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    calls.add((type, Map<String, dynamic>.from(args)));
    return switch (type) {
      'getConversations' => {
        'list': [
          {'chatId': 'c1', 'chatType': 1, 'name': '张三', 'timestampMs': 1000},
          {'chatId': 'c2', 'chatType': 1, 'name': '李四', 'timestampMs': 2000},
        ],
      },
      'getContacts' => {'list': const <Map<String, dynamic>>[]},
      'getStickyChats' => {'sticky': sticky},
      'getMessages' => {'list': messages, 'hasMore': false},
      'getExpressions' => {'expressions': expressions},
      'getGroupInfo' => {
        'group': {'groupId': 'g1', 'name': '测试群'},
      },
      'getGroupBoards' => {'boards': const <Map<String, dynamic>>[]},
      'getBotCommands' => {'commands': const <Map<String, dynamic>>[]},
      _ => const <String, dynamic>{},
    };
  }

  @override
  void dispose() {}
}

Widget _wrap(
  Widget child, {
  Size size = const Size(390, 800),
  Brightness brightness = Brightness.light,
}) => MediaQuery(
  data: MediaQueryData(size: size, disableAnimations: true),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: TgTheme(
      palette: tgAccentPalette(brightness, TgAccent.classic),
      child: child,
    ),
  ),
);

void main() {
  const zh = Strings(Locale('zh'));
  const en = Strings(Locale('en'));

  test('26: A2UI 与 HTML 不追加外置按钮，Markdown 不显示展开全文按钮', () {
    final a2uiMsg = parseChatMessage({
      'msgId': 'a1',
      'msgSeq': 1,
      'sendTimestampMs': 1000,
      'recallTimestamp': 0,
      'contentType': 14,
      'direction': 'left',
      'content': {'text': _sampleA2ui},
    });
    final htmlMsg = parseChatMessage({
      'msgId': 'h1',
      'msgSeq': 2,
      'sendTimestampMs': 2000,
      'recallTimestamp': 0,
      'contentType': 8,
      'direction': 'left',
      'content': {'text': '<h1>公告</h1><p>正文</p>'},
    });
    final longMd = parseChatMessage({
      'msgId': 'md1',
      'msgSeq': 3,
      'sendTimestampMs': 3000,
      'recallTimestamp': 0,
      'contentType': 3,
      'direction': 'left',
      'content': {'text': List.filled(30, '**重要内容** 这是长 Markdown 文档').join('\n')},
    });

    expect(messageActions(a2uiMsg, zh), isEmpty);
    expect(messageActions(htmlMsg, zh), isEmpty);
    expect(messageActions(longMd, zh), isEmpty);
  });

  testWidgets('26 & 29: 群看板 A2UI 气泡内直接点击全屏查看跳转到对应选项卡', (tester) async {
    int? selectedTab;
    await tester.pumpWidget(
      _wrap(
        ChatBoardsPage(
          groupTitle: '研发群',
          boards: const [
            {
              'botId': 'b1',
              'botName': '值班助手',
              'contentType': 2,
              'content': '**今日值班** 正常',
            },
            {
              'botId': 'b2',
              'botName': '看板机器人',
              'contentType': 1,
              'content': _sampleA2ui,
            },
          ],
          strings: zh,
          onSelectBoard: (index) => selectedTab = index,
          onBack: () {},
        ),
        size: const Size(960, 680),
      ),
    );
    await tester.pump();

    expect(find.text('全部'), findsOneWidget);
    final a2uiBubbleFinder = find.byKey(const ValueKey('board_bubble_1'));
    expect(a2uiBubbleFinder, findsOneWidget);
    final a2uiBubble = tester.widget<MessageBubble>(a2uiBubbleFinder);
    expect(a2uiBubble.actions, isEmpty);
    expect(a2uiBubble.onMedia, isNotNull);
    final rect = tester.getRect(a2uiBubbleFinder);
    await tester.tapAt(Offset(rect.left + 120, rect.center.dy));
    await tester.pump();
    expect(selectedTab, 1);
  });

  testWidgets('27: 图片缩略图未加载完成时点击不触发全屏预览', (tester) async {
    var opened = false;
    final photo = parseChatMessage({
      'msgId': 'img1',
      'msgSeq': 1,
      'sendTimestampMs': 1000,
      'recallTimestamp': 0,
      'contentType': 2,
      'direction': 'left',
      'content': {
        'imageUrl': 'https://chat-img.jwznb.com/unloaded-test.png',
        'imageWidth': 320,
        'imageHeight': 240,
      },
    });
    await tester.pumpWidget(
      _wrap(
        Center(
          child: MessageBubble(
            data: photo,
            strings: zh,
            group: false,
            onMedia: (_) => opened = true,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byType(MessageBubble), warnIfMissed: false);
    await tester.pump();
    expect(opened, isFalse);
  });

  testWidgets('28: 移动端顶栏等待网络点击可直接静默触发重连', (tester) async {
    var retried = 0;
    final conn = ValueNotifier<ConnectionStatus?>(
      (state: 'waiting', retryAtMs: null),
    );
    addTearDown(conn.dispose);
    final searchCtrl = TextEditingController();
    final searchFocus = FocusNode();
    addTearDown(searchCtrl.dispose);
    addTearDown(searchFocus.dispose);
    await tester.pumpWidget(
      _wrap(
        HomeToolbar(
          tab: 0,
          strings: zh,
          connection: conn,
          searching: false,
          sortName: false,
          searchController: searchCtrl,
          searchFocus: searchFocus,
          onSearch: () {},
          onBack: () {},
          onSort: () {},
          onSettings: () {},
          onMenu: (_) {},
          onProfileQr: (_) {},
          onQuery: (_) {},
          onRetryConnection: () => retried++,
        ),
      ),
    );
    await tester.pump(const Duration(seconds: 4));
    expect(find.text(zh('waiting')), findsOneWidget);
    await tester.tap(find.text(zh('waiting')));
    await tester.pump();
    expect(retried, 1);
  });

  testWidgets('31 & 32: 表情面板去除贴纸栏，仅保留表情与收藏并拉取个人表情', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    await tester.runAsync(() async {
      final data = await ChatEmojiData.load();
      await ChatEmojiPreferences.instance.load(data);
    });
    final client = _MockClient(
      expressions: const [
        {'id': 1, 'key': 'a.png', 'url': 'https://chat-img.jwznb.com/a.png'},
      ],
    );
    await tester.pumpWidget(
      _wrap(
        SizedBox(
          width: 390,
          height: 360,
          child: ChatEmojiPanel(
            strings: zh,
            client: client,
            desktop: true,
            onEdit: (_) {},
            onPickSticker: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text(zh('emojiTab')), findsOneWidget);
    expect(find.text(zh('favoritesTab')), findsOneWidget);
    expect(find.text(zh('stickersTab')), findsNothing);

    await tester.tap(find.text(zh('favoritesTab')));
    await tester.pump();
    expect(client.calls.any((c) => c.$1 == 'getExpressions'), isTrue);
    expect(client.calls.any((c) => c.$1 == 'getStickers'), isFalse);
  });

  testWidgets('33: 竖屏联系人页向下滚动隐藏添加按钮，无拖动上滑也能重新出现', (tester) async {
    final controller = HomeController(
      _MockClient(),
      1,
      accountId: 'acc_fab',
    );
    addTearDown(controller.dispose);
    controller.contacts.value = ContactGroup.parse([
      {
        'chatType': 1,
        'data': [
          for (var i = 0; i < 30; i++) {'chatId': 'u$i', 'name': '联系人 $i'},
        ],
      },
    ]);
    await tester.pumpWidget(
      _wrap(
        ContactsView(
          home: controller,
          strings: zh,
          sortName: false,
          onOpen: (_) {},
          onInvite: (_) {},
          onAdd: () {},
        ),
      ),
    );
    await tester.pump();

    final listCenter = tester.getCenter(find.byType(ListView));
    await tester.drag(find.byType(ListView), const Offset(0, -320));
    await tester.pumpAndSettle();
    expect(
      tester.widget<ContactAddMotion>(find.byType(ContactAddMotion)).visible,
      isFalse,
    );

    // 使用不含 dragDetails 的滚轮上滑事件验证添加联系人按钮会重新出现
    tester.binding.handlePointerEvent(
      PointerScrollEvent(
        position: listCenter,
        scrollDelta: const Offset(0, -140),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<ContactAddMotion>(find.byType(ContactAddMotion)).visible,
      isTrue,
    );
  });

  test('34: 置顶聊天同步云端列表并提交置顶与取消置顶请求', () async {
    final client = _MockClient(
      sticky: const [
        {'chatId': 'c1', 'chatType': 1, 'sort': 10},
      ],
    );
    final controller = HomeController(client, 1, accountId: 'acc_pin');
    addTearDown(controller.dispose);
    await controller.refresh(force: true);
    expect(controller.isPinned('1:c1'), isTrue);
    expect(controller.conversations.value.first.peer.id, 'c1');

    controller.togglePin('1:c1');
    expect(controller.isPinned('1:c1'), isFalse);
    await Future<void>.delayed(Duration.zero);
    expect(client.calls.any((c) => c.$1 == 'deleteStickyChat'), isTrue);

    controller.togglePin('1:c2');
    expect(controller.isPinned('1:c2'), isTrue);
    await Future<void>.delayed(Duration.zero);
    expect(client.calls.any((c) => c.$1 == 'addStickyChat'), isTrue);
  });

  test('35 & 37: 翻译键补齐中英一致，非经典主题色重绘桌面发出气泡', () {
    for (final key in const [
      'about',
      'close',
      'addToExpressions',
      'addedToExpressions',
      'pinExpression',
      'prevMatch',
      'nextMatch',
    ]) {
      expect(Strings.zh.containsKey(key), isTrue, reason: 'zh 缺少 $key');
      expect(Strings.en.containsKey(key), isTrue, reason: 'en 缺少 $key');
      expect(zh(key), isNot(key));
      expect(en(key), isNot(key));
    }

    final classicLight = tgAccentPalette(
      Brightness.light,
      TgAccent.classic,
      desktop: true,
    ).desktopBubbles(true);
    final roseLight = tgAccentPalette(
      Brightness.light,
      TgAccent.rose,
      desktop: true,
    ).desktopBubbles(true);
    expect(classicLight.bubble.fill, const Color(0xffeffdde));
    expect(roseLight.bubble.fill, isNot(classicLight.bubble.fill));
  });

  testWidgets('36: 日夜切换动画宿主正确调用回调并完成切换', (tester) async {
    var applied = false;
    await tester.pumpWidget(
      _wrap(
        TgThemeRevealHost(
          brightness: Brightness.light,
          child: Builder(
            builder: (ctx) => GestureDetector(
              onTap: () => TgThemeRevealHost.run(
                ctx,
                () async => applied = true,
                toDark: true,
              ),
              child: const SizedBox.expand(child: Text('switch')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('switch'));
    await tester.pumpAndSettle();
    expect(applied, isTrue);
  });

  testWidgets('39: 聊天记录支持 PgUp/PgDn/Home/End 快捷键翻页与跳转首尾', (tester) async {
    final raw = [
      for (var i = 1; i <= 40; i++)
        {
          'msgId': 'm$i',
          'msgSeq': i,
          'sendTimestampMs':
              DateTime(2026, 5, 1, 10, i).millisecondsSinceEpoch,
          'recallTimestamp': 0,
          'contentType': 1,
          'direction': i.isEven ? 'right' : 'left',
          'content': {'text': '聊天记录第 $i 条'},
        },
    ];
    final client = _MockClient(messages: raw);
    await tester.pumpWidget(
      _wrap(
        MessagePage(
          client: client,
          peer: Peer.fromJson({'chatId': 'u1', 'chatType': 1, 'name': '好友'}),
          generation: 1,
          strings: zh,
        ),
        size: const Size(960, 680),
      ),
    );
    await tester.pump();
    await tester.pump();

    final scroll = tester.state<ScrollableState>(find.byType(Scrollable).first);
    expect(scroll.position.pixels, 0);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.pageUp);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.pageUp);
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, greaterThan(0));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.end);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.end);
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, closeTo(0, 1));

    await tester.sendKeyDownEvent(LogicalKeyboardKey.home);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.home);
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, greaterThan(100));
  });

  testWidgets('41: 多选非连续消息时在行内直接展示选择到这里横线', (tester) async {
    final raw = [
      for (var i = 1; i <= 5; i++)
        {
          'msgId': 's$i',
          'msgSeq': i,
          'sendTimestampMs':
              DateTime(2026, 5, 1, 10, i).millisecondsSinceEpoch,
          'recallTimestamp': 0,
          'contentType': 1,
          'direction': 'left',
          'content': {'text': '多选消息 $i'},
        },
    ];
    final client = _MockClient(messages: raw);
    final peer = Peer.fromJson({'chatId': 'u1', 'chatType': 1, 'name': '好友'});
    final model = MessageController(client, peer, 1);
    addTearDown(model.dispose);
    await model.load();

    ChatMessage? rangeTarget;
    await tester.pumpWidget(
      _wrap(
        MessageHistory(
          model: model,
          strings: zh,
          group: false,
          selectedIds: const {'s1', 's5'},
          onToggleSelect: (_) {},
          onSelectRange: (m) => rangeTarget = m,
        ),
      ),
    );
    await tester.pump();

    final line = find.byKey(const ValueKey('select_up_to_here_line'));
    expect(line, findsOneWidget);
    await tester.tap(line);
    await tester.pump();
    expect(rangeTarget, isNotNull);
  });

  test('42: 撤回粒子控制器生成波浪微粒并激活粒子层', () {
    final particles = RecallParticleController();
    addTearDown(particles.dispose);
    particles.spawn(
      const ui.Rect.fromLTWH(20, 40, 220, 48),
      primary: const Color(0xff229af0),
      secondary: const Color(0xff8e9eaa),
    );
    expect(particles.isActive, isTrue);
    expect(particles.bursts.single.particles.length, greaterThan(40));
  });
}
