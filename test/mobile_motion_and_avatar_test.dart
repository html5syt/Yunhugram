import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/app/app.dart';
import 'package:yunhugram/app/controller.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/controller.dart';
import 'package:yunhugram/features/messages/history/history.dart';
import 'package:yunhugram/features/messages/page.dart';
import 'package:yunhugram/features/profile/heading.dart';
import 'package:yunhugram/features/profile/scroll_heading.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/bar.dart';
import 'package:yunhugram/ui/page_route.dart';
import 'package:yunhugram/ui/theme/theme.dart';

class _PortraitHomeClient implements CoreClient {
  final _updates = StreamController<Map<String, dynamic>>.broadcast();

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  @override
  Future<Map<String, dynamic>> request(
    String kind, [
    Map<String, dynamic> args = const {},
  ]) async => switch (kind) {
    'getConversations' => {
      'list': [
        {
          'chatId': 'u2',
          'chatType': 1,
          'name': '小明',
          'avatarUrl': '',
          'chatContent': '你好',
          'timestampMs': 1700000000000,
          'unreadMessage': 0,
        },
      ],
    },
    'getContacts' => {'list': <Map<String, dynamic>>[]},
    'getMessages' => {'list': <Map<String, dynamic>>[], 'hasMore': false},
    'markRead' => const {},
    _ => const {},
  };

  @override
  void dispose() => _updates.close();
}

class _PrefetchHistoryClient implements CoreClient {
  final _updates = StreamController<Map<String, dynamic>>.broadcast();
  int olderCalls = 0;

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  @override
  Future<Map<String, dynamic>> request(
    String kind, [
    Map<String, dynamic> args = const {},
  ]) async {
    if (kind != 'getMessages') return const {};
    final before = args['before'] as String?;
    if (before == null) {
      return {
        'hasMore': true,
        'list': [
          for (var i = 30; i >= 11; i--)
            {
              'msgId': 'm$i',
              'msgSeq': i,
              'contentType': 1,
              'sendTimestampMs': 1700000000000 + i * 1000,
              'recallTimestamp': 0,
              'direction': 'left',
              'content': {'text': '消息 $i'},
            },
        ],
      };
    }
    olderCalls++;
    return {
      'hasMore': false,
      'list': [
        for (var i = 10; i >= 1; i--)
          {
            'msgId': 'm$i',
            'msgSeq': i,
            'contentType': 1,
            'sendTimestampMs': 1700000000000 + i * 1000,
            'recallTimestamp': 0,
            'direction': 'left',
            'content': {'text': '消息 $i'},
          },
      ],
    };
  }

  @override
  void dispose() => _updates.close();
}

