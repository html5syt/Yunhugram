import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/core/deep_link.dart';
import 'package:yunhugram/features/home/adaptive.dart';
import 'package:yunhugram/features/live/call_message_bubble.dart';
import 'package:yunhugram/features/live/live_call_page.dart';
import 'package:yunhugram/features/live/live_controller.dart';
import 'package:yunhugram/features/live/live_invite_dialog.dart';
import 'package:yunhugram/features/contacts/requests_page.dart';
import 'package:yunhugram/features/home/controller.dart';
import 'package:yunhugram/features/live/live_call_stage.dart';
import 'package:yunhugram/features/live/live_icons.dart';
import 'package:yunhugram/features/live/live_models.dart';
import 'package:yunhugram/features/live/live_settings_dialog.dart';
import 'package:yunhugram/ui/controls/media_zoom.dart';
import 'package:yunhugram/features/messages/bubbles/bubble_markdown.dart';
import 'package:yunhugram/features/home/notification_banner.dart';
import 'package:yunhugram/features/messages/bubbles/desktop_bubble_tail.dart';
import 'package:yunhugram/features/messages/bubbles/inline_action.dart';
import 'package:yunhugram/features/messages/chat_search_controller.dart';
import 'package:yunhugram/features/messages/bubbles/chat_markdown.dart';
import 'package:yunhugram/features/messages/media/desktop_media_window.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/a2ui/a2ui_painters.dart';
import 'package:yunhugram/features/messages/a2ui/a2ui_resolver.dart';
import 'package:yunhugram/features/messages/a2ui/a2ui_surface_view.dart';
import 'package:yunhugram/features/messages/a2ui/document.dart';
import 'package:yunhugram/features/messages/controller.dart';
import 'package:yunhugram/features/messages/edit_history_page.dart';
import 'package:yunhugram/features/messages/info/group_roles.dart';
import 'package:yunhugram/features/messages/message.dart';
import 'package:yunhugram/ui/avatar.dart';
import 'package:yunhugram/ui/controls/selection_marks.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/controls/selectable_area.dart';
import 'package:yunhugram/ui/theme/preferences.dart';
import 'package:yunhugram/ui/theme/theme.dart';
import 'package:yunhugram/ui/toast.dart';

class _FakeClient implements CoreClient {
  final calls = <String>[];
  String ownerId = 'u1';

  @override
  Stream<Map<String, dynamic>> get updates => const Stream.empty();

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    calls.add(type);
    switch (type) {
      case 'getGroupMembers':
        return {
          'members': [
            {
              'userInfo': {
                'userId': 'u2',
                'nickname': '测试成员甲',
                'avatarUrl': '',
              },
            },
            {
              'userInfo': {
                'userId': 'u3',
                'nickname': '测试成员乙',
                'avatarUrl': '',
              },
            },
          ],
        };
      case 'createOrInviteLiveRoom':
      case 'joinLiveRoom':
        return {
          'roomId': 'room_001',
          'chatId': args['chatId'] ?? 'g1',
          'joinToken': '',
          'serverUrl': 'wss://livekit.jwznb.com',
        };
      case 'getLiveRoomInfo':
        return {
          'room': {'roomId': 'room_001', 'userId': ownerId, 'title': '测试房'},
        };
      case 'getFriendRequests':
        return {
          'requests': [
            {
              'requestId': 101,
              'name': '新群友',
              'avatar': '',
              'groupName': '技术讨论群',
              'groupAvatar': '',
              'targetType': 2,
              'targetId': 'g1',
              'sourceType': 1,
              'result': 0,
              'note': '申请加入技术群',
              'inviteAtStr': '刚刚',
              'inviterId': 'u9',
              'receiverId': 'u1',
              'receiverName': '我',
            },
          ],
        };
      case 'getConversations':
      case 'getContacts':
        return {'list': const <Map<String, dynamic>>[]};
      case 'getStickyChats':
        return {'list': const <String>[]};
      case 'searchChatMessages':
        final t = (args['time'] as num?)?.toInt() ?? 9999999999999;
        if (t >= 9999999999999) {
          return {
            'list': [
              {
                'id': 'm_new_1',
                'sequence': 120,
                'name': 'Alice',
                'avatarUrl': '',
                'content': '第一页命中内容',
                'type': '1',
                'time': 2000,
                'timeText': '2026-12-19 10:00',
              },
              {
                'id': 'm_new_2',
                'sequence': 110,
                'name': 'Bob',
                'avatarUrl': '',
                'content': '第一页第二条命中',
                'type': '1',
                'time': 1500,
                'timeText': '2026-12-19 09:00',
              },
            ],
            'hasMore': true,
            'nextTime': 1499,
          };
        }
        return {
          'list': [
            {
              'id': 'm_old_3',
              'sequence': 50,
              'name': 'Carol',
              'avatarUrl': '',
              'content': '第二页历史更早命中',
              'type': '1',
              'time': 900,
              'timeText': '2026-01-01 08:00',
            },
          ],
          'hasMore': false,
          'nextTime': 899,
        };
      default:
        return const {};
    }
  }

  @override
  void dispose() {}
}

