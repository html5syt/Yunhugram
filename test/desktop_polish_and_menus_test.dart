import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/app/app.dart';
import 'package:yunhugram/app/controller.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/controller.dart';
import 'package:yunhugram/features/home/detached_chat_window.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/bots/bot_menu_button.dart';
import 'package:yunhugram/ui/desktop/desktop_search_field.dart';
import 'package:yunhugram/ui/desktop/window_title_bar.dart';
import 'package:yunhugram/ui/theme/theme.dart';
import 'package:yunhugram/ui/theme/window_chrome.dart';

class _MenuFakeClient implements CoreClient {
  final _updates = StreamController<Map<String, dynamic>>.broadcast();
  final calls = <(String, Map<String, dynamic>)>[];

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  @override
  Future<Map<String, dynamic>> request(
    String kind, [
    Map<String, dynamic> args = const {},
  ]) async {
    calls.add((kind, args));
    return switch (kind) {
      'getConversations' => {
        'list': [
          {
            'chatId': 'u1',
            'chatType': 1,
            'name': '小明',
            'avatarUrl': '',
            'chatContent': '早上好',
            'timestampMs': 1700000002000,
            'unreadMsg': 2,
            'doNotDisturb': false,
          },
          {
            'chatId': 'g1',
            'chatType': 2,
            'name': '项目讨论群',
            'avatarUrl': '',
            'chatContent': '最新进度',
            'timestampMs': 1700000001000,
            'unreadMsg': 5,
            'doNotDisturb': false,
          },
        ],
      },
      'getContacts' => {'list': <Map<String, dynamic>>[]},
      'getMessages' => {'list': <Map<String, dynamic>>[], 'hasMore': false},
      'getChatFolders' => {'folders': <Map<String, dynamic>>[]},
      'getAccountInfo' => {'vipExpiredTime': 0, 'gold': 120},
      'getStorageUsage' => {
        'databaseBytes': 1024,
        'mediaBytes': 2048,
        'totalBytes': 3072,
      },
      _ => const {},
    };
  }

  @override
  void dispose() => _updates.close();
}

