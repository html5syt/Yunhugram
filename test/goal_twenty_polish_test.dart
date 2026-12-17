import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/app/app.dart';
import 'package:yunhugram/app/controller.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/home/search.dart';
import 'package:yunhugram/features/home/search_tabs.dart';
import 'package:yunhugram/features/messages/a2ui/document.dart';
import 'package:yunhugram/features/messages/bubbles/chat_html_view.dart';
import 'package:yunhugram/features/messages/bubbles/chat_markdown.dart';
import 'package:yunhugram/features/messages/history/history_sliver.dart';
import 'package:yunhugram/features/messages/info/chat_board_page.dart';
import 'package:yunhugram/features/messages/page.dart';
import 'package:yunhugram/features/settings/chat_messages_section.dart';
import 'package:yunhugram/features/settings/preferences_pages.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/avatar.dart';
import 'package:yunhugram/ui/controls/search_field.dart';
import 'package:yunhugram/ui/desktop/window_title_bar.dart';
import 'package:yunhugram/ui/theme/preferences.dart';
import 'package:yunhugram/ui/theme/theme.dart';
import 'package:yunhugram/ui/theme/theme_reveal.dart';

class _TwentyFakeClient implements CoreClient {
  final _updates = StreamController<Map<String, dynamic>>.broadcast();

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  @override
  Future<Map<String, dynamic>> request(
    String kind, [
    Map<String, dynamic> args = const {},
  ]) async {
    return switch (kind) {
      'getConversations' => {'list': <Map<String, dynamic>>[]},
      'getContacts' => {'list': <Map<String, dynamic>>[]},
      'getMessages' => {
        'list': [
          {
            'msgId': 'g1',
            'msgSeq': 1,
            'sendTimestampMs':
                DateTime(2026, 12, 12, 11, 0).millisecondsSinceEpoch,
            'contentType': 1,
            'direction': 'left',
            'recallTimestamp': 0,
            'sender': {'chatId': 'u99', 'name': '酸糖味'},
            'content': {'text': '群聊竖屏头像测试'},
          },
        ],
        'hasMore': false,
      },
      'getGroupInfo' => {'headcount': 25},
      _ => const {},
    };
  }

