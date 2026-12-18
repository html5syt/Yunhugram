import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/bubbles/bubble.dart';
import 'package:yunhugram/features/messages/bubbles/bubble_tooltip.dart';
import 'package:yunhugram/features/messages/controller.dart';
import 'package:yunhugram/features/messages/edit_history_page.dart';
import 'package:yunhugram/features/messages/info/group_roles.dart';
import 'package:yunhugram/features/messages/info/mobile_sender_profile.dart';
import 'package:yunhugram/features/messages/info/sender_profile_modal.dart';
import 'package:yunhugram/features/messages/gallery/attach_bottom_bar.dart';
import 'package:yunhugram/features/messages/gallery/camera_tile.dart';
import 'package:yunhugram/features/messages/gallery/panel.dart';
import 'package:yunhugram/features/messages/message.dart';
import 'package:yunhugram/features/profile/scan_page.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/theme/theme.dart';

class _StubClient implements CoreClient {
  final _updates = StreamController<Map<String, dynamic>>.broadcast();

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  @override
  Future<Map<String, dynamic>> request(
    String kind, [
    Map<String, dynamic> args = const {},
  ]) async => switch (kind) {
    'getMessageEditHistory' => {
      'total': 2,
      'list': [
        {
          'contentOld': '{"text":"第一版内容"}',
          'contentType': 1,
          'msgTime': 1700000000000,
        },
        {
          'contentOld': '{"text":"第二版内容"}',
          'contentType': 1,
          'msgTime': 1700000060000,
        },
      ],
    },
    'getChatUser' => {
      'user': {
        'userId': 'u200',
        'name': '移动端用户',
        'avatarUrl': '',
        'doNotDisturb': false,
        'introduction': '个人简介测试',
      },
    },
    _ => const {},
  };

  @override
  void dispose() => _updates.close();
}

