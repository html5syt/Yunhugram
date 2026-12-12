import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/app/app.dart';
import 'package:yunhugram/app/controller.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/messages/info/chat_board.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/theme/theme.dart';

class _FullFakeClient implements CoreClient {
  final _updates = StreamController<Map<String, dynamic>>.broadcast();
  final calls = <String>[];

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  @override
  Future<Map<String, dynamic>> request(
    String kind, [
    Map<String, dynamic> args = const {},
  ]) async {
    calls.add(kind);
    return switch (kind) {
      'getConversations' => {
        'list': [
          {
            'chatId': 'g1',
            'chatType': 2,
            'name': '研发交流群',
            'avatarUrl': '',
            'chatContent': '最新消息',
            'timestampMs': 1700000000000,
            'unreadMessage': 3,
            'doNotDisturb': 0,
          },
        ],
      },
      'getContacts' => {'list': <Map<String, dynamic>>[]},
      'getMessages' => {'list': <Map<String, dynamic>>[], 'hasMore': false},
      'getGroupInfo' => {
        'group': {
          'groupId': 'g1',
          'name': '研发交流群',
          'headcount': 20,
          'permissionLevel': 100,
        },
      },
      'getChatBoard' => {
        'boards': [
          {'botId': 'b1', 'botName': '值班助手', 'content': '看板一内容', 'contentType': 1},
          {'botId': 'b2', 'botName': '发布助手', 'content': '看板二内容', 'contentType': 1},
        ],
        'board': {'botId': 'b1', 'botName': '值班助手', 'content': '看板一内容', 'contentType': 1},
      },
      'getBotCommands' => {'commands': <Map<String, dynamic>>[]},
      _ => const {},
    };
  }

  @override
  void dispose() => _updates.close();
}

void main() {
  test('四套内置主题色板与深色蓝灰主题色值准确', () {
    final tinted = tgAccentPalette(
      Brightness.dark,
      TgAccent.classic,
      style: TgThemeStyle.tinted,
      desktop: true,
    );
    expect(tinted.surface, const Color(0xff17212b));
    expect(tinted.groupedSurface, const Color(0xff0e1621));

    final night = tgAccentPalette(
      Brightness.dark,
      TgAccent.classic,
      style: TgThemeStyle.night,
    );
    expect(night.surface, const Color(0xff181819));
    expect(night.groupedSurface, const Color(0xff000000));

    final day = tgAccentPalette(
      Brightness.light,
      TgAccent.classic,
      style: TgThemeStyle.day,
    );
    expect(day.chat.outgoing.fill, const Color(0xffe3f1fc));
  });

  testWidgets('多群看板支持分段展示、点击切换与展开全部看板列表', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const strings = Strings(Locale('zh'));
    final boards = [
      {'botName': '值班助手', 'content': '第一条公告', 'contentType': 1},
      {'botName': '发布助手', 'content': '第二条公告', 'contentType': 1},
    ];
    var active = 0;

    await tester.pumpWidget(
      TgTheme(
        palette: TgTheme.day,
        child: WidgetsApp(
          color: const Color(0xffffffff),
          home: StatefulBuilder(
            builder: (context, setState) => Align(
              alignment: Alignment.topCenter,
              child: ChatBoardBar(
                strings: strings,
                board: boards[active],
                boards: boards,
                activeIndex: active,
                onCycle: () => setState(() => active = (active + 1) % boards.length),
                onSelectBoard: (i) => setState(() => active = i),
              ),
            ),
          ),
          pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
            settings: settings,
            pageBuilder: (context, _, _) => builder(context),
          ),
        ),
      ),
    );
    expect(find.bySemanticsLabel(RegExp('1/2')), findsOneWidget);
    // 点按看板条切换到第 2 条
    await tester.tapAt(const Offset(100, 24));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel(RegExp('2/2')), findsOneWidget);

    // 点按右侧图钉图标直接进入话题分区样式的群看板子界面
    await tester.tap(find.bySemanticsLabel(strings('allBoards')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('board_tab_all')), findsOneWidget);
    expect(find.byKey(const ValueKey('board_tab_0')), findsOneWidget);
    expect(find.byKey(const ValueKey('board_tab_1')), findsOneWidget);
  });

  testWidgets('桌面端设置以居中弹窗打开，支持内部进入聊天设置四主题页，且横竖屏切换无异常', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = _FullFakeClient();
    final app = AppController()
      ..phase = AppPhase.home
      ..client = client
      ..user = {'id': 'u1', 'name': '测试用户', 'avatarUrl': '', 'phone': ''}
      ..generation = 1;
    addTearDown(app.dispose);

    tester.view.physicalSize = const Size(1100, 700);
    await tester.pumpWidget(YunhugramApp(controller: app));
    await tester.pumpAndSettle();

    // 打开群聊并触发横竖屏来回切换，确认无 InheritedWidget 断言崩溃
    await tester.tap(find.bySemanticsLabel(RegExp('研发交流群')));
    await tester.pumpAndSettle();
    for (final size in const [
      Size(390, 844),
      Size(1100, 700),
      Size(680, 720),
      Size(1100, 700),
    ]) {
      tester.view.physicalSize = size;
      await tester.pump();
      await tester.pumpAndSettle();
    }

    // 桌面端左侧抽屉打开居中设置弹窗 -> 进入聊天设置 -> 看到四套主题卡片
    await tester.tap(find.byKey(const ValueKey('desktop_menu_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('设置').last);
    await tester.pumpAndSettle();
    expect(find.text('我的账号'), findsOneWidget);
    await tester.tap(find.text('聊天设置'));
    await tester.pumpAndSettle();
    expect(find.text('经典'), findsOneWidget);
    expect(find.text('白天'), findsOneWidget);
    expect(find.text('深色'), findsOneWidget);
    expect(find.text('夜间'), findsAtLeastNWidgets(1));

    await tester.tap(find.byKey(const ValueKey('settings_back')));
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });
}
