import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/live/live_call_controls.dart';
import 'package:yunhugram/features/live/live_call_stage.dart';
import 'package:yunhugram/features/live/live_controller.dart';
import 'package:yunhugram/features/live/live_icons.dart';
import 'package:yunhugram/features/live/live_models.dart';
import 'package:yunhugram/features/live/live_record_dialog.dart';
import 'package:yunhugram/features/live/live_settings_dialog.dart';
import 'package:yunhugram/features/messages/bubbles/bubble_markdown.dart';
import 'package:yunhugram/features/messages/bubbles/chat_markdown.dart';
import 'package:yunhugram/features/messages/chat_search_controller.dart';
import 'package:yunhugram/features/messages/chat_shells.dart';
import 'package:yunhugram/features/messages/media/desktop_media_window.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/theme/preferences.dart';
import 'package:yunhugram/ui/theme/theme.dart';

class _MockCoreClient implements CoreClient {
  final calls = <(String, Map<String, dynamic>)>[];
  String roomOwnerId = 'u1';

  @override
  Stream<Map<String, dynamic>> get updates => const Stream.empty();

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    calls.add((type, Map<String, dynamic>.from(args)));
    switch (type) {
      case 'joinLiveRoom':
      case 'createOrInviteLiveRoom':
        return {
          'roomId': 'r_100',
          'chatId': args['chatId'] ?? 'g1',
          'joinToken': '',
          'serverUrl': 'wss://livekit.jwznb.com',
        };
      case 'getLiveRoomInfo':
        return {
          'room': {'roomId': 'r_100', 'userId': roomOwnerId, 'title': '茶馆通话'},
        };
      case 'getGroupMembers':
        return {
          'members': [
            {
              'userInfo': {
                'userId': '2885433',
                'nickname': '小云同学',
                'avatarUrl': '',
              },
            },
          ],
        };
      case 'getChatUser':
        return {
          'user': {
            'userId': args['userId'] ?? '',
            'nickname': '远端好友',
            'avatarUrl': '',
          },
        };
      case 'callRecordStart':
        return {'recording': true, 'path': args['path']};
      case 'callRecordStop':
        return {'recording': false, 'path': 'saved_call.wav'};
      case 'searchChatMessages':
        final cursorTime = (args['time'] as num?)?.toInt() ??
            ChatSearchController.maxTimestampMs;
        if (cursorTime >= 2000) {
          return {
            'list': [
              {
                'id': 'm_new',
                'sequence': 200,
                'name': '甲',
                'avatarUrl': '',
                'content': '最新匹配消息',
                'type': '1',
                'time': 2000,
                'timeText': '2026-12-19 10:00',
              },
            ],
            'hasMore': true,
            'nextTime': 1999,
          };
        }
        return {
          'list': [
            {
              'id': 'm_old',
              'sequence': 100,
              'name': '甲',
              'avatarUrl': '',
              'content': '更早匹配消息',
              'type': '1',
              'time': 1000,
              'timeText': '2026-12-18 10:00',
            },
          ],
          'hasMore': false,
          'nextTime': 999,
        };
      default:
        return const {};
    }
  }

  @override
  void dispose() {}
}

Widget _wrap(Widget child, {Size size = const Size(900, 700)}) {
  final palette = tgAccentPalette(Brightness.dark, TgAccent.classic, desktop: true);
  return MediaQuery(
    data: MediaQueryData(size: size),
    child: TgPreferences(
      data: const TgPreferencesData(),
      child: TgTheme(
        palette: palette,
        child: WidgetsApp(
          color: palette.accentText,
          pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
            settings: settings,
            pageBuilder: (ctx, _, _) => builder(ctx),
          ),
          home: child,
        ),
      ),
    ),
  );
}

const _samplePeer = Peer(
  id: 'g1',
  type: 2,
  name: '茶馆',
  avatar: '',
);

