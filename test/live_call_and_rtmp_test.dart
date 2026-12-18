import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/live/call_message_bubble.dart';
import 'package:yunhugram/features/live/group_call_bar.dart';
import 'package:yunhugram/features/live/live_call_page.dart';
import 'package:yunhugram/features/live/live_controller.dart';
import 'package:yunhugram/features/live/live_models.dart';
import 'package:yunhugram/features/messages/message.dart';
import 'package:yunhugram/features/messages/page.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/desktop/desktop_action_row.dart';
import 'package:yunhugram/ui/theme/theme.dart';

class _LiveStubClient implements CoreClient {
  final _updates = StreamController<Map<String, dynamic>>.broadcast();
  final List<({String kind, Map<String, dynamic> args})> calls = [];

  bool rtmpRunning = false;
  bool publisherConnected = false;
  String bindIp = '127.0.0.1';
  int requestedPort = 0;
  int boundPort = 19350;
  int bitrateKbps = 2500;
  String streamKey = 'test_key_001';
  List<Map<String, dynamic>> groupRooms = [];

  Map<String, dynamic> _rtmpSnapshot(String chatId) => {
    'running': rtmpRunning,
    'bindIp': bindIp,
    'requestedPort': requestedPort,
    'boundPort': rtmpRunning ? boundPort : 0,
    'bitrateKbps': bitrateKbps,
    'activeCallCount': 1,
    'rooms': [
      {
        'chatId': chatId,
        'roomId': 'room_99',
        'serverUrl': 'rtmp://$bindIp:${rtmpRunning ? boundPort : 1935}/$chatId',
        'streamKey': streamKey,
        'publisherConnected': publisherConnected,
        'width': publisherConnected ? 1280 : 0,
        'height': publisherConnected ? 720 : 0,
        'fps': publisherConnected ? 30.0 : 0.0,
        'bitrateKbps': bitrateKbps,
        'videoFrames': publisherConnected ? 120 : 0,
        'keyframes': publisherConnected ? 4 : 0,
        'codec': publisherConnected ? 'H.264' : '',
      },
    ],
  };

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  @override
  Future<Map<String, dynamic>> request(
    String kind, [
    Map<String, dynamic> args = const {},
  ]) async {
    calls.add((kind: kind, args: Map<String, dynamic>.from(args)));
    final chatId = (args['chatId'] as String?) ?? 'g100';
    return switch (kind) {
      'getGroupLiveRooms' => {'rooms': groupRooms},
      'getGroupMembers' => {
        'list': [
          {'userId': 'u2', 'nickname': '测试成员', 'avatarUrl': ''},
        ],
      },
      'createOrInviteLiveRoom' => {
        'roomId': 'room_99',
        'chatId': chatId,
        'joinToken': '',
        'serverUrl': 'wss://livekit.jwznb.com',
      },
      'joinLiveRoom' => {
        'roomId': args['roomId'] ?? 'room_99',
        'chatId': chatId,
        'joinToken': '',
        'serverUrl': 'wss://livekit.jwznb.com',
      },
      'rtmpRegisterRoom' || 'rtmpGetStatus' => _rtmpSnapshot(chatId),
      'rtmpConfigure' => () {
        if (args['bindIp'] is String) bindIp = args['bindIp'] as String;
        if (args['port'] is int) {
          requestedPort = args['port'] as int;
          if (requestedPort > 0) boundPort = requestedPort;
        }
        if (args['bitrateKbps'] is int) {
          bitrateKbps = args['bitrateKbps'] as int;
        }
        if (args['streamKey'] is String &&
            (args['streamKey'] as String).isNotEmpty) {
          streamKey = args['streamKey'] as String;
        }
        if (args['regenerateKey'] == true) {
          streamKey = 'regen_key_999';
        }
        return _rtmpSnapshot(chatId);
      }(),
      'rtmpStartServer' => () {
        rtmpRunning = true;
        return _rtmpSnapshot(chatId);
      }(),
      'rtmpStopServer' => () {
        rtmpRunning = false;
        publisherConnected = false;
        return _rtmpSnapshot(chatId);
      }(),
      'rtmpUnregisterRoom' => {
        'running': false,
        'bindIp': bindIp,
        'requestedPort': requestedPort,
        'boundPort': 0,
        'bitrateKbps': bitrateKbps,
        'activeCallCount': 0,
        'rooms': const [],
      },
      'hangUpLiveRoom' || 'closeLiveRoom' || 'editLiveRoomTitle' => const {},
      'getLocalMessages' || 'getMessages' => const {'list': []},
      'getGroupInfo' => const {
        'group': {'groupId': 'g100', 'name': '音视频测试群', 'headcount': 8},
      },
      'getGroupBoard' => const {'boards': []},
      'getGroupRoles' => const {'roles': []},
      'getGroupBots' => const {'bots': []},
      _ => const {},
    };
  }

