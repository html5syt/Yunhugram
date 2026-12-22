import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/live/call_message_bubble.dart';
import 'package:yunhugram/features/live/group_call_bar.dart';
import 'package:yunhugram/features/live/incoming_call_overlay.dart';
import 'package:yunhugram/features/messages/media/photo.dart';
import 'package:yunhugram/features/live/live_active_bars.dart';
import 'package:yunhugram/features/live/live_call_page.dart';
import 'package:yunhugram/features/live/live_call_stage.dart';
import 'package:yunhugram/features/live/live_controller.dart';
import 'package:yunhugram/features/live/live_icons.dart';
import 'package:yunhugram/features/live/live_models.dart';
import 'package:yunhugram/features/live/live_session_manager.dart';
import 'package:yunhugram/features/messages/message.dart';
import 'package:yunhugram/features/messages/page.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/desktop/desktop_action_row.dart';
import 'package:yunhugram/ui/glass/glass_surface.dart';
import 'package:yunhugram/ui/theme/theme.dart';

class _LiveStubClient implements CoreClient {
  final _updates = StreamController<Map<String, dynamic>>.broadcast();
  final List<({String kind, Map<String, dynamic> args})> calls = [];

  bool rtmpRunning = false;
  bool publisherConnected = false;
  bool hasVideoInput = false;
  bool hasAudioInput = false;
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
        'hasVideoInput': publisherConnected && hasVideoInput,
        'hasAudioInput': publisherConnected && hasAudioInput,
        'width': publisherConnected && hasVideoInput ? 1280 : 0,
        'height': publisherConnected && hasVideoInput ? 720 : 0,
        'fps': publisherConnected && hasVideoInput ? 30.0 : 0.0,
        'bitrateKbps': bitrateKbps,
        'videoFrames': publisherConnected && hasVideoInput ? 120 : 0,
        'audioFrames': publisherConnected && hasAudioInput ? 90 : 0,
        'keyframes': publisherConnected && hasVideoInput ? 4 : 0,
        'codec': publisherConnected && hasVideoInput ? 'H.264' : '',
        'audioCodec': publisherConnected && hasAudioInput ? 'AAC' : '',
        'audioLevel': publisherConnected && hasAudioInput ? 0.55 : 0.0,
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
        hasVideoInput = false;
        hasAudioInput = false;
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

  testWidgets('桌面端与竖屏 GroupCallBar、宽屏 CallMessageBubble 均符合 Telegram 对齐样式', (
    tester,
  ) async {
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
            GroupCallBar(
              rooms: [rooms.first],
              strings: strings,
              desktop: false,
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

    expect(find.byKey(const ValueKey('desktop_group_call_bar')), findsOneWidget);
    expect(find.byKey(const ValueKey('mobile_group_call_bar')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('mobile_group_call_bar')),
        matching: find.byType(TgGlassSurface),
      ),
      findsOneWidget,
    );

    expect(find.text('正在进行 2 个视频聊天'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('group_call_bar_expand')));
    await tester.pumpAndSettle();

    expect(find.text('设计评审'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('group_call_join_r2')));
    await tester.pump();
    expect(joinedRoom?.roomId, 'r2');

    await tester.tap(find.text('语音通话'));
    await tester.pump();
    expect(joinedCall?.roomId, 'rm_88');
  });

  testWidgets('独立桌面通话窗口、正确屏幕共享图标、Lottie RTMP 弹窗与真实设置项均正常运作', (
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
          enableLiveKit: false,
          detachedWindow: true,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));