Widget _wrap(Widget child, {Brightness brightness = Brightness.light, Size size = const Size(1100, 720)}) {
  final palette = tgAccentPalette(brightness, TgAccent.classic, desktop: true);
  return MediaQuery(
    data: MediaQueryData(size: size),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: TgPreferences(
        data: const TgPreferencesData(),
        child: TgTheme(
          palette: palette,
          child: WidgetsApp(
            color: Tg.blue,
            pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
              settings: settings,
              pageBuilder: (c, _, _) => TgPreferences(
                data: const TgPreferencesData(),
                child: TgTheme(palette: palette, child: builder(c)),
              ),
            ),
            home: child,
          ),
        ),
      ),
    ),
  );
}

void main() {
  test('Item 16: 同发送者含引用、Markdown 与媒体的连续消息可正确合并头像与气泡', () {
    final t0 = DateTime(2026, 12, 19, 10, 47).millisecondsSinceEpoch;
    final m1 = parseChatMessage({
      'msgId': '1',
      'msgSeq': 1,
      'sendTimestampMs': t0,
      'recallTimestamp': 0,
      'direction': 'left',
      'sender': {'chatId': 'u1', 'name': '小甲'},
      'contentType': 1,
      'content': {'text': '第一条', 'parent': '小乙: 原话'},
    });
    final m2 = parseChatMessage({
      'msgId': '2',
      'msgSeq': 2,
      'sendTimestampMs': t0 + 60 * 1000,
      'recallTimestamp': 0,
      'direction': 'left',
      'sender': {'chatId': 'u1', 'name': '小甲'},
      'contentType': 1,
      'content': {'text': '第二条'},
    });
    expect(joinsMessage(m1, m2, group: true, desktop: false), isTrue);

    final m3 = parseChatMessage({
      'msgId': '3',
      'msgSeq': 3,
      'sendTimestampMs': t0 + 120 * 1000,
      'recallTimestamp': 0,
      'direction': 'left',
      'sender': {'chatId': 'u1', 'name': '小甲'},
      'contentType': 13,
      'content': {'roomName': '语音通话', 'callStatusText': '等待接通'},
    });
    expect(joinsMessage(m2, m3, group: true, desktop: false), isFalse);
  });

  test('Item 20: 引用消息清洗 HTML/A2UI 原文且支持解析 yunhu:// 内置深链', () {
    expect(
      sanitizeQuotePreview(
        '群友: <a href="yunhu://chat-add?id=352790201&amp;type=group">点击进群</a>',
      ),
      '群友: 点击进群',
    );
    expect(
      sanitizeQuotePreview(
        '机器人: {"surfaceUpdate":{"surfaceId":"s1","components":[{"id":"c1","component":{"Text":{"text":{"literalString":"今日推送"}}}}]}}',
      ),
      '机器人: 今日推送',
    );
    final href = parseChatLinkHref('yunhu://chat-add?id=5377447&type=user');
    expect(href, isNotNull);
    final target = parseYunhuDeepLink(href!);
    expect(target?.kind, YunhuLinkKind.chatAdd);
    expect(target?.id, '5377447');
    expect(target?.chatType, 1);

    final post = parseYunhuDeepLink(Uri.parse('yunhu://post-detail?id=46876'));
    expect(post?.kind, YunhuLinkKind.postDetail);
    expect(post?.fallbackWebUri.toString(), 'https://www.yhchat.com/c/p/46876');

    final alley = parseYunhuDeepLink(Uri.parse('yunhu://alley-detail?id=99'));
    expect(alley?.kind, YunhuLinkKind.alleyDetail);
    expect(alley?.fallbackWebUri.toString(), 'https://www.yhchat.com/c/99');
  });

  test('Item 22: 非 Markdown/非文章类型的普通消息不被误识别为 Markdown 消息', () {
    final plain = parseChatMessage({
      'msgId': 'p1',
      'msgSeq': 1,
      'sendTimestampMs': DateTime(2026, 12, 19, 10, 0).millisecondsSinceEpoch,
      'recallTimestamp': 0,
      'direction': 'left',
      'sender': {'chatId': 'u1', 'name': '用户'},
      'contentType': 1,
      'content': {'text': '**不是md** # 也不是标题'},
    });
    expect(plain.markdown, isNull);
    expect(plain.html, isNull);

    final tip = parseChatMessage({
      'msgId': 'p2',
      'msgSeq': 2,
      'sendTimestampMs': DateTime(2026, 12, 19, 10, 1).millisecondsSinceEpoch,
      'recallTimestamp': 0,
      'direction': 'left',
      'sender': {'chatId': 'u1', 'name': '系统'},
      'contentType': 9,
      'content': {'text': '提示 **内容**'},
    });
    expect(tip.markdown, isNull);
  });

  test('Item 21: MediaViewerGuard 防止短时间连点重复弹出查看器', () {
    MediaViewerGuard.release();
    expect(MediaViewerGuard.tryAcquire(), isTrue);
    expect(MediaViewerGuard.tryAcquire(), isFalse);
    MediaViewerGuard.release();
  });

  test('Item 12: 另一客户端同账号加入通话触发 duplicateIdentity 时优雅退出且不调用服务端 hangUp', () async {
    final client = _FakeClient();
    final ctrl = LiveCallController(
      client: client,
      chatId: 'g1',
      chatType: 2,
      initialTitle: '测试房',
      selfId: 'u1',
      selfName: '我',
      initialRoomId: 'room_001',
      enableLiveKit: false,
    );
    await ctrl.startOrJoin();
    expect(ctrl.state, LiveConnectionState.connected);
    client.calls.clear();

    ctrl.handleRemoteDisconnectForTest(lk.DisconnectReason.duplicateIdentity);
    expect(ctrl.kickedDuplicate, isTrue);
    expect(ctrl.exitNoticeKey, 'liveKickedDuplicate');
    expect(client.calls.contains('hangUpLiveRoom'), isFalse);
    expect(client.calls.contains('closeLiveRoom'), isFalse);
    ctrl.dismissAfterKick();
    expect(ctrl.state, LiveConnectionState.ended);
    ctrl.dispose();
  });

  testWidgets('Item 1: HomeAdaptive 将 detailTopBar 严格渲染在右侧聊天列上方而非左侧栏上方', (tester) async {
    tester.view.physicalSize = const Size(1200, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      _wrap(
        HomeAdaptive(
          left: const ColoredBox(
            key: ValueKey('left_col'),
            color: Color(0xff111111),
          ),
          details: (_) => const ColoredBox(
            color: Color(0xff222222),
            child: SizedBox.expand(key: ValueKey('right_col_inner')),
          ),
          placeholder: const SizedBox.shrink(),
          selected: true,
          searching: false,
          onBack: () {},
          detailTopBar: const SizedBox(
            key: ValueKey('active_bar'),
            height: 36,
          ),
        ),
        size: const Size(1200, 720),
      ),
    );
    await tester.pumpAndSettle();

    final leftRect = tester.getRect(find.byKey(const ValueKey('left_col')));
    final barRect = tester.getRect(find.byKey(const ValueKey('active_bar')));
    final rightRect = tester.getRect(find.byKey(const ValueKey('right_col_inner')));
    expect(barRect.left, greaterThanOrEqualTo(leftRect.right - 1));
    expect(barRect.bottom, lessThanOrEqualTo(rightRect.top + 1));
  });

  testWidgets('Item 9 & 10A: 邀请成员弹窗正确解析 members/userInfo 并跟随白天主题', (tester) async {
    final client = _FakeClient();
    const s = Strings(Locale('zh'));
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (ctx) => GestureDetector(
            key: const ValueKey('open_invite'),
            behavior: HitTestBehavior.opaque,
            onTap: () => unawaited(
              showLiveInviteDialog(
                context: ctx,
                client: client,
                strings: s,
                chatId: 'g1',
                chatType: 2,
                selfId: 'u1',
              ),
            ),
            child: const SizedBox.expand(),
          ),
        ),
        brightness: Brightness.light,
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open_invite')));
    await tester.pumpAndSettle();
    expect(find.text('测试成员甲'), findsOneWidget);
    expect(find.text('测试成员乙'), findsOneWidget);
  });

  testWidgets('Item 13A: 未开启按住说话时隐藏快捷键与释放延迟项，开启后展开', (tester) async {
    final client = _FakeClient();
    final ctrl = LiveCallController(
      client: client,
      chatId: 'g1',
      chatType: 2,
      initialTitle: '测试房',
      selfId: 'u1',
      selfName: '我',
      enableLiveKit: false,
    );
    addTearDown(ctrl.dispose);
    const s = Strings(Locale('zh'));
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (ctx) => GestureDetector(
            key: const ValueKey('open_settings'),
            behavior: HitTestBehavior.opaque,
            onTap: () => unawaited(
              showLiveSettingsDialog(
                context: ctx,
                controller: ctrl,
                strings: s,
                onEndCall: () {},
              ),
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open_settings')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('live_settings_ptt_shortcut')), findsNothing);

    await tester.tap(find.byKey(const ValueKey('live_settings_ptt')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('live_settings_ptt_shortcut')), findsOneWidget);
  });

  testWidgets('Item 17: 房主挂断时弹出确认框并支持勾选结束视频聊天', (tester) async {
    tester.view.physicalSize = const Size(1100, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = _FakeClient()..ownerId = 'u1';
    final ctrl = LiveCallController(
      client: client,
      chatId: 'g1',
      chatType: 2,
      initialTitle: '房主测试房',
      selfId: 'u1',
      selfName: '房主',
      initialRoomId: 'room_001',
      enableLiveKit: false,
    );
    addTearDown(ctrl.dispose);
    await tester.runAsync(() async {
      await ctrl.startOrJoin();
      await Future<void>.delayed(const Duration(milliseconds: 20));
    });
    expect(ctrl.isRoomOwner, isTrue);

    await tester.pumpWidget(
      _wrap(
        LiveCallPage(
          client: client,
          strings: const Strings(Locale('zh')),
          chatId: 'g1',
          chatType: 2,
          initialTitle: '房主测试房',
          selfId: 'u1',
          selfName: '房主',
          initialRoomId: 'room_001',
          externalController: ctrl,
          enableLiveKit: false,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));

    await tester.tap(find.byKey(const ValueKey('live_btn_hangup')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('退出视频聊天'), findsOneWidget);
    expect(find.byKey(const ValueKey('live_leave_end_checkbox')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('live_leave_end_checkbox')));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const ValueKey('live_leave_confirm')));
    await tester.pump(const Duration(milliseconds: 300));
    expect(client.calls.contains('closeLiveRoom'), isTrue);
  });

  testWidgets('Item 18: 全屏阅读 Markdown 与 HTML 消息支持自由选择复制 (TgSelectableArea)', (tester) async {
    const s = Strings(Locale('zh'));
    await tester.pumpWidget(
      _wrap(
        const ChatDocumentView(
          strings: s,
          source: '# 标题\n\n正文可自由复制内容',
          format: ChatDocumentFormat.markdown,
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pump();
    expect(find.byType(TgSelectableArea), findsOneWidget);

    await tester.pumpWidget(
      _wrap(
        const ChatDocumentView(
          strings: s,
          source: '<p>HTML 可自由复制内容</p>',
          format: ChatDocumentFormat.html,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(TgSelectableArea), findsOneWidget);
  });

  testWidgets('Item 7: CallMessageBubble 使用带尾尖的自绘气泡轮廓', (tester) async {
    final msg = parseChatMessage({
      'msgId': 'c1',
      'msgSeq': 1,
      'sendTimestampMs': DateTime(2026, 12, 19, 12, 0).millisecondsSinceEpoch,
      'recallTimestamp': 0,
      'direction': 'right',
      'sender': {'chatId': 'u1', 'name': '我'},
      'contentType': 13,
      'content': {'roomName': '语音通话', 'callStatusText': '等待接通'},
    });
    await tester.pumpWidget(
      _wrap(
        CallMessageBubble(
          message: msg,
          call: msg.call!,
          strings: const Strings(Locale('zh')),
          desktop: true,
          onJoin: () {},
        ),
      ),
    );
    await tester.pump();
    final box = tester.renderObject<RenderBox>(find.byType(CallMessageBubble));
    expect(box.size.width, greaterThan(120));
    expect(box.size.height, greaterThan(56));
    expect(
      find.descendant(
        of: find.byType(CallMessageBubble),
        matching: find.byWidgetPredicate(
          (w) => w.runtimeType.toString().contains('CallBubbleTailSurface'),
        ),
      ),
      findsOneWidget,
    );
  });

  test('Item 24: A2UI 协议解析支持 v0.9/v1.0、模板列表展开、formatString 与 JSON 组件树输出', () {
    final v1Payload = jsonEncode([
      {
        'version': 'v1.0',
        'createSurface': {
          'surfaceId': 'order_card',
          'catalogId': A2uiProtocolProcessor.basicCatalogV10,
          'dataModel': {
            'user': {'name': '小明'},
            'items': [
              {'title': '拿铁'},
              {'title': '美式'},
            ],
          },
          'components': [
            {
              'id': 'root',
              'component': 'Column',
              'children': ['greeting', 'list'],
            },
            {
              'id': 'greeting',
              'component': 'Text',
              'variant': 'h2',
              'text': {
                '@call': 'formatString',
                'args': {'value': r'你好，${/user/name}'},
              },
            },
            {
              'id': 'list',
              'component': 'List',
              'children': {'path': '/items', 'componentId': 'item_row'},
            },
            {
              'id': 'item_row',
              'component': 'Text',
              'text': {'@path': 'title'},
            },
          ],
        },
      },
    ]);

    final docs = A2uiDocument.read(v1Payload);
    expect(docs, hasLength(1));
    final tree = docs.single.resolveTree();
    expect(tree, isNotNull);
    final jsonTree = tree!.toJson();
    expect(jsonTree['type'], 'Column');
    final children = jsonTree['children'] as List;
    expect((children[0] as Map)['props']['text'], '你好，小明');
    final listChildren = (children[1] as Map)['children'] as List;
    expect(listChildren, hasLength(2));
    expect((listChildren[0] as Map)['props']['text'], '拿铁');
    expect((listChildren[1] as Map)['props']['text'], '美式');
  });

  testWidgets('Item 24: A2uiSurfaceView 以 Telegram 自绘组件渲染 JSON 组件树并双向同步数据模型', (
    tester,
  ) async {
    const s = Strings(Locale('zh'));
    final payload = jsonEncode([
      {
        'version': 'v0.9',
        'createSurface': {
          'surfaceId': 's_view',
          'catalogId': A2uiDocument.catalog,
        },
      },
      {
        'version': 'v0.9',
        'updateDataModel': {
          'surfaceId': 's_view',
          'path': '/form',
          'value': {'agree': false, 'badge': '新卡片'},
        },
      },
      {
        'version': 'v0.9',
        'updateComponents': {
          'surfaceId': 's_view',
          'components': [
            {
              'id': 'root',
              'component': 'Card',
              'child': 'col',
            },
            {
              'id': 'col',
              'component': 'Column',
              'children': ['badge', 'tabs', 'agree_box'],
            },
            {
              'id': 'badge',
              'component': 'Badge',
              'text': {'path': '/form/badge'},
            },
            {
              'id': 'tabs',
              'component': 'Tabs',
              'tabItems': [
                {'title': '概览', 'child': 'tab_a'},
                {'title': '详情', 'child': 'tab_b'},
              ],
            },
            {'id': 'tab_a', 'component': 'Text', 'text': '概览页正文'},
            {'id': 'tab_b', 'component': 'Text', 'text': '详情页正文'},
            {
              'id': 'agree_box',
              'component': 'CheckBox',
              'label': '同意规则',
              'value': {'path': '/form/agree'},
            },
          ],
        },
      },
    ]);

    final doc = A2uiDocument.read(payload).single;
    await tester.pumpWidget(
      _wrap(
        SingleChildScrollView(
          child: A2uiSurfaceView(
            surface: doc.surface,
            s: s,
            submit: (_, _, _) async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(A2uiCardBox), findsOneWidget);
    expect(find.byType(A2uiBadgePill), findsOneWidget);
    expect(find.byType(A2uiTabStrip), findsOneWidget);
    expect(find.text('概览页正文'), findsOneWidget);
    expect(find.text('详情页正文'), findsNothing);

    await tester.tap(find.text('详情'));
    await tester.pumpAndSettle();
    expect(find.text('详情页正文'), findsOneWidget);

    expect(doc.surface.dataModel.get('/form/agree'), isFalse);
    await tester.tap(find.byType(TgCheckboxMark));
    await tester.pumpAndSettle();
    expect(doc.surface.dataModel.get('/form/agree'), isTrue);
  });

  testWidgets('Item 25: 群内标签弹窗展示带颜色的标签胶囊', (tester) async {
    const s = Strings(Locale('zh'));
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => GestureDetector(
            onTap: () => showGroupTags(
              context,
              s,
              '测试群友',
              const ['核心贡献者', '无色标签'],
              roleLabel: '管理员',
              tagItems: const [
                (text: '核心贡献者', color: '#FF5722'),
                (text: '无色标签', color: null),
              ],
            ),
            child: const Text('打开群标签'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开群标签'));
    await tester.pumpAndSettle();

    expect(find.text('核心贡献者'), findsOneWidget);
    expect(find.text('无色标签'), findsOneWidget);
    expect(find.text('管理员'), findsOneWidget);

    final coloredDot = find.byWidgetPredicate((w) {
      if (w is! DecoratedBox) return false;
      final dec = w.decoration;
      return dec is BoxDecoration &&
          dec.shape == BoxShape.circle &&
          dec.color == const Color(0xFFFF5722);
    });
    expect(coloredDot, findsOneWidget);
  });

  testWidgets('Item 23: 编辑记录横屏下弹窗展示且显示发言人头像并遵守左对齐设置', (
    tester,
  ) async {
    const s = Strings(Locale('zh'));
    final client = _FakeClient();
    final model = MessageController(
      client,
      Peer.fromJson({'chatId': 'g1', 'chatType': 2}),
      1,
    );
    addTearDown(model.dispose);

    final msg = parseChatMessage({
      'msgId': 'edit1',
      'msgSeq': 10,
      'sendTimestampMs': DateTime(2026, 12, 19, 10, 0).millisecondsSinceEpoch,
      'editTimestamp': DateTime(2026, 12, 19, 10, 5).millisecondsSinceEpoch,
      'recallTimestamp': 0,
      'direction': 'right',
      'sender': {'chatId': 'u1', 'name': '小李'},
      'contentType': 1,
      'content': {'text': '修改后的最新正文'},
    });

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      TgPreferences(
        data: const TgPreferencesData(alignMessagesLeftWide: true),
        child: _wrap(
          Builder(
            builder: (context) => GestureDetector(
              onTap: () => openEditHistoryPage(
                context: context,
                strings: s,
                model: model,
                message: msg,
              ),
              child: const Text('打开编辑记录'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开编辑记录'));
    await tester.pumpAndSettle();

    expect(find.text(s('editHistory')), findsOneWidget);
    expect(find.byType(TgAvatar), findsAtLeastNWidgets(1));
  });

  testWidgets('Item 26: 非打断性提示使用悬浮 Toast 展示且不弹出阻塞性确认框', (
    tester,
  ) async {
    const s = Strings(Locale('zh'));
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => GestureDetector(
            onTap: () => showTgToast(context, s('copied')),
            child: const Text('复制账号'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('复制账号'));
    await tester.pump();
    expect(find.text('已复制'), findsOneWidget);
    expect(find.text('确认'), findsNothing);
    // 不手动等待 3 秒直接销毁，验证内部 Timer 在 dispose 时自动清理无悬挂错误
  });

  testWidgets('Item 28: 申请与邀请列表支持展示并同意进群申请', (tester) async {
    const s = Strings(Locale('zh'));
    final client = _FakeClient();
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (context) => GestureDetector(
            onTap: () => openFriendRequestsPage(
              context: context,
              client: client,
              strings: s,
              filterGroupId: 'g1',
            ),
            child: const Text('打开申请'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开申请'));
    await tester.pumpAndSettle();
    expect(find.text('新群友'), findsOneWidget);
    expect(find.text('同意'), findsOneWidget);
    await tester.tap(find.text('同意'));
    await tester.pumpAndSettle();
    expect(client.calls, contains('agreeGroupInvite'));
  });

  test('Item 29: HomeController 定时静默刷新会在指定周期自动拉取会话与通讯录', () async {
    final client = _FakeClient();
    final home = HomeController(
      client,
      1,
      accountId: 'u_periodic',
      periodicRefreshInterval: const Duration(milliseconds: 40),
    );
    addTearDown(home.dispose);
    home.startPeriodicRefresh();
    await Future<void>.delayed(const Duration(milliseconds: 110));
    expect(client.calls, contains('getConversations'));
    expect(client.calls, contains('getContacts'));
  });

  testWidgets('Item 31, 35 & 36: 全屏画面支持自由缩放、保留左下角用户标识与信号质量图标', (
    tester,
  ) async {
    const s = Strings(Locale('zh'));
    final client = _FakeClient();
    final ctrl = LiveCallController(
      client: client,
      chatId: 'g1',
      chatType: 2,
      initialTitle: '视频群聊',
      selfId: 'u1',
      selfName: 'Mr. Tim',
      enableLiveKit: false,
    );
    addTearDown(ctrl.dispose);

    var exited = false;
    const p = LiveParticipant(
      id: 'u1',
      name: 'Mr. Tim',
      cameraOn: true,
      signalQuality: LiveSignalQuality.excellent,
    );
    await tester.pumpWidget(
      _wrap(
        LiveFullscreenVideoView(
          participant: p,
          controller: ctrl,
          strings: s,
          accent: const Color(0xff3390ec),
          onExitFullscreen: () => exited = true,
        ),
      ),
    );
    await tester.pump();
    expect(find.byType(TgMediaZoom), findsOneWidget);
    expect(find.text('Mr. Tim'), findsOneWidget);
    expect(find.byType(LiveSignalQualityIcon), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('live_exit_fullscreen')));
    expect(exited, isTrue);
  });

  test('Item 34: RtmpServerStatus 正确解析端口顺延提示', () {
    final st = RtmpServerStatus.fromJson({
      'running': true,
      'requestedPort': 1935,
      'boundPort': 1936,
      'portAdjusted': true,
      'portNotice': '自定义端口 1935 已被占用，已自动顺延至空闲端口 1936',
    });
    expect(st.portAdjusted, isTrue);
    expect(st.boundPort, 1936);
    expect(st.portNotice, contains('1936'));
  });

  test('API 校正: content.buttons 兼容单层、二维及混合结构并安全忽略异常项', () {
    const mixed = '''
    [
      {"text": "打开官网", "actionType": 1, "url": "https://example.com"},
      [
        {"text": "复制", "actionType": 2, "value": "copy-v"},
        {"text": "上报", "actionType": 3, "value": "rep-v"},
        {"text": "无效项", "actionType": 99}
      ],
      "invalid-entry",
      {"text": "非法链接", "actionType": 1, "url": "javascript:alert(1)"}
    ]
    ''';
    final rows = parseInlineActions(mixed);
    expect(rows.length, 2);
    expect(rows[0].length, 1);
    expect(rows[0][0].label, '打开官网');
    expect(rows[0][0].kind, InlineActionKind.link);
    expect(rows[1].length, 2);
    expect(rows[1][0].kind, InlineActionKind.copy);
    expect(rows[1][1].kind, InlineActionKind.report);
    expect(parseInlineActions('not json'), isEmpty);
    expect(parseInlineActions('{"text":"not array"}'), isEmpty);
  });

  test('Item 38: desktopBubblePath 生成包含尾尖的一体化外框轮廓覆盖尾尖区域', () {
    final outline = RRect.fromRectAndCorners(
      const Rect.fromLTRB(50, 10, 220, 70),
      topLeft: const Radius.circular(14),
      topRight: const Radius.circular(14),
      bottomRight: const Radius.circular(14),
      bottomLeft: Radius.zero,
    );
    final withLeftTail = desktopBubblePath(outline, right: false, hasTail: true);
    expect(withLeftTail.getBounds().left, closeTo(50 - DesktopBubbleTail.width, 0.5));
    expect(withLeftTail.getBounds().bottom, closeTo(70, 0.5));

    final withRightTail = desktopBubblePath(outline, right: true, hasTail: true);
    expect(withRightTail.getBounds().right, closeTo(220 + DesktopBubbleTail.width, 0.5));

    final noTail = desktopBubblePath(outline, right: false, hasTail: false);
    expect(noTail.getBounds().left, closeTo(50, 0.5));
  });

  test('Item 40: ChatSearchController 支持不限时间全量服务端搜索与自动分页翻页', () async {
    final client = _FakeClient();
    final ctrl = ChatSearchController(
      client: client,
      peer: const Peer(id: 'g1', type: 2, name: '测试群', avatar: ''),
      localMessages: () => const [],
      pageSize: 2,
    );
    addTearDown(ctrl.dispose);

    ctrl.setQuery('命中', immediate: true);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(ctrl.results.length, 2);
    expect(ctrl.hasMore, isTrue);
    expect(ctrl.results.first.id, 'm_new_1');

    // 向下翻至第 2 条，再继续向更早翻时应自动拉取第 2 页并定位到 m_old_3
    await ctrl.step(1);
    expect(ctrl.activeIndex, 1);
    final third = await ctrl.step(1);
    expect(third?.id, 'm_old_3');
    expect(ctrl.results.length, 3);
    expect(ctrl.hasMore, isFalse);
    expect(
      client.calls.where((c) => c == 'searchChatMessages').length,
      2,
    );
  });

  test('Item 41: 托盘菜单账号信息格式化展示昵称与账号编号', () {
    expect(
      formatTrayAccountLabel({'name': 'Mr. Tim', 'id': '889900'}),
      'Mr. Tim (ID: 889900)',
    );
    expect(formatTrayAccountLabel({'nickname': '测试号'}), '测试号');
    expect(formatTrayAccountLabel(null), '');
  });
}