void main() {
  final s = Strings(const Locale('zh'));

  test('1. MediaViewerGuard 防抖与自动释放', () async {
    MediaViewerGuard.release();
    await Future<void>.delayed(const Duration(milliseconds: 260));
    expect(MediaViewerGuard.tryAcquire(), isTrue);
    expect(MediaViewerGuard.tryAcquire(), isFalse);
    MediaViewerGuard.release();
    await Future<void>.delayed(const Duration(milliseconds: 260));
    expect(MediaViewerGuard.tryAcquire(), isTrue);
    MediaViewerGuard.release();
  });

  test('2 & 5A. 冲突提示自动消失且 RTMP 推流不弹接管提示条', () async {
    final client = _MockCoreClient();
    final ctrl = LiveCallController(
      client: client,
      chatId: 'g1',
      chatType: 2,
      initialTitle: '测试通话',
      selfId: 'u1',
      selfName: '我',
      enableLiveKit: false,
    );
    await ctrl.startOrJoin();
    ctrl.applyRtmpStatusForTest(
      const RtmpServerStatus(
        running: true,
        boundPort: 19350,
        bridgePort: 19351,
        rooms: [
          RtmpRoomStatus(
            chatId: 'g1',
            roomId: 'r_100',
            serverUrl: 'rtmp://127.0.0.1:19350/g1',
            streamKey: 'k',
            publisherConnected: true,
            hasVideoInput: true,
          ),
        ],
      ),
    );
    expect(ctrl.priorityNotice, isNull);
    await ctrl.toggleCamera();
    expect(ctrl.priorityNotice, 'livePriorityBlockedByRtmp');
    await Future<void>.delayed(const Duration(milliseconds: 3700));
    expect(ctrl.priorityNotice, isNull);
    ctrl.dispose();
  });

  test('10. 房间人员预拉取群内成员昵称与头像', () async {
    final client = _MockCoreClient();
    final ctrl = LiveCallController(
      client: client,
      chatId: 'g1',
      chatType: 2,
      initialTitle: '测试通话',
      selfId: 'u1',
      selfName: '我',
      enableLiveKit: false,
    );
    await ctrl.startOrJoin();
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(client.calls.any((c) => c.$1 == 'getGroupMembers'), isTrue);
    ctrl.dispose();
  });

  test('14. 聊天搜索从新到旧流式返回并后台自动续拉更早页', () async {
    final client = _MockCoreClient();
    final search = ChatSearchController(
      client: client,
      peer: _samplePeer,
      localMessages: () => const [],
    );
    search.setQuery('匹配', immediate: true);
    await Future<void>.delayed(const Duration(milliseconds: 160));
    expect(search.results.length, 2);
    expect(search.results.first.id, 'm_new');
    expect(search.results.last.id, 'm_old');
    expect(search.hasMore, isFalse);
    search.dispose();
  });

  testWidgets('13. 竖屏下群看板横幅位于视频聊天横幅上方', (tester) async {
    await tester.pumpWidget(
      _wrap(
        AndroidChatShell(
          peer: _samplePeer,
          backLabel: '返回',
          wallpaperUpdates: ValueNotifier<int>(0),
          onInfo: () {},
          liveBanner: const SizedBox(
            key: ValueKey('live_banner_slot'),
            height: 44,
          ),
          board: const SizedBox(
            key: ValueKey('board_banner_slot'),
            height: 44,
          ),
          historyBuilder: (_, _) => const SizedBox.expand(),
        ),
        size: const Size(390, 844),
      ),
    );
    final boardTop =
        tester.getTopLeft(find.byKey(const ValueKey('board_banner_slot'))).dy;
    final liveTop =
        tester.getTopLeft(find.byKey(const ValueKey('live_banner_slot'))).dy;
    expect(boardTop, lessThan(liveTop));
  });

  testWidgets('15. 有信号质量时显示 WiFi 图标，unknown 时隐藏', (tester) async {
    await tester.pumpWidget(
      _wrap(
        LiveParticipantListCard(
          participants: const [
            LiveParticipant(
              id: 'u1',
              name: '我',
              isSelf: true,
              signalQuality: LiveSignalQuality.excellent,
            ),
            LiveParticipant(
              id: 'u2',
              name: '甲',
              isSelf: false,
              signalQuality: LiveSignalQuality.good,
            ),
            LiveParticipant(
              id: 'u3',
              name: '乙',
              isSelf: false,
              signalQuality: LiveSignalQuality.unknown,
            ),
          ],
          strings: s,
          cardColor: const Color(0xff18222d),
          accent: const Color(0xff3390ec),
          onInvite: () {},
        ),
      ),
    );
    expect(find.byType(LiveSignalQualityIcon), findsNWidgets(2));
  });

  testWidgets('8. 录音两步式对话框、保存路径询问与顶栏录制小红点', (tester) async {
    LiveRecordConfig? picked;
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (ctx) => Column(
            children: [
              LiveDesktopTitleBar(
                title: 'storage',
                subtitle: '1 名参与者',
                strings: s,
                pinned: false,
                showSidebarToggle: false,
                sidebarOpen: false,
                detachedWindow: false,
                recording: true,
                onMenu: (_) {},
                onTogglePin: () {},
                onToggleSidebar: () {},
                onClose: () {},
              ),
              GestureDetector(
                key: const ValueKey('open_rec'),
                onTap: () async {
                  picked = await showLiveRecordDialog(
                    context: ctx,
                    strings: s,
                    defaultTitle: 'storage',
                    pickSavePath: (name, isVideo) async => 'C:\\tmp\\$name',
                  );
                },
                child: const Text('打开录音'),
              ),
            ],
          ),
        ),
      ),
    );
    expect(find.byKey(const ValueKey('live_recording_dot')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('open_rec')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('开始录音'), findsOneWidget);
    expect(find.text('此聊天将被录音并保存为音频文件'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('live_record_video_checkbox')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('选择视频画面方向'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('live_record_orient_portrait')));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('live_record_continue_btn')));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('添加标题'), findsOneWidget);
    await tester.enterText(
      find.byKey(const ValueKey('live_record_title_input')),
      '周会纪要',
    );
    await tester.tap(find.byKey(const ValueKey('live_record_start_btn')));
    await tester.pump(const Duration(milliseconds: 250));

    expect(picked, isNotNull);
    expect(picked!.recordVideo, isTrue);
    expect(picked!.landscape, isFalse);
    expect(picked!.title, '周会纪要');
    expect(picked!.savePath.endsWith('.mp4'), isTrue);
  });

  testWidgets('17. Markdown 图片渲染为真实 Image 组件而非纯文本 image', (tester) async {
    const mdSource = '正文开始\n\n![image](https://example.com/pic.png)\n\n正文结束';
    expect(isLongMarkdownDocument(mdSource), isTrue);

    await tester.pumpWidget(
      _wrap(
        ChatDocumentView(
          strings: s,
          source: mdSource,
          format: ChatDocumentFormat.markdown,
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('image'), findsNothing);
  });

  testWidgets('18 & 补充18. 非房主隐藏修改标题与结束视频聊天管理选项，房主正常显示', (tester) async {
    final client = _MockCoreClient()..roomOwnerId = 'other_host';
    final nonOwnerCtrl = LiveCallController(
      client: client,
      chatId: 'g1',
      chatType: 2,
      initialTitle: '房间',
      selfId: 'u1',
      selfName: '我',
      enableLiveKit: false,
    );
    await nonOwnerCtrl.startOrJoin();
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (ctx) => GestureDetector(
            key: const ValueKey('open_mobile_menu'),
            onTap: () => showMobileLiveMenu(
              context: ctx,
              controller: nonOwnerCtrl,
              strings: s,
            ),
            child: const Text('菜单'),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open_mobile_menu')));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text(s('liveEditTitle')), findsNothing);
    expect(find.text(s('liveEndVideoChat')), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pump(const Duration(milliseconds: 250));
    nonOwnerCtrl.dispose();

    final nonOwnerCtrl2 = LiveCallController(
      client: client,
      chatId: 'g1',
      chatType: 2,
      initialTitle: '房间',
      selfId: 'u1',
      selfName: '我',
      enableLiveKit: false,
    );
    await nonOwnerCtrl2.startOrJoin();
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (ctx) => GestureDetector(
            key: const ValueKey('open_settings'),
            onTap: () => showLiveSettingsDialog(
              context: ctx,
              controller: nonOwnerCtrl2,
              strings: s,
              onEndCall: () {},
            ),
            child: const Text('设置'),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open_settings')));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text(s('liveEndVideoChat')), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pump(const Duration(milliseconds: 250));
    nonOwnerCtrl2.dispose();

    // 房主应正常看到修改标题与结束视频聊天选项
    final ownerClient = _MockCoreClient()..roomOwnerId = 'u1';
    final ownerCtrl = LiveCallController(
      client: ownerClient,
      chatId: 'g1',
      chatType: 2,
      initialTitle: '房间',
      selfId: 'u1',
      selfName: '我',
      enableLiveKit: false,
    );
    await ownerCtrl.startOrJoin();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (ctx) => GestureDetector(
            key: const ValueKey('open_owner_menu'),
            onTap: () => showMobileLiveMenu(
              context: ctx,
              controller: ownerCtrl,
              strings: s,
            ),
            child: const Text('房主菜单'),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open_owner_menu')));
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text(s('liveEditTitle')), findsOneWidget);
    expect(find.text(s('liveEndVideoChat')), findsOneWidget);
    ownerCtrl.dispose();
  });
}