    // 独立窗口顶栏包含 Pin 置顶按钮与窗口三键，底部包含正确的屏幕共享矢量图标。
    expect(find.byKey(const ValueKey('live_pin_window')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_win_min')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_win_max')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_win_close')), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (w) => w is LiveVectorIcon && w.kind == LiveVectorIconKind.screenShare,
      ),
      findsOneWidget,
    );
    expect(find.text('将我显示为...'), findsNothing);

    // 打开三点菜单 -> 设置弹窗 -> 验证扬声器/麦克风/噪音抑制/按住说话。
    await tester.tap(find.byKey(const ValueKey('live_top_menu')));
    await tester.pumpAndSettle();
    expect(_menuItem('以其他方式直播...'), findsOneWidget);
    expect(_menuItem('设置'), findsOneWidget);
    expect(_menuItem('结束视频聊天'), findsOneWidget);

    await tester.tap(_menuItem('设置'));
    await tester.pumpAndSettle();
    expect(find.text('扬声器'), findsOneWidget);
    expect(find.text('麦克风'), findsOneWidget);
    expect(find.text('启用噪音抑制'), findsOneWidget);
    expect(find.text('按下说话快捷按钮'), findsOneWidget);
    await tester.tap(find.text('完成'));
    await tester.pumpAndSettle();

    // 重新打开三点菜单 -> 进入“以其他方式直播...”弹窗，验证使用 Lottie 动图。
    await tester.tap(find.byKey(const ValueKey('live_top_menu')));
    await tester.pumpAndSettle();
    await tester.tap(_menuItem('以其他方式直播...'));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(Lottie), findsOneWidget);
    expect(find.byKey(const ValueKey('rtmp_copy_url')), findsOneWidget);
    expect(find.byKey(const ValueKey('rtmp_config_button')), findsOneWidget);
    expect(find.text('启动推流服务'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('rtmp_toggle_server')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('停止推流服务'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('rtmp_toggle_server')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('启动推流服务'), findsOneWidget);
  });

  test('画面来源严格遵循优先级互斥（外部推流 > 屏幕共享 > 摄像头）与外部推流音频混音', () async {
    final client = _LiveStubClient()
      ..rtmpRunning = true
      ..publisherConnected = false
      ..hasVideoInput = false
      ..hasAudioInput = false;
    addTearDown(client.dispose);

    final ctrl = LiveCallController(
      client: client,
      chatId: 'g100',
      chatType: 2,
      initialTitle: '测试群',
      selfId: 'u1',
      selfName: '我自己',
      enableLiveKit: false,
    );
    await ctrl.startOrJoin();

    // 1. 推流已启动但暂无画面时，允许开启摄像头。
    expect(ctrl.rtmpHasVideoInput, isFalse);
    expect(ctrl.canEnableCamera, isTrue);
    expect(await ctrl.toggleCamera(), isTrue);
    expect(ctrl.activeVideoSource, LiveVideoSource.camera);

    // 2. 开启屏幕共享自动关闭摄像头，且共享期间禁止重新开启摄像头。
    expect(await ctrl.startScreenShare(), isTrue);
    expect(ctrl.screenOn, isTrue);
    expect(ctrl.cameraOn, isFalse);
    expect(ctrl.activeVideoSource, LiveVideoSource.screenShare);
    expect(ctrl.canEnableCamera, isFalse);
    expect(await ctrl.toggleCamera(), isFalse);
    expect(ctrl.priorityNotice, 'livePriorityBlockedByScreen');

    // 3. 外部推流突然送入画面和声音：自动关闭屏幕共享，且禁止再开启屏幕共享或摄像头。
    client
      ..publisherConnected = true
      ..hasVideoInput = true
      ..hasAudioInput = true;
    await ctrl.refreshRtmpStatus();
    expect(ctrl.rtmpHasVideoInput, isTrue);
    expect(ctrl.screenOn, isFalse);
    expect(ctrl.cameraOn, isFalse);
    expect(ctrl.activeVideoSource, LiveVideoSource.rtmp);
    expect(ctrl.canEnableScreenShare, isFalse);
    expect(ctrl.canEnableCamera, isFalse);
    expect(await ctrl.startScreenShare(), isFalse);
    expect(await ctrl.toggleCamera(), isFalse);

    // 4. 外部推流带声音 + 开麦时，状态标记为混合输出。
    expect(ctrl.rtmpHasAudioInput, isTrue);
    expect(ctrl.rtmpAudioMixedWithMic, isFalse);
    await ctrl.toggleMute();
    expect(ctrl.muted, isFalse);
    expect(ctrl.rtmpAudioMixedWithMic, isTrue);

    // 5. 音频设备与噪音抑制状态可真实切换。
    await ctrl.setNoiseSuppression(false);
    expect(ctrl.settings.noiseSuppression, isFalse);
    await ctrl.selectSpeaker(
      const LiveAudioDevice(id: 'spk_1', label: '桌面音箱', kind: 'audiooutput'),
    );
    expect(ctrl.settings.speakerId, 'spk_1');
    await ctrl.selectMicrophone(
      const LiveAudioDevice(id: 'mic_1', label: '外置话筒', kind: 'audioinput'),
    );
    expect(ctrl.settings.microphoneId, 'mic_1');

    await ctrl.hangUp();
    expect(client.calls.any((c) => c.kind == 'rtmpUnregisterRoom'), isTrue);
    ctrl.dispose();
  });

  testWidgets('桌面端顶栏视频按钮去除二级菜单，点击直接打开开始视频聊天邀请弹窗', (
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

    expect(find.text('例会'), findsOneWidget);

    // 点击顶栏视频图标直接弹出邀请成员弹窗，不再经过二级子菜单。
    await tester.tap(find.byKey(const ValueKey('header_video_chat')));
    await tester.pumpAndSettle();
    expect(find.text('邀请成员'), findsOneWidget);
    expect(find.text('测试成员'), findsOneWidget);
  });

  testWidgets('竖屏通话最小化后展示顶部蓝色胶囊条与可点击展开控制卡的贴边悬浮球', (
    tester,
  ) async {
    final client = _LiveStubClient();
    addTearDown(client.dispose);
    var expandedCount = 0;

    final ctrl = LiveSessionManager.instance.startOrAttachInProcess(
      client: client,
      chatId: 'g100',
      chatType: 2,
      initialTitle: '竖屏视频聊天',
      selfId: 'u1',
      selfName: '我自己',
      initialRoomId: 'room_99',
      enableLiveKit: false,
    );
    LiveSessionManager.instance.setMobileSheetExpanded(false);

    await tester.pumpWidget(
      _app(
        size: const Size(390, 844),
        child: Stack(
          fit: StackFit.expand,
          children: [
            Column(
              children: [
                MobileActiveCallBar(
                  strings: strings,
                  onExpand: () => expandedCount++,
                ),
              ],
            ),
            MobileCallPipOverlay(
              strings: strings,
              onExpand: () => expandedCount++,
            ),
          ],
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 150));

    expect(find.byKey(const ValueKey('mobile_active_call_bar')), findsOneWidget);
    expect(find.text('查看视频聊天页面'), findsOneWidget);
    expect(find.byKey(const ValueKey('mobile_call_pip_bubble')), findsOneWidget);

    await tester.tap(find.text('查看视频聊天页面'));
    await tester.pump();
    expect(expandedCount, 1);

    await tester.tap(find.byKey(const ValueKey('mobile_call_pip_bubble')));
    await tester.pumpAndSettle();
    expect(find.text('扬声器'), findsOneWidget);
    expect(find.text('取消静音'), findsOneWidget);
    expect(find.text('挂断'), findsOneWidget);
    expect(ctrl.chatId, 'g100');
    await LiveSessionManager.instance.hangUpActive();
    await tester.pump();
  });

  testWidgets(
    'Item 6: 正常通话显示「通话中」并准确适配正在连接、重新连接中、连接失败与已断开状态',
    (tester) async {
      const selfMember = LiveParticipant(
        id: 'u1',
        name: '我自己',
        isSelf: true,
        muted: true,
      );
      const remoteOk = LiveParticipant(
        id: 'u2',
        name: '群友A',
        muted: true,
      );
      const remoteLost = LiveParticipant(
        id: 'u3',
        name: '群友B',
        muted: true,
        connectionLost: true,
      );

      Widget buildCard(
        LiveConnectionState state, {
        bool kicked = false,
        List<LiveParticipant> members = const [selfMember, remoteOk],
      }) => _app(
        size: const Size(420, 600),
        child: LiveParticipantListCard(
          participants: members,
          strings: strings,
          cardColor: const Color(0xff1c2733),
          accent: const Color(0xff5288c1),
          connectionState: state,
          kickedDuplicate: kicked,
          onInvite: () {},
        ),
      );

      await tester.pumpWidget(
        buildCard(
          LiveConnectionState.connected,
          members: const [selfMember, remoteOk, remoteLost],
        ),
      );
      expect(find.text('接听中'), findsNothing);
      expect(find.text('通话中'), findsNWidgets(2));
      expect(find.text('重新连接中...'), findsOneWidget);

      await tester.pumpWidget(buildCard(LiveConnectionState.connecting));
      expect(find.text('正在连接...'), findsOneWidget);

      await tester.pumpWidget(buildCard(LiveConnectionState.reconnecting));
      expect(find.text('重新连接中...'), findsNWidgets(2));

      await tester.pumpWidget(buildCard(LiveConnectionState.failed));
      expect(find.text('连接失败'), findsOneWidget);

      await tester.pumpWidget(
        buildCard(LiveConnectionState.connected, kicked: true),
      );
      expect(find.text('已断开'), findsNWidgets(2));
    },
  );

  test('IncomingCallInfo 正确解析云湖 /v1/live/get-calling 真实单聊与群聊来电结构', () {
    final single = IncomingCallInfo.fromCallingApi({
      'code': 1,
      'data': {
        'chatType': 1,
        'senderNickname': '测试好友',
        'senderAvatar': 'https://chat-img.jwznb.com/avatar/u1.png',
        'message': {
          'msgId': 'room-single-99',
          'senderId': 'u_888',
          'content': '{"liveRoomId":"room-single-99","liveTitle":"视频通话","liveType":"video"}',
        },
      },
    });
    expect(single, isNotNull);
    expect(single!.roomId, 'room-single-99');
    expect(single.chatId, 'u_888');
    expect(single.chatType, 1);
    expect(single.callerName, '测试好友');
    expect(single.isVideo, isTrue);

    final empty = IncomingCallInfo.fromCallingApi({'code': 1, 'data': {}});
    expect(empty, isNull);
  });

  test('chatImageThumbnailUri 仅为七牛原图生成轻量缩略图链接', () {
    final src = Uri.parse('https://chat-img.jwznb.com/sticker/demo.png');
    final thumb = chatImageThumbnailUri(src, maxWidth: 160);
    expect(thumb.toString(), 'https://chat-img.jwznb.com/sticker/demo.png?imageView2/2/w/160/q/75');

    final alreadyQueried = Uri.parse('https://chat-img.jwznb.com/a.png?token=1');
    expect(chatImageThumbnailUri(alreadyQueried, maxWidth: 160), alreadyQueried);

    final otherHost = Uri.parse('https://example.com/demo.png');
    expect(chatImageThumbnailUri(otherHost, maxWidth: 160), otherHost);
  });
}
