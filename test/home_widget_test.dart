import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/app/app.dart';
import 'package:yunhugram/app/controller.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/profile_header.dart';

class HomeFake implements CoreClient {
  HomeFake({this.conversations = 0});
  final int conversations;
  @override
  Stream<Map<String, dynamic>> get updates => const Stream.empty();
  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async => {
    'list': [
      if (type == 'getConversations')
        for (var i = 0; i < conversations; i++)
          {'chatId': '$i', 'chatType': 1, 'name': '好友 $i'},
    ],
  };
  @override
  void dispose() {}
}

void main() {
  testWidgets('主页有五个规定入口，个人资料的设置在更多按钮左边', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();
    const name = '测试资料标题测试资料标题测试资料标题';
    final c = AppController()
      ..phase = AppPhase.home
      ..client = HomeFake()
      ..user = {
        'id': '1',
        'name': name,
        'avatarUrl': '',
        'phone': '13800000000',
        'email': 'user@example.test',
      }
      ..generation = 1;
    await tester.pumpWidget(YunhugramApp(controller: c));
    await tester.pumpAndSettle();
    for (final key in [
      'chats',
      'contacts',
      'community',
      'discover',
      'profile',
    ]) {
      expect(find.byKey(ValueKey('nav_$key')), findsOneWidget);
    }
    await tester.tap(find.byKey(const ValueKey('nav_contacts')));
    await tester.pumpAndSettle();
    expect(find.text('邀请微信好友'), findsOneWidget);
    expect(find.text('邀请QQ好友'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('nav_profile')));
    await tester.pumpAndSettle();
    final settings = find.byKey(const ValueKey('settings'));
    final more = find.byKey(const ValueKey('more'));
    final qr = find.byKey(const ValueKey('profile_qr'));
    final profileHeader = find.byKey(const ValueKey('profile_header'));
    final render = tester.renderObject<RenderProfileHeader>(profileHeader);
    Rect avatar() => render.avatarBounds;
    final profileList = find.byKey(const PageStorageKey('profile'));
    expect(find.text('个人资料'), findsOneWidget);
    final expanded = avatar();
    expect(expanded.width, 96);
    final expandedTitle = render.semanticBounds;
    expect(find.bySemanticsLabel('$name, 云湖号: 1'), findsOneWidget);
    expect(find.bySemanticsLabel('手机号, 13800000000'), findsOneWidget);
    expect(find.bySemanticsLabel('邮箱, user@example.test'), findsOneWidget);
    expect(tester.getCenter(qr).dx, lessThan(expanded.center.dx));
    await tester.drag(profileList, const Offset(0, -220));
    await tester.pumpAndSettle();
    final collapsed = avatar();
    expect(collapsed.width, closeTo(24, .01));
    expect(collapsed.bottom, lessThanOrEqualTo(0));
    expect(render.semanticBounds.width, lessThan(expandedTitle.width));
    expect(render.semanticBounds.width, lessThanOrEqualTo(156));
    expect(tester.getCenter(qr).dy, tester.getCenter(settings).dy);
    expect(tester.getCenter(settings).dx, lessThan(tester.getCenter(more).dx));
    await tester.tap(qr);
    await tester.pumpAndSettle();
    expect(find.text('此功能尚未开放'), findsOneWidget);
    await tester.tapAt(const Offset(8, 680));
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    expect(find.text('退出登录'), findsOneWidget);
    await tester.tapAt(const Offset(8, 680));
    await tester.pumpAndSettle();
    await tester.tap(settings);
    await tester.pumpAndSettle();
    final header = find.byKey(const ValueKey('settings_header'));
    expect(header, findsOneWidget);
    expect(find.text('语言'), findsOneWidget);
    expect(find.byKey(const ValueKey('nav_profile')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('settings_more')));
    await tester.pumpAndSettle();
    expect(find.text('退出登录'), findsOneWidget);
    await tester.tapAt(const Offset(8, 680));
    await tester.pumpAndSettle();
    expect(find.text('退出登录'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('settings_back')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nav_profile')), findsOneWidget);
    expect(avatar(), collapsed);
    await tester.drag(profileList, const Offset(0, 220));
    await tester.pumpAndSettle();
    expect(avatar(), expanded);
    expect(render.semanticBounds, expandedTitle);
    semantics.dispose();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
  testWidgets('底栏避开系统导航区，渐隐延伸到窗口底边', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(bottom: 48);
    tester.view.viewPadding = const FakeViewPadding(bottom: 48);
    addTearDown(tester.view.reset);
    final c = AppController()
      ..phase = AppPhase.home
      ..client = HomeFake(conversations: 20)
      ..user = {
        'id': '1',
        'name': '测试',
        'avatarUrl': '',
        'phone': '',
        'email': '',
      }
      ..generation = 1;
    await tester.pumpWidget(YunhugramApp(controller: c));
    await tester.pumpAndSettle();

    final list = find.byKey(const PageStorageKey('chats'));
    final fade = find.byKey(const ValueKey('home_bottom_fade'));
    final profile = find.byKey(const ValueKey('nav_profile'));
    expect(tester.getRect(list).bottom, 720);
    expect(tester.getRect(fade), const Rect.fromLTRB(0, 600, 360, 720));
    expect(tester.getRect(profile).bottom, 660);

    await tester.tap(profile);
    await tester.pumpAndSettle();
    expect(tester.getRect(fade), const Rect.fromLTRB(0, 648, 360, 720));
    tester.view.padding = const FakeViewPadding(bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(bottom: 24);
    await tester.pumpAndSettle();
    expect(fade, findsNothing);
    expect(tester.getRect(profile).bottom, 684);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
  testWidgets('窄屏打开聊天不销毁对话列表和滚动位置', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = AppController()
      ..phase = AppPhase.home
      ..client = HomeFake(conversations: 30)
      ..user = {
        'id': '1',
        'name': '测试',
        'avatarUrl': '',
        'phone': '',
        'email': '',
      }
      ..generation = 1;
    await tester.pumpWidget(YunhugramApp(controller: c));
    await tester.pumpAndSettle();
    final list = find.byKey(const PageStorageKey('chats'));
    final scroll = find.descendant(of: list, matching: find.byType(Scrollable));
    await tester.drag(list, const Offset(0, -420));
    await tester.pumpAndSettle();
    final before = tester.state<ScrollableState>(scroll).position;
    final pixels = before.pixels;
    expect(pixels, greaterThan(0));
    await tester.tapAt(const Offset(150, 240));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('返回'));
    await tester.pumpAndSettle();
    final after = tester.state<ScrollableState>(scroll).position;
    expect(identical(before, after), isTrue);
    expect(after.pixels, pixels);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
}