void main() {
  final strings = Strings(const Locale('zh'));

  test('群标签解析与头衔高亮：普通成员显示自定义标签，群主与管理员返回高亮身份类型', () {
    final roles = GroupRoles({
      'owner': 'u_owner',
      'admin': ['u_admin'],
    });
    final memberMsg = parseChatMessage({
      'msgId': 'm1',
      'msgSeq': 1,
      'contentType': 1,
      'sendTimestampMs': 1700000000000,
      'recallTimestamp': 0,
      'direction': 'left',
      'sender': {
        'chatId': 'u_member',
        'name': '普通成员',
        'tag': [
          {'text': '技术达人', 'color': '#3A8BFF'},
          {'text': '热心群友'},
        ],
      },
      'content': {'text': '大家好'},
    });
    final adminMsg = parseChatMessage({
      'msgId': 'm2',
      'msgSeq': 2,
      'contentType': 1,
      'sendTimestampMs': 1700000001000,
      'recallTimestamp': 0,
      'direction': 'left',
      'sender': {
        'chatId': 'u_admin',
        'name': '管理员小王',
        'tag': [
          {'text': '秩序维护'},
        ],
      },
      'content': {'text': '欢迎'},
    });

    final memberBadge = resolveBubbleRole(
      strings: strings,
      roles: roles,
      message: memberMsg,
    );
    expect(memberBadge, isNotNull);
    expect(memberBadge!.kind, GroupRoleKind.tag);
    expect(memberBadge.text, '技术达人');
    expect(memberBadge.customColor, const Color(0xff3a8bff));

    final memberTip = buildGroupRoleTooltip(
      strings: strings,
      badge: memberBadge,
      tags: chatMessageTags(memberMsg),
    );
    expect(memberTip, contains('技术达人、热心群友'));
    expect(memberTip.contains('·'), isFalse);

    final adminBadge = resolveBubbleRole(
      strings: strings,
      roles: roles,
      message: adminMsg,
    );
    expect(adminBadge, isNotNull);
    expect(adminBadge!.kind, GroupRoleKind.admin);
    expect(adminBadge.text, '管理员');

    final adminTip = buildGroupRoleTooltip(
      strings: strings,
      badge: adminBadge,
      tags: chatMessageTags(adminMsg),
    );
    expect(adminTip, contains('管理员'));
    expect(adminTip, contains('秩序维护'));
    expect(adminTip.contains('·'), isFalse);

    final exact = formatExactTimestamp(DateTime(2026, 12, 18, 9, 5, 7));
    expect(exact, '2026-12-18 09:05:07');
  });

  testWidgets('编辑记录页以真实消息气泡展示所有历史版本，并可切换从新到旧/从旧到新排序', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = _StubClient();
    addTearDown(client.dispose);
    const peer = Peer(id: 'g1', type: 2, name: '测试群');
    final controller = MessageController(client, peer, 1);
    addTearDown(controller.dispose);
    final editedMsg = parseChatMessage({
      'msgId': 'm_edit',
      'msgSeq': 10,
      'contentType': 1,
      'sendTimestampMs': 1700000120000,
      'recallTimestamp': 0,
      'editTimestamp': 1700000120000,
      'direction': 'left',
      'sender': {'chatId': 'u1', 'name': '小李'},
      'content': {'text': '当前最新内容'},
    });

    await tester.pumpWidget(
      TgTheme(
        palette: TgTheme.day,
        child: WidgetsApp(
          color: TgTheme.day.surface,
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (ctx, _, _) => Builder(
                  builder: (inner) => GestureDetector(
                    onTap: () => openEditHistoryPage(
                      context: inner,
                      strings: strings,
                      model: controller,
                      message: editedMsg,
                    ),
                    child: const Text('打开历史'),
                  ),
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('打开历史'));
    await tester.pumpAndSettle();

    expect(find.text('编辑记录'), findsOneWidget);
    expect(find.byType(MessageBubble), findsNWidgets(3));
    expect(find.text('从新到旧'), findsOneWidget);

    final bubblesBefore = tester
        .widgetList<MessageBubble>(find.byType(MessageBubble))
        .map((b) => b.data.text)
        .toList();
    expect(bubblesBefore, ['当前最新内容', '第二版内容', '第一版内容']);

    await tester.tap(find.byKey(const ValueKey('edit_history_sort_toggle')));
    await tester.pumpAndSettle();

    expect(find.text('从旧到新'), findsOneWidget);
    final bubblesAfter = tester
        .widgetList<MessageBubble>(find.byType(MessageBubble))
        .map((b) => b.data.text)
        .toList();
    expect(bubblesAfter, ['第一版内容', '第二版内容', '当前最新内容']);
  });

  testWidgets('竖屏下点击发送者头像展示 Telegram 移动端资料页而非桌面居中弹窗', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = _StubClient();
    addTearDown(client.dispose);

    await tester.pumpWidget(
      TgTheme(
        palette: TgTheme.day,
        child: WidgetsApp(
          color: TgTheme.day.surface,
              onGenerateRoute: (_) => PageRouteBuilder<void>(
                pageBuilder: (ctx, _, _) => Builder(
                  builder: (inner) => GestureDetector(
                    onTap: () => showSenderProfileModal(
                      inner,
                      client: client,
                      strings: strings,
                      userId: 'u200',
                      initialName: '移动端用户',
                      initialAvatar: '',
                      onOpenChat: (_) {},
                    ),
                    child: const Text('打开资料'),
                  ),
                ),
              ),
        ),
      ),
    );
    await tester.tap(find.text('打开资料'));
    await tester.pumpAndSettle();

    expect(find.byType(MobileSenderProfilePage), findsOneWidget);
    expect(find.text('移动端用户'), findsWidgets);
    expect(find.text('消息'), findsOneWidget);
    expect(find.text('二维码'), findsOneWidget);
    expect(find.text('分享'), findsOneWidget);
  });

  testWidgets('扫码页以 Telegram 全屏取景框呈现并集成相册扫码按钮', (tester) async {
    tester.view.physicalSize = const Size(412, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final client = _StubClient();
    addTearDown(client.dispose);

    await tester.pumpWidget(
      TgTheme(
        palette: TgTheme.day,
        child: WidgetsApp(
          color: TgTheme.day.surface,
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (_, _, _) => ProfileScanPage(
              client: client,
              strings: strings,
              onAdded: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('扫描二维码'), findsOneWidget);
    expect(find.bySemanticsLabel(strings('scanFromImage')), findsOneWidget);
  });

  testWidgets('竖屏附件发送面板采用 Telegram 底部悬浮胶囊栏、相机格与相册/视频/文件页签', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      TgTheme(
        palette: TgTheme.day,
        child: WidgetsApp(
          color: TgTheme.day.surface,
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (ctx, _, _) => Builder(
              builder: (inner) => GestureDetector(
                onTap: () => showChatGallery(inner, strings),
                child: const Text('打开附件'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开附件'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));

    expect(find.byType(AttachBottomBar), findsOneWidget);
    expect(find.text('相册'), findsOneWidget);
    expect(find.text('视频'), findsOneWidget);
    expect(find.text('文件'), findsOneWidget);
    expect(find.byType(AttachCameraTile), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('attach_tab_file')));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('浏览系统文件'), findsOneWidget);
    expect(find.text('发送原图或原视频文件'), findsOneWidget);
  });
}
