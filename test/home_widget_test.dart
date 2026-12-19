import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/app/app.dart';
import 'package:yunhugram/app/controller.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/messages/desktop_header.dart';
import 'package:yunhugram/features/messages/wallpaper/desktop_wallpaper.dart';
import 'package:yunhugram/features/messages/page.dart';
import 'package:yunhugram/features/messages/wallpaper/wallpaper.dart';
import 'package:yunhugram/ui/composer/composer.dart';
import 'package:yunhugram/ui/desktop/desktop_connection_badge.dart';
import 'package:yunhugram/ui/desktop/desktop_icon_button.dart';
import 'package:yunhugram/ui/desktop/desktop_toolbar.dart';
import 'package:yunhugram/ui/desktop/window_title_bar.dart';
import 'package:yunhugram/ui/glass/glass_surface.dart';
import 'package:yunhugram/ui/controls/peer_heading.dart';
import 'package:yunhugram/ui/controls/section_row.dart';

class HomeFake implements CoreClient {
  HomeFake({
    this.conversations = 0,
    this.messages = 0,
    this.updates = const Stream.empty(),
  });
  final int conversations, messages;
  String? lastSentText;
  Map<String, dynamic>? botEdit;
  int? retriedGeneration;
  @override
  final Stream<Map<String, dynamic>> updates;
  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    if (type == 'getProfile') {
      return {
        'details': {'introduction': '资料简介'},
      };
    }
    if (type == 'createShare') {
      return {'url': 'https://example.test/share?key=test'};
    }
    if (type == 'getCoinTasks') {
      return {'avatarEditNumber': 1, 'nicknameEditNumber': 0};
    }
    if (type == 'getOwnedBots') {
      return {
        'bots': [
          {'id': '42', 'name': '示例机器人', 'private': false},
        ],
      };
    }
    if (type == 'editOwnedBot') botEdit = args;
    if (type == 'saveProfile') {
      return {
        'user': {'id': '1', 'name': args['name'], 'avatarUrl': ''},
      };
    }
    if (type == 'sendMessage') lastSentText = args['text'] as String;
    if (type == 'retryConnection') {
      retriedGeneration = args['generation'] as int;
    }
    return {
      'list': [
        if (type == 'getConversations')
          for (var i = 0; i < conversations; i++)
            {'chatId': '$i', 'chatType': 1, 'name': '好友 $i'},
        if (type == 'search' && args['word'] == '好友 11')
          {
            'list': [
              {'friendId': '11', 'friendType': 1, 'nickname': '远程重复项'},
              {'friendId': '100', 'friendType': 1, 'nickname': '远程好友 11'},
            ],
          },
        if (type == 'getMessages')
          for (var i = messages; i > 0; i--)
            {
              'msgId': '$i',
              'msgSeq': i,
              'sendTimestampMs': DateTime(
                2026,
                1,
                2,
                12,
                i,
              ).millisecondsSinceEpoch,
              'recallTimestamp': 0,
              'contentType': 1,
              'content': {'text': '消息 $i'},
            },
      ],
    };
  }

  @override
  void dispose() {}
}