  @override
  void dispose() => _updates.close();
}

Widget _app({required Widget child, Size size = const Size(1280, 800)}) =>
    MediaQuery(
      data: MediaQueryData(size: size),
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: TgTheme(
          palette: TgTheme.day,
          child: WidgetsApp(
            color: const Color(0xff3390ec),
            pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
              settings: settings,
              pageBuilder: (ctx, _, _) => builder(ctx),
            ),
            home: child,
          ),
        ),
      ),
    );

Finder _menuItem(String title) => find.byWidgetPredicate(
  (w) =>
      (w is TgDesktopActionRow && w.title == title) ||
      (w is Text && w.data == title),
);

void main() {
  final strings = Strings(const Locale('zh'));

  test('contentType 13 语音/视频通话消息可完整解析为可点击通话结构', () {
    final msg = parseChatMessage({
      'msgId': 'call_1',
      'msgSeq': 12,
      'sendTimestampMs': 1730000000000,
      'contentType': 13,
      'recallTimestamp': 0,
      'direction': 'left',
      'sender': {'chatId': 'u2', 'name': '张三', 'avatarUrl': ''},
      'content': {
        'text': '{"liveType":"视频通话","liveStatusText":"正在进行中","roomId":"rm_88"}',
        'roomName': 'rm_88',
        'callStatusText': '正在进行中',
      },
    });
    expect(msg.supported, isTrue);
    expect(msg.call, isNotNull);
    expect(msg.call!.roomId, 'rm_88');
    expect(msg.call!.title, '视频通话');
    expect(msg.call!.statusText, '正在进行中');
    expect(msg.call!.isVideo, isTrue);
  });

  testWidgets('通话消息气泡与多房间 GroupCallBar 可优雅展开并触发加入回调', (tester) async {
    ChatCallInfo? joinedCall;
    LiveRoomInfo? joinedRoom;
    const rooms = [
      LiveRoomInfo(
        roomId: 'r1',
        chatId: 'g100',
        title: '周会频道',
        nickname: '张三',
        count: 3,
      ),
      LiveRoomInfo(
        roomId: 'r2',
        chatId: 'g100',
        title: '设计评审',
        nickname: '李四',
        count: 2,
      ),
    ];

    await tester.pumpWidget(
      _app(
        child: Column(
          children: [
            GroupCallBar(
              rooms: rooms,
              strings: strings,
              desktop: true,
              onJoinRoom: (room) => joinedRoom = room,
            ),
            CallMessageBubble(
              message: parseChatMessage({
                'msgId': 'call_bubble_1',
                'msgSeq': 1,
                'sendTimestampMs': 1730000000000,
                'contentType': 13,
      'recallTimestamp': 0,
      'direction': 'left',
                'sender': {'chatId': 'u2', 'name': '张三', 'avatarUrl': ''},
                'content': {
                  'text': '{"liveType":"语音通话","liveStatusText":"等待接通","roomId":"rm_88"}',
                  'roomName': 'rm_88',
                  'callStatusText': '等待接通',
                },
              }),
              call: (
                roomId: 'rm_88',
                title: '语音通话',
                statusText: '等待接通',
                isVideo: false,
              ),
              desktop: true,
              strings: strings,
              onJoin: () => joinedCall = (
                roomId: 'rm_88',
                title: '语音通话',
                statusText: '等待接通',
                isVideo: false,
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pump();

    expect(find.text('正在进行 2 个视频聊天'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('group_call_bar_expand')));
    await tester.pumpAndSettle();

    expect(find.text('周会频道'), findsOneWidget);
    expect(find.text('设计评审'), findsOneWidget);

    await tester.tap(find.text('加入').last);
    await tester.pump();
    expect(joinedRoom?.roomId, 'r2');

    await tester.tap(find.text('语音通话'));
    await tester.pump();
    expect(joinedCall?.roomId, 'rm_88');
  });

  testWidgets('通话界面菜单、设置弹窗与 RTMP 配置弹窗严格符合设计约束并支持启停切换', (
    tester,
  ) async {
    final client = _LiveStubClient();
    addTearDown(client.dispose);

    await tester.pumpWidget(
      _app(
        child: LiveCallPage(
          client: client,
          strings: strings,
          chatId: 'g100',
          chatType: 2,
          initialTitle: '音视频测试群',
          selfId: 'u1',
          selfName: '我自己',
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // 底部 4 个核心操作按钮完整存在，且已移除“消息”与“将我显示为...”。
    expect(find.byKey(const ValueKey('live_btn_screen')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_btn_video')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_btn_mic')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_btn_hangup')), findsOneWidget);
    expect(find.text('将我显示为...'), findsNothing);

    // 打开右上角三点菜单，核验“以其他方式直播...”已迁移至此。
    await tester.tap(find.byKey(const ValueKey('live_top_menu')));
    await tester.pumpAndSettle();
    expect(_menuItem('以其他方式直播...'), findsOneWidget);
    expect(_menuItem('设置'), findsOneWidget);
    expect(_menuItem('结束视频聊天'), findsOneWidget);

    // 打开设置弹窗，核验红叉项已彻底移除。
    await tester.tap(_menuItem('设置'));
    await tester.pumpAndSettle();
    expect(find.text('启用噪音抑制'), findsOneWidget);
    expect(find.text('按下说话快捷按钮'), findsOneWidget);
    expect(find.text('新参与者禁言'), findsNothing);
    expect(find.text('启用消息'), findsNothing);
    expect(find.text('分享邀请链接'), findsNothing);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();

    // 重新打开三点菜单 -> 进入“以其他方式直播...”弹窗。
    await tester.tap(find.byKey(const ValueKey('live_top_menu')));
    await tester.pumpAndSettle();
    await tester.tap(_menuItem('以其他方式直播...'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('rtmp_copy_url')), findsOneWidget);
    expect(find.byKey(const ValueKey('rtmp_config_button')), findsOneWidget);
    expect(find.text('启动RTMP服务器'), findsOneWidget);

    // 打开 RTMP 服务配置子对话框并保存。
    await tester.tap(find.byKey(const ValueKey('rtmp_config_button')));
    await tester.pumpAndSettle();
    expect(find.text('监听 IP'), findsOneWidget);
    expect(find.text('监听端口（0 为随机端口）'), findsOneWidget);
    expect(find.text('推流码率（kbps）'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('rtmp_config_save')));
    await tester.pumpAndSettle();

    // 点击启动并验证文案切换为“停止RTMP服务器”，再点击停止切回。
    await tester.tap(find.byKey(const ValueKey('rtmp_toggle_server')));
    await tester.pumpAndSettle();
    expect(find.text('停止RTMP服务器'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('rtmp_toggle_server')));
    await tester.pumpAndSettle();
    expect(find.text('启动RTMP服务器'), findsOneWidget);
  });

  test('RTMP 推流作为摄像头画面严格遵循摄像头开关状态，挂断后注销路由', () async {
    final client = _LiveStubClient()
      ..rtmpRunning = true
      ..publisherConnected = true;
    addTearDown(client.dispose);

    final ctrl = LiveCallController(
      client: client,
      chatId: 'g100',
      chatType: 2,
      initialTitle: '测试群',
      selfId: 'u1',
      selfName: '我自己',
    );
    await ctrl.startOrJoin();
    expect(ctrl.rtmpCameraFeedActive, isFalse);
    expect(ctrl.rtmpStreamReadyMuted, isTrue);

    await ctrl.toggleCamera();
    expect(ctrl.cameraOn, isTrue);
    expect(ctrl.rtmpCameraFeedActive, isTrue);
    expect(ctrl.rtmpStreamReadyMuted, isFalse);

    await ctrl.hangUp();
    expect(
      client.calls.any((c) => c.kind == 'rtmpUnregisterRoom'),
      isTrue,
    );
    ctrl.dispose();
  });

  testWidgets('桌面端聊天顶栏视频入口去除预订视频，点击开始视频弹出邀请成员弹窗', (
    tester,
  ) async {
    final client = _LiveStubClient()
      ..groupRooms = [
        {
          'roomId': 'r1',
          'chatId': 'g100',
          'title': '例会',
          'chatType': 2,
          'nickname': '张三',
          'count': 2,
        },
      ];
    addTearDown(client.dispose);

    await tester.pumpWidget(
      _app(
        child: MessagePage(
          client: client,
          peer: const Peer(
            id: 'g100',
            type: 2,
            name: '音视频测试群',
            avatar: '',
          ),
          generation: 1,
          strings: strings,
          selfId: 'u1',
          selfName: '我自己',
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));

    // 群聊顶部展示正在进行的视频聊天横幅。
    expect(find.text('例会'), findsOneWidget);

    // 点击顶栏视频聊天按钮：只展示“开始视频聊天”，不展示“预订视频聊天”。
    await tester.tap(find.byKey(const ValueKey('header_video_chat')));
    await tester.pumpAndSettle();
    expect(_menuItem('开始视频聊天'), findsOneWidget);
    expect(_menuItem('预订视频聊天'), findsNothing);

    // 点击“开始视频聊天”弹出“邀请成员”弹窗（image-3 样式，取代身份选择）。
    await tester.tap(_menuItem('开始视频聊天'));
    await tester.pumpAndSettle();
    expect(find.text('邀请成员'), findsOneWidget);
    expect(find.text('测试成员'), findsOneWidget);
  });
}