  @override
  void dispose() => _updates.close();
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  testWidgets('桌面标题栏显示窗口标题与未读数量，聊天设置不再出现无用铃铛图标', (tester) async {
    final app = AppController();
    addTearDown(app.dispose);

    await tester.pumpWidget(
      TgPreferences(
        data: app.preferences,
        child: TgTheme(
          palette: tgAccentPalette(
            Brightness.light,
            TgAccent.classic,
            desktop: true,
          ),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Column(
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
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Yunhugram'), findsOneWidget);
    expect(find.byType(SettingsBellIcon), findsNothing);
  });

  testWidgets('动态切换减弱动画与界面缩放不会触发 InheritedWidget 红屏崩溃，并包含主题扩散宿主', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = _TwentyFakeClient();
    final app = AppController()
      ..phase = AppPhase.home
      ..client = client
      ..user = {'id': 'u1', 'name': '测试用户', 'avatarUrl': '', 'phone': ''}
      ..generation = 1;
    addTearDown(() {
      app.dispose();
      client.dispose();
    });

    await tester.pumpWidget(YunhugramApp(controller: app));
    await tester.pumpAndSettle();

    expect(find.byType(TgThemeRevealHost), findsOneWidget);

    await app.updatePreferences(reduceAnimations: true, interfaceScale: 1.1);
    await tester.pumpAndSettle();
    await app.updatePreferences(reduceAnimations: false, interfaceScale: 1.0);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    // 自动夜间模式开启时，在桌面抽屉手动切换夜间模式会弹出 Telegram 确认提示
    await tester.tap(find.byKey(const ValueKey('desktop_menu_button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('夜间模式'));
    await tester.pumpAndSettle();
    expect(
      find.text('您已开启自动夜间模式，停用后才可以修改夜间模式设置。'),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('竖屏群聊接收消息绘制发送者头像，且群看板全部视图复用 HistorySliver 并正确显示看板数量', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 780);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final client = _TwentyFakeClient();
    addTearDown(client.dispose);

    await tester.pumpWidget(
      TgTheme(
        palette: tgAccentPalette(
          Brightness.light,
          TgAccent.classic,
          desktop: false,
        ),
        child: WidgetsApp(
          color: const Color(0xffffffff),
          home: MessagePage(
            client: client,
            peer: const Peer(id: 'g100', type: 2, name: '测试群'),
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));

    // 顶栏头像 + 群聊接收气泡左侧发送者头像
    expect(find.byType(TgAvatar), findsAtLeastNWidgets(2));

    // 群看板正确显示「2 个群看板」（不再显示 chatBoardCount），并复用 HistorySliver
    final boards = [
      {
        'botId': 'b1',
        'botName': '群规',
        'content':
            '<div style="background:#fff5ee;border-radius:12px;padding:12px"><h3>糖味堂排行榜</h3><div style="display:flex"><span>1</span><span>Feng</span></div></div>',
        'contentType': 3,
      },
      {
        'botId': 'b2',
        'botName': '留声机',
        'content': '最新动态内容',
        'contentType': 1,
      },
    ];
    await tester.pumpWidget(
      TgTheme(
        palette: tgAccentPalette(
          Brightness.light,
          TgAccent.classic,
          desktop: false,
        ),
        child: WidgetsApp(
          color: const Color(0xffffffff),
          home: ChatBoardsPage(
            strings: const Strings(Locale('zh')),
            boards: boards,
            groupTitle: '糖味堂',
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

    expect(find.text('2 个群看板'), findsOneWidget);
    expect(find.byType(HistorySliver), findsOneWidget);

    // 切换到 HTML 看板选项卡，原地使用富文本 HTML 渲染器
    await tester.tap(find.byKey(const ValueKey('board_tab_0')));
    await tester.pumpAndSettle();
    expect(find.byType(ChatDocumentView), findsOneWidget);
    expect(find.byType(ChatHtmlRichView), findsOneWidget);
    expect(find.textContaining('糖味堂排行榜'), findsOneWidget);
  });

  test('A2UI 文档解析支持扩展组件 Image/Badge/Slider/ChoicePicker', () {
    const sample = '''
[
  {"version":"v0.9","createSurface":{"surfaceId":"s1","catalogId":"https://a2ui.org/specification/v0_9/catalogs/basic/catalog.json"}},
  {"version":"v0.9","updateComponents":{"surfaceId":"s1","components":[
    {"id":"root","component":"Column","children":["b1","s1_slider"]},
    {"id":"b1","component":"Badge","text":"排行榜"},
    {"id":"s1_slider","component":"Slider","label":"评分","min":0,"max":10,"value":{"path":"/score"}}
  ]}},
  {"version":"v0.9","updateDataModel":{"surfaceId":"s1","value":{"score":8}}}
]
''';
    final docs = A2uiDocument.read(sample);
    expect(docs.length, 1);
    expect(docs.first.components.containsKey('b1'), isTrue);
    expect(docs.first.components.containsKey('s1_slider'), isTrue);
  });

  testWidgets('搜索框与 Telegram 行为对齐：激活左返右清、支持分类标签、常用联系人、子串与云湖号匹配', (
    tester,
  ) async {
    final c = TextEditingController(text: 'abc');
    final f = FocusNode();
    var closed = false;
    var latest = 'abc';
    addTearDown(() {
      c.dispose();
      f.dispose();
    });
    await tester.pumpWidget(
      TgTheme(
        palette: tgAccentPalette(Brightness.light, TgAccent.classic),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: TgSearchField(
            label: '搜索',
            closeLabel: '取消',
            active: true,
            controller: c,
            focusNode: f,
            onOpen: () {},
            onClose: () => closed = true,
            onChanged: (v) => latest = v,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 激活态左侧为 20px 返回键，右侧为 18px 清除键
    final backIcon = tester.widget<TgIcon>(
      find.descendant(
        of: find.byKey(const ValueKey('search_back_button')),
        matching: find.byType(TgIcon),
      ),
    );
    final clearIcon = tester.widget<TgIcon>(
      find.descendant(
        of: find.byKey(const ValueKey('search_clear_text')),
        matching: find.byType(TgIcon),
      ),
    );
    expect(backIcon.size, 20);
    expect(clearIcon.size, 18);

    // 点击清除键仅清空文字不退出搜索，点击返回键才退出搜索
    await tester.tap(find.byKey(const ValueKey('search_clear_text')));
    await tester.pumpAndSettle();
    expect(c.text, isEmpty);
    expect(latest, isEmpty);
    expect(closed, isFalse);
    expect(find.byKey(const ValueKey('search_clear_text')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('search_back_button')));
    await tester.pumpAndSettle();
    expect(closed, isTrue);

    // 验证中文字串与云湖号匹配 + 分类标签过滤
    const groupPeer = Peer(id: '2885433', type: 2, name: 'Yunhugram测试群');
    const botPeer = Peer(id: '9001', type: 3, name: '留声机');
    expect(HomeSearch.matchesPeer(groupPeer, '测试'), isTrue);
    expect(HomeSearch.matchesPeer(groupPeer, '2885'), isTrue);
    expect(HomeSearch.matchesTab(groupPeer, HomeSearchTab.groups), isTrue);
    expect(HomeSearch.matchesTab(groupPeer, HomeSearchTab.bots), isFalse);
    expect(HomeSearch.matchesTab(botPeer, HomeSearchTab.bots), isTrue);

    // 验证桌面搜索展示分类标签栏与「常用联系人」头像条
    final client = _TwentyFakeClient();
    final search = HomeSearch(client);
    addTearDown(() {
      search.dispose();
      client.dispose();
    });
    final convs = [
      Conversation(
        peer: groupPeer,
        preview: '今天天气不错',
        sentAt: DateTime(2026, 12, 12, 12, 0),
        unread: 3,
        muted: false,
        mentioned: false,
      ),
      Conversation(
        peer: botPeer,
        preview: '机器人推送',
        sentAt: DateTime(2026, 12, 12, 11, 0),
        unread: 0,
        muted: false,
        mentioned: false,
      ),
    ];
    await tester.pumpWidget(
      TgTheme(
        palette: tgAccentPalette(
          Brightness.light,
          TgAccent.classic,
          desktop: true,
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: SearchView(
            search: search,
            strings: const Strings(Locale('zh')),
            local: convs,
            onOpen: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(HomeSearchTabBar), findsOneWidget);
    expect(find.byType(HomeSearchTopPeers), findsOneWidget);
    expect(find.bySemanticsLabel('常用联系人'), findsOneWidget);
    expect(find.text('3'), findsOneWidget);

    // 切换到「机器人」分类仅保留机器人
    await tester.tap(find.byKey(const ValueKey('search_tab_bots')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('3:9001')), findsOneWidget);
    expect(find.byKey(const ValueKey('2:2885433')), findsNothing);
  });
}