void main() {
  testWidgets('竖屏主界面在线标题显示 Yunhugram，且进入聊天后支持左边缘侧滑返回', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = _PortraitHomeClient();
    final app = AppController()
      ..phase = AppPhase.home
      ..client = client
      ..user = {'id': 'u1', 'name': '我', 'avatarUrl': ''}
      ..generation = 1;
    addTearDown(app.dispose);

    await tester.pumpWidget(YunhugramApp(controller: app));
    client._updates.add({'@type': 'updateConnection', 'generation': 1, 'state': 'online'});
    await tester.pumpAndSettle();

    expect(find.text('Yunhugram'), findsOneWidget);

    // 点击进入会话
    await tester.tap(find.bySemanticsLabel(RegExp('小明')));
    await tester.pumpAndSettle();
    expect(find.byType(MessagePage), findsOneWidget);

    // 从屏幕左边缘右滑超过 1/3 宽度返回主页
    final gesture = await tester.startGesture(const Offset(8, 360));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(36, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(find.byType(MessagePage), findsNothing);
    expect(find.text('Yunhugram'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('移动端资料页点击头像平滑展开至全宽方形，上滑或拖动平滑收起，图标与文字随动变白', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    const strings = Strings(Locale('zh'));
    Color? latestIconColor;

    await tester.pumpWidget(
      TgTheme(
        palette: TgTheme.day,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: ProfileScrollHeading(
            user: const {
              'id': 'g100',
              'name': '测试群聊',
              'avatarUrl': '',
              'subtitle': '42 位成员',
            },
            strings: strings,
            scroll: scroll,
            toolbarBuilder: (_, iconColor, _) {
              latestIconColor = iconColor;
              return TgBar.transparent(
                title: const SizedBox.shrink(),
                leading: TgBarButton(
                  'ic_ab_back',
                  label: strings('back'),
                  iconColor: iconColor,
                  onTap: () {},
                ),
              );
            },
            child: CustomScrollView(
              controller: scroll,
              slivers: [
                const SliverToBoxAdapter(child: ProfileHeadingSpace()),
                SliverList.builder(
                  itemCount: 20,
                  itemBuilder: (_, i) => SizedBox(height: 60, child: Text('行 $i')),
                ),
                const ProfileHeadingFooter(),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final avatarFinder = find.byKey(const ValueKey('profile_avatar_target'));
    expect(avatarFinder, findsOneWidget);
    final initialRect = tester.getRect(avatarFinder);
    expect(initialRect.width, closeTo(138, 1));
    expect(latestIconColor, TgTheme.day.bar.icon);

    // 1. 点击圆形头像展开至全宽方形
    await tester.tap(avatarFinder);
    await tester.pumpAndSettle();
    final expandedRect = tester.getRect(avatarFinder);
    expect(expandedRect.width, closeTo(390, 1));
    expect(expandedRect.height, closeTo(390, 1));
    expect(latestIconColor, const Color(0xffffffff));

    // 2. 再次点击无图展开态平滑收起回圆形
    await tester.tap(avatarFinder);
    await tester.pumpAndSettle();
    final collapsedRect = tester.getRect(avatarFinder);
    expect(collapsedRect.width, closeTo(138, 1));
    expect(latestIconColor, TgTheme.day.bar.icon);

    // 3. 向上滚动列表收进顶栏，头像缩隐
    scroll.jumpTo(ProfileHeading.expandedHeight);
    await tester.pump();
    expect(find.byKey(const ValueKey('profile_avatar_target')), findsNothing);
  });

  testWidgets('移动端 pushTgPage 独立页支持左边缘右滑返回', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      TgTheme(
        palette: TgTheme.day,
        child: WidgetsApp(
          color: const Color(0xffffffff),
          home: Builder(
            builder: (context) => GestureDetector(
              onTap: () => pushTgPage<void>(
                context,
                (_) => const ColoredBox(
                  color: Color(0xffffffff),
                  child: Center(child: Text('子页面')),
                ),
              ),
              child: const ColoredBox(
                color: Color(0xffffffff),
                child: Center(child: Text('首页')),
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
    await tester.tap(find.text('首页'));
    await tester.pumpAndSettle();
    expect(find.text('子页面'), findsOneWidget);

    final gesture = await tester.startGesture(const Offset(8, 360));
    for (var i = 0; i < 6; i++) {
      await gesture.moveBy(const Offset(38, 0));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('子页面'), findsNothing);
    expect(find.text('首页'), findsOneWidget);
  });

  testWidgets('历史消息满页后静默预加载更早一页，无需展示加载按钮', (tester) async {
    final client = _PrefetchHistoryClient();
    final model = MessageController(
      client,
      const Peer(id: 'a', type: 1, name: '好友'),
      1,
    );
    addTearDown(() {
      model.dispose();
      client.dispose();
    });
    await model.load();
    await tester.pumpWidget(
      TgTheme(
        palette: TgTheme.day,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(size: Size(390, 844)),
            child: MessageHistory(
              model: model,
              strings: const Strings(Locale('zh')),
              group: false,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(client.olderCalls, greaterThanOrEqualTo(1));
    expect(model.messages.length, 30);
    expect(find.text('更早消息'), findsNothing);
  });
}