void main() {
  testWidgets('主页有五个规定入口，资料顶栏与快捷区均可打开设置', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();
    const name = '测试资料标题测试资料标题测试资料标题';
    final client = HomeFake();
    final c = AppController()
      ..phase = AppPhase.home
      ..client = client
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
    expect(find.bySemanticsLabel('邀请微信好友'), findsOneWidget);
    expect(find.bySemanticsLabel('邀请QQ好友'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('添加联系人'));
    await tester.pumpAndSettle();
    final field = find.byType(EditableText).first;
    await tester.enterText(field, '123');
    final platform = tester.binding.platformDispatcher;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    platform.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(
      tester.widget<EditableText>(field).style.color,
      const Color(0xfff6f6f6),
    );
    expect(tester.widget<EditableText>(field).controller.text, '123');
    final panel = find.ancestor(
      of: field,
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is DecoratedBox &&
            widget.decoration is BoxDecoration &&
            (widget.decoration as BoxDecoration).color ==
                const Color(0xff1e1e1e),
      ),
    );
    expect(panel, findsOneWidget);
    await tester.tap(find.text('取消'));
    platform.clearPlatformBrightnessTestValue();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav_profile')));
    await tester.pumpAndSettle();
    final settings = find.byKey(const ValueKey('settings'));
    final headerSettings = find.byKey(
      const ValueKey('profile_header_settings'),
    );
    final more = find.byKey(const ValueKey('more')).hitTestable();
    final nameWidget = find.byKey(const ValueKey('profile_name'));
    expect(tester.widget<Text>(nameWidget).data, name);
    expect(find.bySemanticsLabel('设置照片'), findsOneWidget);
    final qr = find.byKey(const ValueKey('profile_qr'));
    expect(
      tester.getCenter(qr).dx,
      lessThan(tester.getCenter(headerSettings).dx),
    );
    expect(
      tester.getCenter(headerSettings).dx,
      lessThan(tester.getCenter(more).dx),
    );
    final startY = tester.getCenter(nameWidget).dy;
    final profile = find.byKey(const PageStorageKey('self_profile'));
    await tester.dragFrom(const Offset(175, 400), const Offset(0, -240));
    await tester.pumpAndSettle();
    expect(tester.getCenter(nameWidget).dy, lessThan(56));
    expect(qr.hitTestable(), findsOneWidget);
    final scrollable = find.descendant(
      of: profile,
      matching: find.byType(Scrollable),
    );
    tester.state<ScrollableState>(scrollable).position.jumpTo(0);
    await tester.pump();
    expect(tester.getCenter(nameWidget).dy, startY);
    await tester.tap(qr);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 860));
    await tester.pump();
    expect(find.bySemanticsLabel('分享二维码图片'), findsOneWidget);
    expect(find.bySemanticsLabel('保存二维码图片'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('扫描二维码'));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('从图片识别'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('返回').hitTestable());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    await tester.tap(find.bySemanticsLabel('返回').hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('13800000000'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('下一步'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('获取验证码'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('返回').hitTestable());
    await tester.pumpAndSettle();
    expect(
      tester.getCenter(settings).dy,
      greaterThan(tester.getCenter(more).dy),
    );
    await tester.tap(more);
    await tester.pumpAndSettle();
    final logout = find.text('退出登录');
    expect(tester.widget<Text>(logout).style!.color, const Color(0xff1a1d21));
    platform.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(tester.widget<Text>(logout).style!.color, const Color(0xffffffff));
    await tester.tapAt(const Offset(8, 680));
    await tester.pumpAndSettle();
    expect(settings.hitTestable(), findsOneWidget);
    await tester.tap(headerSettings);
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
    expect(nameWidget, findsOneWidget);
    final edit = find.byKey(const ValueKey('edit_self_profile'));
    final profileList = find.byKey(const PageStorageKey('self_profile'));
    expect(find.text('活动专区'), findsNothing);
    expect(find.bySemanticsLabel('任务中心'), findsNothing);
    tester.state<ScrollableState>(scrollable).position.jumpTo(0);
    await tester.pumpAndSettle();
    await tester.tap(edit);
    await tester.pumpAndSettle();
    final editor = find.byType(EditableText).hitTestable().first;
    await tester.enterText(editor, '更新后的昵称');
    await tester.tap(find.bySemanticsLabel('保存资料'));
    await tester.pumpAndSettle();
    expect(c.user!['name'], '更新后的昵称');
    final console = find.bySemanticsLabel('机器人控制台');
    await tester.scrollUntilVisible(
      console.hitTestable(),
      120,
      scrollable: find.descendant(
        of: profileList,
        matching: find.byType(Scrollable),
      ),
    );
    await tester.tap(console);
    await tester.pumpAndSettle();
    await tester.tap(
      find.bySemanticsLabel(RegExp('示例机器人')).hitTestable().first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('编辑机器人'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).first, '新机器人名称');
    await tester.tap(find.text('保存资料'));
    await tester.pumpAndSettle();
    expect(
      (
        client.botEdit?['id'],
        client.botEdit?['name'],
        client.botEdit?['private'],
      ),
      ('42', '新机器人名称', false),
    );
    semantics.dispose();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
  testWidgets('移动搜索分组去重，清除后恢复空态', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final c = AppController()
      ..phase = AppPhase.home
      ..client = HomeFake(conversations: 12)
      ..user = {'id': '1', 'name': '测试', 'avatarUrl': ''}
      ..generation = 1;
    await tester.pumpWidget(YunhugramApp(controller: c));
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('dialog_search'));
    final first = find.byKey(const ValueKey('1:11')).hitTestable();
    final semantics = tester.ensureSemantics();
    await tester.tap(field);
    await tester.pumpAndSettle();
    expect(first, findsNothing);
    final input = find.byType(EditableText);
    await tester.enterText(input, '好友 11');
    await tester.pump(const Duration(milliseconds: 310));
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('搜索聊天'), findsOneWidget);
    expect(find.bySemanticsLabel('全局搜索'), findsOneWidget);
    expect(find.bySemanticsLabel('好友 11').hitTestable(), findsOneWidget);
    expect(find.bySemanticsLabel('远程重复项'), findsNothing);
    await tester.tap(first);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.enterText(input, '');
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('最近搜索'), findsOneWidget);
    expect(first, findsOneWidget);
    await tester.tap(find.text('清除'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('清除').last);
    await tester.pumpAndSettle();
    expect(first, findsNothing);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets('主页换色保留搜索草稿、选区和焦点', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final platform = tester.binding.platformDispatcher;
    platform.platformBrightnessTestValue = Brightness.light;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    final c = AppController()
      ..phase = AppPhase.home
      ..client = HomeFake()
      ..user = {'id': '1', 'name': '测试', 'avatarUrl': ''}
      ..generation = 1;
    await tester.pumpWidget(YunhugramApp(controller: c));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('dialog_search')));
    final field = find.byType(EditableText);
    await tester.pumpAndSettle();
    await tester.enterText(field, '好友');
    final before = tester.widget<EditableText>(field);
    before.controller.selection = const TextSelection(
      baseOffset: 0,
      extentOffset: 2,
    );
    platform.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    final after = tester.widget<EditableText>(field);
    expect(after.style.color, const Color(0xffffffff));
    expect(after.controller, same(before.controller));
    expect(after.controller.text, '好友');
    expect(
      after.controller.selection,
      const TextSelection(baseOffset: 0, extentOffset: 2),
    );
    expect(after.focusNode.hasFocus, isTrue);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });

  testWidgets(
    '桌面搜索常驻顶栏，退出时保留会话滚动位置',
    (tester) async {
      final c = AppController()
        ..phase = AppPhase.home
        ..client = HomeFake(conversations: 30)
        ..user = {'id': '1', 'name': '测试', 'avatarUrl': ''}
        ..generation = 1;
      await tester.pumpWidget(YunhugramApp(controller: c));
      await tester.pumpAndSettle();
      final search = find.byKey(const ValueKey('dialog_search'));
      expect(tester.getRect(search).topLeft, const Offset(72 + 11, DesktopWindowTitleBar.height + 9));
      expect(tester.getSize(search).height, 35);
      final field = find.descendant(
        of: search,
        matching: find.byType(EditableText),
      );
      final toolbar = find.byType(TgDesktopToolbar);
      final barRect = tester.getRect(toolbar);
      final editing = tester.widget<EditableText>(field);
      expect(editing.style.fontFamily, 'Microsoft YaHei UI');
      final before = editing.controller;
      final scroll = find.descendant(
        of: find.byKey(const PageStorageKey('chats')),
        matching: find.byType(Scrollable),
      );
      await tester.drag(scroll, const Offset(0, -300));
      await tester.pumpAndSettle();
      final position = tester.state<ScrollableState>(scroll).position;
      final pixels = position.pixels;
      expect(pixels, greaterThan(0));

      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.enterText(field, '好友 11');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('1:11')), findsOneWidget);
      expect(find.byKey(const ValueKey('1:12')), findsNothing);
      expect(find.byKey(const ValueKey('1:100')), findsOneWidget);
      final section = find.byType(TgSectionRow);
      expect(tester.widget<TgSectionRow>(section).title, '全局搜索结果');
      expect(tester.getSize(section).height, 28);
      final platform = tester.binding.platformDispatcher;
      addTearDown(platform.clearPlatformBrightnessTestValue);
      platform.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      final after = tester.widget<EditableText>(field);
      expect(after.controller, same(before));
      expect(after.controller.text, '好友 11');
      expect(after.style.color, const Color(0xfff5f5f5));
      expect(after.focusNode.hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.pageDown);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(
        tester.widget<MessagePage>(find.byType(MessagePage)).peer.id,
        '100',
      );
      expect(after.focusNode.hasFocus, isTrue);
      await tester.tap(find.bySemanticsLabel('取消'));
      await tester.pumpAndSettle();
      expect(tester.widget<EditableText>(field).controller, same(before));
      expect(before.text, isEmpty);
      expect(tester.state<ScrollableState>(scroll).position, same(position));
      expect(position.pixels, pixels);
      await tester.tap(find.byKey(const ValueKey('desktop_menu_button')));
      await tester.pumpAndSettle();
      expect(find.text('添加群聊'), findsOneWidget);
      await tester.tap(find.text('联系人').last);
      await tester.pumpAndSettle();
      // 桌面端联系人以居中浮窗（Telegram PeerListBox 风格）显示，不替换左侧栏
      expect(find.byKey(const ValueKey('desktop_contacts_search')), findsOneWidget);
      expect(find.text('添加联系人'), findsOneWidget);
      expect(find.text('关闭'), findsOneWidget);
      expect(
        tester.getTopLeft(find.text('联系人').first).dx,
        greaterThan(barRect.left + 80),
      );
      await tester.tap(find.text('关闭'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('desktop_menu_button')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('个人资料').last);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('profile_qr')).hitTestable(),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('desktop_profile_close')).hitTestable(),
        findsOneWidget,
      );
      // 桌面端从菜单打开个人资料时应以居中浮窗显示。
      expect(find.text('个人资料'), findsWidgets);
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets(
    '桌面连接提示忽略短暂断线，长等待可提前重试',
    (tester) async {
      final events = StreamController<Map<String, dynamic>>.broadcast();
      addTearDown(events.close);
      final semantics = tester.ensureSemantics();
      final client = HomeFake(updates: events.stream);
      final c = AppController()
        ..phase = AppPhase.home
        ..client = client
        ..user = {'id': '1', 'name': '测试', 'avatarUrl': ''}
        ..generation = 1;
      await tester.pumpWidget(YunhugramApp(controller: c));
      await tester.pumpAndSettle();
      Future<void> report(String state, {int? waitSeconds}) async {
        events.add({
          '@type': 'updateConnection',
          'state': state,
          'generation': 1,
          if (waitSeconds != null)
            'retryAtMs':
                DateTime.now().millisecondsSinceEpoch + waitSeconds * 1000,
        });
        await tester.pump();
      }

      final badge = find.byType(TgDesktopConnectionBadge);
      final status = find.bySemanticsLabel('连接中');
      await report('connecting');
      await tester.pump(const Duration(milliseconds: 800));
      expect(status, findsNothing);
      await report('online');
      await tester.pump(const Duration(seconds: 1));
      expect(status, findsNothing);
      await report('connecting');
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(milliseconds: 150));
      expect(status, findsOneWidget);
      expect(tester.getRect(badge).left, 72);
      expect(tester.getSize(badge).height, 44);
      final retry = find.bySemanticsLabel('立即重试');
      await report('waiting', waitSeconds: 4);
      expect(status, findsOneWidget);
      expect(retry, findsNothing);
      await report('waiting', waitSeconds: 8);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      await tester.pump();
      expect(find.bySemanticsLabel(RegExp(r'\d+ 秒后重新连接')), findsOneWidget);
      await tester.tap(retry);
      expect(client.retriedGeneration, 1);
      await report('online');
      expect(retry, findsNothing);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 160));
      await tester.pump();
      expect(status, findsNothing);
      semantics.dispose();
      await tester.pumpWidget(const SizedBox());
      c.dispose();
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets('底栏避开系统导航区，渐隐延伸到窗口底边', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    final platform = tester.binding.platformDispatcher;
    platform.platformBrightnessTestValue = Brightness.light;
    addTearDown(platform.clearPlatformBrightnessTestValue);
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
    expect(fade, paints..rect(rect: const Rect.fromLTWH(0, 0, 360, 120)));
    expect(tester.getRect(profile).bottom, 660);
    platform.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    final overlay = tester.binding.renderViews.single.debugLayer!
        .find<SystemUiOverlayStyle>(const Offset(180, 12));
    expect(overlay?.statusBarColor, const Color(0xff181819));
    expect(overlay?.statusBarIconBrightness, Brightness.light);
    expect(tester.getRect(profile).bottom, 660);

    Finder nav(String tab) => find.byKey(ValueKey('nav_$tab'));
    Semantics selection(String tab) => tester.widget<Semantics>(
      find.ancestor(
        of: nav(tab),
        matching: find.byWidgetPredicate(
          (widget) => widget is Semantics && widget.properties.selected != null,
        ),
      ),
    );
    expect(selection('chats').properties.selected, isTrue);
    await tester.dragFrom(const Offset(300, 200), const Offset(-240, 0));
    await tester.pumpAndSettle();
    expect(selection('chats').properties.selected, isTrue);
    await tester.dragFrom(const Offset(300, 24), const Offset(-240, 0));
    await tester.pumpAndSettle();
    expect(selection('contacts').properties.selected, isTrue);
    await tester.dragFrom(const Offset(55, 500), const Offset(240, 0));
    await tester.pumpAndSettle();
    expect(selection('chats').properties.selected, isTrue);

    await tester.tap(nav('discover'));
    await tester.pumpAndSettle();
    final drag = await tester.startGesture(const Offset(300, 24));
    await drag.moveBy(const Offset(-90, 0));
    await tester.pump();
    expect(fade, paints..rect(rect: const Rect.fromLTWH(0, 0, 360, 108)));
    expect(selection('discover').properties.selected, isTrue);
    await drag.moveBy(const Offset(-135, 0));
    await tester.pump();
    expect(selection('profile').properties.selected, isTrue);
    await drag.cancel();
    await tester.pumpAndSettle();
    expect(selection('discover').properties.selected, isTrue);
    expect(fade, paints..rect(rect: const Rect.fromLTWH(0, 0, 360, 120)));

    await tester.tap(profile);
    await tester.pumpAndSettle();
    expect(fade, paints..rect(rect: const Rect.fromLTWH(0, 0, 360, 72)));
    tester.view.padding = const FakeViewPadding(bottom: 24);
    tester.view.viewPadding = const FakeViewPadding(bottom: 24);
    await tester.pumpAndSettle();
    expect(fade, paintsNothing);
    expect(tester.getRect(profile).bottom, 684);
    await tester.pumpWidget(const SizedBox());
    c.dispose();
  });
  testWidgets(
    'Android 聊天壁纸延伸至系统栏，历史可滚到顶栏下方',
    (tester) async {
      final platform = tester.binding.platformDispatcher;
      platform.platformBrightnessTestValue = Brightness.light;
      addTearDown(platform.clearPlatformBrightnessTestValue);
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      tester.view.padding = const FakeViewPadding(top: 24, bottom: 24);
      tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 24);
      addTearDown(tester.view.reset);
      final controller = AppController()
        ..phase = AppPhase.home
        ..client = HomeFake(conversations: 1, messages: 30)
        ..user = {'id': '1', 'name': '测试', 'avatarUrl': ''}
        ..generation = 1;
      await tester.pumpWidget(YunhugramApp(controller: controller));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('1:0')));
      await tester.pumpAndSettle();

      final wallpaper = find.byType(ChatWallpaper);
      final history = find.descendant(
        of: wallpaper,
        matching: find.byType(CustomScrollView),
      );
      final composer = find.byType(TgComposer);
      final back = find.bySemanticsLabel('返回');
      final backGlass = find.descendant(
        of: back,
        matching: find.byType(TgGlassSurface),
      );
      final titleGlass = find.ancestor(
        of: find.bySemanticsLabel('好友 0'),
        matching: find.byType(TgGlassSurface),
      );
      const window = Rect.fromLTWH(0, 0, 360, 720);
      SystemUiOverlayStyle? overlay() => tester
          .binding
          .renderViews
          .single
          .debugLayer!
          .find<SystemUiOverlayStyle>(const Offset(180, 12));
      expect(overlay()?.statusBarColor, const Color(0x00000000));
      expect(overlay()?.statusBarIconBrightness, Brightness.dark);
      expect(tester.getRect(wallpaper), window);
      expect(tester.getRect(history), window);
      expect(tester.getRect(back).top, 24);
      expect(tester.getRect(backGlass), const Rect.fromLTWH(6, 29, 46, 46));
      expect(tester.getRect(titleGlass), const Rect.fromLTWH(58, 29, 244, 46));
      Color? titleTint() =>
          tester.widget<TgGlassSurface>(titleGlass).colors?.liquidTint;
      expect(titleTint(), const Color(0xffffffff));
      expect(tester.getRect(composer).bottom, 696);
      final scroll = tester
          .state<ScrollableState>(
            find.descendant(
              of: history,
              matching: find.byWidgetPredicate(
                (widget) =>
                    widget is Scrollable &&
                    widget.axisDirection == AxisDirection.up,
              ),
            ),
          )
          .position;
      final oldest = find.byKey(const ValueKey(20260102));
      scroll.jumpTo(scroll.maxScrollExtent);
      await tester.pumpAndSettle();
      expect(tester.getRect(oldest).top, closeTo(84, .01));

      final message = find.byKey(const ValueKey('1'));
      final overlap = tester.getRect(message).top - 68;
      scroll.jumpTo(scroll.pixels - overlap);
      await tester.pump();
      expect(tester.getRect(message).top, closeTo(68, .01));
      expect(tester.getRect(back).bottom, 80);

      tester.view.viewInsets = const FakeViewPadding(bottom: 180);
      tester.view.padding = const FakeViewPadding(top: 24);
      await tester.pump();
      expect(tester.getRect(wallpaper), window);
      expect(tester.getRect(history).bottom, 540);
      expect(tester.getRect(composer).bottom, 540);
      platform.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(overlay()?.statusBarColor, const Color(0x00000000));
      expect(overlay()?.statusBarIconBrightness, Brightness.light);
      expect(titleTint(), const Color(0xff1a1a1b));
      expect(tester.getRect(wallpaper), window);
      platform.platformBrightnessTestValue = Brightness.light;
      await tester.pump();
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(wallpaper, findsNothing);
      expect(overlay()?.statusBarColor, const Color(0xffffffff));
      expect(find.byKey(const PageStorageKey('chats')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );
  testWidgets(
    '桌面聊天按栏数布局，输入区独立于历史，换色后可发送',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(800, 600);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.view.resetPhysicalSize);
      final platform = tester.binding.platformDispatcher;
      platform.platformBrightnessTestValue = Brightness.light;
      addTearDown(platform.clearPlatformBrightnessTestValue);
      final client = HomeFake(conversations: 1);
      final controller = AppController()
        ..phase = AppPhase.home
        ..client = client
        ..user = {'id': '1', 'name': '测试', 'avatarUrl': ''}
        ..generation = 1;
      await tester.pumpWidget(YunhugramApp(controller: controller));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('1:0')));
      await tester.pumpAndSettle();

      final header = find.byType(ChatDesktopHeader);
      final heading = find.byType(TgPeerHeading);
      final back = find.descendant(
        of: header,
        matching: find.byType(TgDesktopIconButton),
      );
      expect(tester.getSize(header).height, 54);
      expect(back, findsNothing);
      expect(
        tester.widget<TgPeerHeading>(heading).style,
        TgPeerHeadingStyle.desktopSplit,
      );
      expect(
        tester.renderObject(heading),
        paints..rect(color: const Color(0xffffffff)),
      );

      final composer = find.byType(TgComposer);
      final editor = find.descendant(
        of: composer,
        matching: find.byType(EditableText),
      );
      final wallpaper = find.byType(DesktopChatWallpaper);
      final wallpaperRect = tester.getRect(wallpaper);
      expect(wallpaperRect.top, tester.getRect(header).top);
      expect(wallpaperRect.bottom, tester.getRect(composer).bottom);
      expect(find.byType(ChatWallpaper), findsNothing);
      final history = find.descendant(
        of: wallpaper,
        matching: find.byType(CustomScrollView),
      );
      expect(tester.getSize(composer).height, 46);
      expect(tester.getRect(history).bottom, tester.getRect(composer).top);
      expect(tester.widget<EditableText>(editor).style.fontSize, 13);
      final send = find.bySemanticsLabel('发送');
      expect(find.semantics.byLabel('发送'), findsNothing);
      await tester.enterText(editor, '保留草稿\n下一行');
      await tester.pumpAndSettle();
      expect(tester.getSize(composer).height, greaterThan(46));
      expect(tester.getRect(wallpaper), wallpaperRect);
      expect(tester.getRect(history).bottom, tester.getRect(composer).top);
      expect(tester.getSize(send), const Size(44, 46));
      final draft = tester.widget<EditableText>(editor).controller;
      platform.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(
        tester.renderObject(heading),
        paints..rect(color: const Color(0xff17212b)),
      );
      expect(tester.getRect(wallpaper), wallpaperRect);
      expect(
        find.descendant(
          of: wallpaper,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is ColoredBox && widget.color == const Color(0xff0e1621),
          ),
        ),
        findsOneWidget,
      );
      expect(tester.widget<EditableText>(editor).controller, same(draft));
      expect(draft.text, '保留草稿\n下一行');
      expect(
        tester.widget<EditableText>(editor).style.color,
        const Color(0xfff5f5f5),
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(client.lastSentText, '保留草稿\n下一行');
      expect(draft.text, isEmpty);
      expect(find.semantics.byLabel('发送'), findsNothing);

      tester.view.physicalSize = const Size(640, 480);
      await tester.pumpAndSettle();
      expect(tester.getRect(back), const Rect.fromLTWH(0, DesktopWindowTitleBar.height, 52, 54));
      expect(
        tester.widget<TgPeerHeading>(heading).style,
        TgPeerHeadingStyle.desktopSingle,
      );
      final press = await tester.startGesture(const Offset(34, DesktopWindowTitleBar.height + 13));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        tester.renderObject(back),
        paints..something((method, _) => method == #drawCircle),
      );
      await press.cancel();
      await tester.pumpAndSettle();
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(header, findsNothing);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );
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
    final platform = tester.binding.platformDispatcher;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    platform.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(tester.state<ScrollableState>(scroll).position, same(before));
    expect(before.pixels, pixels);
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

  testWidgets(
    '宽屏拖动聊天列表分隔线严格跟随鼠标位置移动',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final app = AppController()
        ..phase = AppPhase.home
        ..client = HomeFake(conversations: 5)
        ..user = {
          'id': '1',
          'name': '测试',
          'avatarUrl': '',
          'phone': '',
          'email': '',
        }
        ..generation = 1;
      await tester.pumpWidget(YunhugramApp(controller: app));
      await tester.pumpAndSettle();

      final divider = find.byKey(const ValueKey('home_split_divider'));
      expect(divider, findsOneWidget);
      final beforeX = tester.getCenter(divider).dx;
      final gesture = await tester.startGesture(tester.getCenter(divider));
      await gesture.moveBy(const Offset(90, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      final afterX = tester.getCenter(divider).dx;
      expect(afterX, closeTo(beforeX + 60, 1.5));
      await tester.pumpWidget(const SizedBox());
      app.dispose();
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets('横屏采用桌面端界面，竖屏采用移动端界面，二者完全分离', (tester) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final app = AppController()
      ..phase = AppPhase.home
      ..client = HomeFake(conversations: 4)
      ..user = {'id': '1', 'name': '测试', 'avatarUrl': ''}
      ..generation = 1;

    // 竖屏：纯移动端界面（有底栏，无桌面侧栏）
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpWidget(YunhugramApp(controller: app));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nav_chats')), findsOneWidget);
    expect(find.byKey(const ValueKey('desktop_menu_button')), findsNothing);

    // 旋转/缩放至横屏：纯桌面端界面（有左侧 72px 侧栏与分隔线，无移动端悬浮底栏）
    tester.view.physicalSize = const Size(1024, 640);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('desktop_menu_button')), findsOneWidget);
    expect(find.byKey(const ValueKey('home_split_divider')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav_chats')), findsNothing);

    await tester.pumpWidget(const SizedBox());
    app.dispose();
  });
}
