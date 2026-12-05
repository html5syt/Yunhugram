import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/android_header.dart';
import 'package:yunhugram/features/messages/attachment_kind.dart';
import 'package:yunhugram/features/messages/chat_shells.dart';
import 'package:yunhugram/features/messages/desktop_header.dart';
import 'package:yunhugram/features/messages/desktop_info_sidebar.dart';
import 'package:yunhugram/features/messages/message.dart';
import 'package:yunhugram/features/messages/page.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/theme/theme.dart';

class _GroupFakeClient implements CoreClient {
  final _updates = StreamController<Map<String, dynamic>>.broadcast();

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  @override
  Future<Map<String, dynamic>> request(
    String kind, [
    Map<String, dynamic> args = const {},
  ]) async => switch (kind) {
    'getMessages' => {'list': <Map<String, dynamic>>[], 'hasMore': false},
    'getChatBoard' => {'board': null},
    'getBotCommands' => {'commands': <Map<String, dynamic>>[]},
    'getGroupInfo' => {
      'group': {
        'groupId': 'g100',
        'name': '技术交流群',
        'introduction': '群简介测试',
        'headcount': 42,
        'permissionLevel': 100,
        'hideGroupMembers': false,
      },
    },
    _ => const {},
  };

  @override
  void dispose() => _updates.close();
}

void main() {
  test('贴纸与个人收藏表情消息（contentType == 7）解析为可显示图片', () {
    final sticker = parseChatMessage({
      'msgId': 's1',
      'msgSeq': 10,
      'contentType': 7,
      'sendTimestampMs': 1700000000000,
      'recallTimestamp': 0,
      'direction': 'left',
      'content': {
        'image': 'sticker/demo_item.webp',
        'stickerItemId': 18951,
        'stickerPackId': 894,
      },
    });
    expect(sticker.supported, isTrue);
    expect(sticker.media, isNotNull);
    expect(sticker.media!.kind, ChatAttachmentKind.image);
    expect(
      sticker.media!.uri.toString(),
      'https://chat-img.jwznb.com/sticker/demo_item.webp',
    );
  });

  testWidgets('群聊在竖屏采用移动端菜单与顶栏，在横屏采用桌面端顶栏与右侧资料栏', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final client = _GroupFakeClient();
    addTearDown(client.dispose);
    const peer = Peer(id: 'g100', type: 2, name: '技术交流群');
    const strings = Strings(Locale('zh'));

    Widget buildHost() => TgTheme(
      palette: TgTheme.day,
      child: WidgetsApp(
        color: const Color(0xffffffff),
        home: MessagePage(
          client: client,
          peer: peer,
          selfId: 'u1',
          generation: 1,
          strings: strings,
          onBack: () {},
        ),
        pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
          settings: settings,
          pageBuilder: (context, _, _) => builder(context),
        ),
      ),
    );

    // 1. 竖屏（移动端界面）：使用 AndroidChatShell，点击右上角更多展示完整群子菜单
    tester.view.physicalSize = const Size(390, 844);
    await tester.pumpWidget(buildHost());
    await tester.pumpAndSettle();
    expect(find.byType(AndroidChatShell), findsOneWidget);
    expect(find.byType(ChatAndroidHeader), findsOneWidget);
    expect(find.byType(DesktopChatShell), findsNothing);

    await tester.tap(find.bySemanticsLabel(strings('more')));
    await tester.pumpAndSettle();
    expect(find.text(strings('chatSearch')), findsOneWidget);
    expect(find.text(strings('groupMembers')), findsOneWidget);
    expect(find.text(strings('inviteToGroup')), findsOneWidget);
    expect(find.text(strings('groupBots')), findsOneWidget);
    expect(find.text(strings('manageGroupTags')), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    // 2. 横屏（桌面端界面）：使用 DesktopChatShell 与右侧 324px 资料侧栏
    tester.view.physicalSize = const Size(1100, 680);
    await tester.pumpWidget(buildHost());
    await tester.pumpAndSettle();
    expect(find.byType(DesktopChatShell), findsOneWidget);
    expect(find.byType(ChatDesktopHeader), findsOneWidget);
    expect(find.byType(AndroidChatShell), findsNothing);

    await tester.tap(find.bySemanticsLabel(strings('chatInfoPanel')));
    await tester.pumpAndSettle();
    expect(find.byType(DesktopChatInfoSidebar), findsOneWidget);
    expect(find.bySemanticsLabel(strings('groupMembers')), findsOneWidget);
    expect(find.bySemanticsLabel(strings('groupBots')), findsOneWidget);
    expect(find.bySemanticsLabel(strings('manageGroupTags')), findsOneWidget);
  });
}