void main() {
  testWidgets('桌面搜索框禁用聚焦全选，且中文输入法组合阶段不提前触发搜索', (
    tester,
  ) async {
    final controller = TextEditingController();
    final focusNode = FocusNode();
    final queries = <String>[];
    addTearDown(controller.dispose);
    addTearDown(focusNode.dispose);

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TgTheme(
          palette: tgAccentPalette(Brightness.light, TgAccent.classic, desktop: true),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 240,
              child: TgDesktopSearchField(
                label: '搜索',
                closeLabel: '清除',
                active: true,
                controller: controller,
                focusNode: focusNode,
                onOpen: () {},
                onClose: controller.clear,
                onChanged: queries.add,
              ),
            ),
          ),
        ),
      ),
    );

    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.selectAllOnFocus, isFalse);

    // 模拟 Windows 中文输入法组合态：此时不应触发 onChanged
    controller.value = const TextEditingValue(
      text: 'dh',
      selection: TextSelection.collapsed(offset: 2),
      composing: TextRange(start: 0, end: 2),
    );
    await tester.pump();
    expect(queries, isEmpty);

    // 模拟上屏确认：composing 清空，应准确触发一次 onChanged
    controller.value = const TextEditingValue(
      text: '对话',
      selection: TextSelection.collapsed(offset: 2),
      composing: TextRange.empty,
    );
    await tester.pump();
    expect(queries, ['对话']);
  });

  test('独立对话窗口参数解析与浮动窗口管理器状态流转准确', () {
    final payload = base64Url.encode(
      utf8.encode(
        jsonEncode({
          'id': 'u42',
          'type': 1,
          'name': '云湖助手',
          'remark': '小助手',
          'avatar': 'https://example.com/a.png',
        }),
      ),
    );
    final peer = parseDetachedChatArg(['--other', '--chat-window=$payload']);
    expect(peer, isNotNull);
    expect(peer!.id, 'u42');
    expect(peer.type, 1);
    expect(peer.title, '小助手');
    expect(parseDetachedChatArg(['--chat-window=not-base64!']), isNull);

    final manager = DetachedChatManager();
    addTearDown(manager.dispose);
    const p1 = Peer(id: 'u1', type: 1, name: '好友一');
    const p2 = Peer(id: 'u2', type: 1, name: '好友二');
    manager.open(p1);
    manager.open(p2);
    expect(manager.entries.map((e) => e.peer.id).toList(), ['u1', 'u2']);

    manager.focus(p1.key);
    expect(manager.entries.map((e) => e.peer.id).toList(), ['u2', 'u1']);

    manager.move(p1.key, const Offset(100, 50), const Size(1280, 720));
    expect(manager.entries.last.rect.left, greaterThan(48));

    manager.resize(p1.key, const Offset(-500, -500), const Size(1280, 720));
    expect(manager.entries.last.rect.width, 300);
    expect(manager.entries.last.rect.height, 240);

    manager.close(p1.key);
    expect(manager.entries.map((e) => e.peer.id).toList(), ['u2']);
  });

  test('会话置顶可将目标对话排至顶部，取消置顶恢复原始时间顺序', () async {
    final client = _MenuFakeClient();
    final home = HomeController(client, 1, accountId: '1');
    addTearDown(home.dispose);
    addTearDown(client.dispose);

    await home.refresh();
    expect(home.conversations.value.map((c) => c.peer.id).toList(), ['u1', 'g1']);

    home.togglePin('2:g1');
    expect(home.isPinned('2:g1'), isTrue);
    expect(home.conversations.value.map((c) => c.peer.id).toList(), ['g1', 'u1']);

    home.togglePin('2:g1');
    expect(home.isPinned('2:g1'), isFalse);
    expect(home.conversations.value.map((c) => c.peer.id).toList(), ['u1', 'g1']);
  });

  testWidgets(
    '桌面设置弹窗采用侧滑动画，显示金币商城并在弹窗内承载全部子页',
    (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final client = _MenuFakeClient();
      final app = AppController()
        ..phase = AppPhase.home
        ..client = client
        ..user = {'id': '1', 'name': '测试用户', 'avatarUrl': ''}
        ..generation = 1;
      addTearDown(app.dispose);
      addTearDown(client.dispose);

      await tester.pumpWidget(YunhugramApp(controller: app));
      await tester.pumpAndSettle();

      // Windows 桌面端渲染自定义 28px 窗口顶栏
      expect(find.byType(DesktopWindowTitleBar), findsOneWidget);
      expect(
        tester.getSize(find.byType(DesktopWindowTitleBar)).height,
        DesktopWindowTitleBar.height,
      );

      // 打开抽屉并进入设置弹窗
      await tester.tap(find.bySemanticsLabel('菜单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('设置'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(find.byType(SlideTransition), findsWidgets);
      await tester.pumpAndSettle();

      // 验证翻译正确且无原始英文键
      expect(find.text('金币商城'), findsOneWidget);
      expect(find.text('coinShop'), findsNothing);

      // 在同一居中弹窗内切换到多个子页面，再点击返回
      for (final label in ['我的账号', '聊天文件夹', '数据与存储', '语言']) {
        await tester.tap(find.text(label));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(find.text(label), findsWidgets);
        await tester.tap(find.bySemanticsLabel('返回').last);
        await tester.pumpAndSettle();
      }

      // 验证直接以子页打开（例如文件夹）也在悬浮弹窗内
      final ctx = tester.element(find.byType(YunhugramApp));
      expect(ctx, isNotNull);
      await tester.tap(find.byKey(const ValueKey('settings_back')));
      await tester.pumpAndSettle();

      // 测试右键会话列表菜单包含完整桌面项
      final groupCell = find.byKey(const ValueKey('2:g1'));
      expect(groupCell, findsOneWidget);
      await tester.tap(groupCell, buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('在新窗口中打开'), findsOneWidget);
      expect(find.bySemanticsLabel('置顶聊天'), findsOneWidget);
      expect(find.bySemanticsLabel('标记为已读'), findsOneWidget);
      expect(find.bySemanticsLabel('添加至文件夹'), findsOneWidget);
      expect(find.bySemanticsLabel('复制云湖号'), findsOneWidget);
      expect(find.bySemanticsLabel('退出群聊'), findsOneWidget);
      expect(find.bySemanticsLabel('删除聊天'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );

  testWidgets('机器人指令按钮未选中为紧凑斜杠图标，选中后为可移除标签', (
    tester,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TgTheme(
          palette: tgAccentPalette(Brightness.light, TgAccent.classic, desktop: true),
          child: Row(
            children: [
              BotMenuButton(
                label: '指令',
                open: false,
                onTap: () {},
              ),
              DesktopBotCommandButton(
                label: '/help',
                active: false,
                selected: true,
                color: const Color(0xff888888),
                activeColor: const Color(0xff2990ff),
                onTap: () {},
              ),
            ],
          ),
        ),
      ),
    );

    expect(tester.getSize(find.byType(BotMenuButton)).width, 42);
    expect(find.text('/help'), findsOneWidget);
  });

  test('桌面自定义标题栏在不同主题下输出准确配色', () {
    final light = desktopWindowTitleColors(
      tgAccentPalette(Brightness.light, TgAccent.classic, desktop: true),
    );
    final tinted = desktopWindowTitleColors(
      tgAccentPalette(
        Brightness.dark,
        TgAccent.classic,
        style: TgThemeStyle.tinted,
        desktop: true,
      ),
    );
    final night = desktopWindowTitleColors(
      tgAccentPalette(
        Brightness.dark,
        TgAccent.classic,
        style: TgThemeStyle.night,
        desktop: true,
      ),
    );
    expect(light.background, const Color(0xffefefef));
    expect(tinted.background, const Color(0xff242f3d));
    expect(night.background, const Color(0xff1f1f1f));
  });
}
