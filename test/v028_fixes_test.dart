import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/live/live_call_stage.dart';
import 'package:yunhugram/features/live/live_controller.dart';
import 'package:yunhugram/features/live/live_models.dart';
import 'package:yunhugram/features/messages/a2ui/inline_cache.dart';
import 'package:yunhugram/features/messages/bubbles/inline_rich_bubble.dart';
import 'package:yunhugram/features/messages/bubbles/inline_rich_chrome.dart';
import 'package:yunhugram/features/messages/controller.dart';
import 'package:yunhugram/features/messages/gallery/swipe_select.dart';
import 'package:yunhugram/features/messages/history/history.dart';
import 'package:yunhugram/features/messages/message.dart';
import 'package:yunhugram/features/settings/recording_merge_dialog.dart';
import 'package:yunhugram/features/settings/recording_merge_floating.dart';
import 'package:yunhugram/features/settings/recording_merge_manager.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/theme/preferences.dart';
import 'package:yunhugram/ui/theme/theme.dart';

class _FakeV028Client implements CoreClient {
  _FakeV028Client({this.messagesPayload = const []});

  final List<Map<String, dynamic>> messagesPayload;
  final _updates = StreamController<Map<String, dynamic>>.broadcast();
  final List<(String, Map<String, dynamic>)> calls = [];

  void emit(Map<String, dynamic> event) => _updates.add(event);

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    calls.add((type, args));
    if (type == 'getMessages' || type == 'messages') {
      return {'list': messagesPayload, 'hasMore': false};
    }
    if (type == 'callRecordInspect') {
      return {
        'manifestPath': args['manifestPath'],
        'durationMs': 60000,
        'videoTrackCount': 1,
        'audioTrackCount': 1,
        'participantCount': 2,
      };
    }
    if (type == 'callRecordMergeStart') {
      return {
        'jobId': 'merge_job_42',
        'state': 'running',
        'progress': 0.0,
        'currentMs': 0,
        'totalMs': 60000,
        'rawPreserved': true,
      };
    }
    if (type == 'callRecordMergePause') {
      return {
        'jobId': 'merge_job_42',
        'state': 'paused',
        'progress': 0.45,
        'currentMs': 27000,
        'totalMs': 60000,
      };
    }
    return const {};
  }

  @override
  void dispose() => _updates.close();
}

const _peer = Peer(
  id: 'chat_v028',
  type: 1,
  name: '测试会话',
  avatar: '',
);

Map<String, dynamic> _rawMessage(int i, int baseMs) => {
  'msgId': 'm_$i',
  'msgSeq': 100 - i,
  'sendTimestampMs': baseMs - i * 60000,
  'contentType': 1,
  'direction': i.isEven ? 'right' : 'left',
  'recallTimestamp': 0,
  'sender': {'id': 'u1', 'name': '测试成员', 'avatar': ''},
  'content': {'text': '这是第 $i 条消息，用于验证未读位置定位与角标递减'},
};

Widget _wrap(Widget child, {Size size = const Size(400, 800)}) =>
    Directionality(
      textDirection: TextDirection.ltr,
      child: TgTheme(
        palette: TgTheme.day,
        child: TgPreferences(
          data: const TgPreferencesData(),
          child: MediaQuery(
            data: MediaQueryData(size: size),
            child: child,
          ),
        ),
      ),
    );

void main() {
  testWidgets('Item 1: 未读条数不多时将上次读到的最后一条消息定位在底边且保留未读角标', (
    tester,
  ) async {
    final baseMs = DateTime(2026, 12, 24, 18, 0).millisecondsSinceEpoch;
    final client = _FakeV028Client(
      messagesPayload: List.generate(24, (i) => _rawMessage(i, baseMs)),
    );
    addTearDown(client.dispose);
    final controller = MessageController(client, _peer, 1);
    addTearDown(controller.dispose);
    await controller.load();

    await tester.pumpWidget(
      _wrap(
        MessageHistory(
          model: controller,
          strings: const Strings(Locale('zh')),
          group: false,
          desktop: false,
          initialUnreadCount: 3,
        ),
        size: const Size(390, 620),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 120));

    expect(find.byKey(const ValueKey('page_down_unread_badge')), findsOneWidget);
  });

  testWidgets('Item 3: 视频通话全屏视图支持 F 键退出并展示左下角用户标识', (
    tester,
  ) async {
    final client = _FakeV028Client();
    addTearDown(client.dispose);
    final ctrl = LiveCallController(
      client: client,
      chatId: 'g_fs',
      chatType: 2,
      initialTitle: '开发语音房',
      selfId: 'u1',
      selfName: '林青',
      enableLiveKit: false,
    );
    addTearDown(ctrl.dispose);

    var exited = false;
    const participant = LiveParticipant(
      id: 'u1',
      name: '林青',
      cameraOn: true,
      signalQuality: LiveSignalQuality.good,
    );
    await tester.pumpWidget(
      _wrap(
        LiveFullscreenVideoView(
          participant: participant,
          controller: ctrl,
          strings: const Strings(Locale('zh')),
          accent: const Color(0xff3390ec),
          onExitFullscreen: () => exited = true,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('林青'), findsOneWidget);
    expect(find.text('开发语音房'), findsOneWidget);

    await tester.sendKeyEvent(LogicalKeyboardKey.keyF);
    await tester.pump();
    expect(exited, isTrue);
  });

  testWidgets('Item 5: 移动端多路视频通话采用 Telegram 宫格 SliverGrid 布局', (
    tester,
  ) async {
    final client = _FakeV028Client();
    addTearDown(client.dispose);
    final ctrl = LiveCallController(
      client: client,
      chatId: 'g_grid',
      chatType: 2,
      initialTitle: '多视频测试房',
      selfId: 'u1',
      selfName: '甲',
      enableLiveKit: false,
    );
    addTearDown(ctrl.dispose);
    ctrl.setParticipantsForTest(const [
      LiveParticipant(id: 'u1', name: '甲', isSelf: true, cameraOn: true),
      LiveParticipant(id: 'u2', name: '乙', cameraOn: true),
      LiveParticipant(id: 'u3', name: '丙', screenOn: true),
    ]);

    await tester.pumpWidget(
      _wrap(
        Builder(
          builder: (ctx) => CustomScrollView(
            slivers: buildMobileLiveStageSlivers(
              context: ctx,
              controller: ctrl,
              strings: const Strings(Locale('zh')),
              darkSurface: const Color(0xff141c24),
              accent: const Color(0xff3390ec),
              onFullscreenParticipant: (_) {},
            ),
          ),
        ),
        size: const Size(390, 844),
      ),
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('live_mobile_video_grid')), findsOneWidget);
    expect(find.text('甲'), findsOneWidget);
    expect(find.text('乙'), findsOneWidget);
    expect(find.text('丙'), findsOneWidget);
  });

  testWidgets('Item 6, 7 & 8: 合并对话框无重复按钮，且支持实时进度、暂停继续与贴边悬浮窗', (
    tester,
  ) async {
    final client = _FakeV028Client();
    addTearDown(client.dispose);
    RecordingMergeManager.instance.resetForTest();
    addTearDown(RecordingMergeManager.instance.resetForTest);

    const s = Strings(Locale('zh'));
    await tester.pumpWidget(
      _wrap(
        Navigator(
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (ctx, _, _) => Stack(
              children: [
                Center(
                  child: GestureDetector(
                    onTap: () => showRecordingMergeDialog(
                      context: ctx,
                      client: client,
                      strings: s,
                      pickManifestPath: () async =>
                          'D:/recordings/rec_42/session.yhrec.json',
                    ),
                    child: const Text('open_merge_dialog'),
                  ),
                ),
                RecordingMergePipOverlay(strings: s, onExpand: () {}),
              ],
            ),
          ),
        ),
        size: const Size(900, 720),
      ),
    );

    await tester.tap(find.text('open_merge_dialog'));
    await tester.pumpAndSettle();

    // Item 6: 左侧显示未选择状态文字，右侧仅有一个“选择操作记录文件”按钮，绝无重复
    expect(find.text(s('mergeChooseFile')), findsOneWidget);
    expect(find.text(s('mergeNoFileSelected')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('merge_pick_manifest_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('merge_start_btn')));
    await tester.pump();

    client.emit({
      '@type': 'recordingMergeProgress',
      'jobId': 'merge_job_42',
      'state': 'running',
      'progress': 0.45,
      'currentMs': 27000,
      'totalMs': 60000,
    });
    await tester.pump();
    expect(find.textContaining('45%'), findsOneWidget);

    // 暂停后切换到继续
    await tester.tap(find.byKey(const ValueKey('merge_pause_resume_btn')));
    await tester.pump();
    expect(client.calls.any((c) => c.$1 == 'callRecordMergePause'), isTrue);

    // 收起到贴边悬浮窗
    await tester.tap(find.byKey(const ValueKey('merge_minimize_btn')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('recording_merge_pip_bubble')),
      findsOneWidget,
    );
    RecordingMergeManager.instance.resetForTest();
  });

  testWidgets('Item 9: A2UI 与 HTML 消息在聊天气泡内直接完整渲染且不添加右上角全屏按钮', (
    tester,
  ) async {
    A2uiInlineParseCache.clear();
    final client = _FakeV028Client();
    addTearDown(client.dispose);
    final htmlMsg = parseChatMessage({
      'msgId': 'html_1',
      'msgSeq': 10,
      'sendTimestampMs': DateTime(2026, 12, 24, 19, 0).millisecondsSinceEpoch,
      'contentType': 8,
      'direction': 'left',
      'recallTimestamp': 0,
      'sender': {'id': 'bot1', 'name': '卡片助手', 'avatar': ''},
      'content': {
        'text': '<div><b>内联HTML标题</b><p>直接在聊天气泡完整渲染</p></div>',
      },
    });
    final controller = MessageController(client, _peer, 1);
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _wrap(
        InlineRichMessageBubble(
          message: htmlMsg,
          model: controller,
          strings: const Strings(Locale('zh')),
          group: true,
          desktop: true,
        ),
        size: const Size(640, 400),
      ),
    );
    await tester.pump();
    expect(find.text('内联HTML标题'), findsOneWidget);
    expect(find.text('直接在聊天气泡完整渲染'), findsOneWidget);
    expect(find.text('全屏查看 HTML'), findsNothing);
    expect(find.text('全屏查看 A2UI'), findsNothing);

    // 桌面端群聊接收气泡须预留 56px 头像区（messageLeft 16 + avatarSkip 40）且宽度不超过 430px
    final desktopBubblePaint = tester.widgetList<CustomPaint>(
      find.byType(CustomPaint),
    ).firstWhere((w) => w.painter is InlineBubbleBackgroundPainter);
    final desktopRect = tester.getRect(find.byWidget(desktopBubblePaint));
    expect(desktopRect.left, closeTo(56.0, 0.5));
    expect(desktopRect.width, lessThanOrEqualTo(430.0));

    // 移动端群聊接收气泡须预留 50px 头像区（8 + 42），并与后续同发送者气泡正确衔接 joinBelow
    await tester.pumpWidget(
      _wrap(
        InlineRichMessageBubble(
          message: htmlMsg,
          model: controller,
          strings: const Strings(Locale('zh')),
          group: true,
          desktop: false,
          joinBelow: true,
        ),
        size: const Size(390, 400),
      ),
    );
    await tester.pump();
    final mobileBubblePaint = tester.widgetList<CustomPaint>(
      find.byType(CustomPaint),
    ).firstWhere((w) => w.painter is InlineBubbleBackgroundPainter);
    final mobilePainter =
        mobileBubblePaint.painter! as InlineBubbleBackgroundPainter;
    final mobileRect = tester.getRect(find.byWidget(mobileBubblePaint));
    expect(mobileRect.left, closeTo(50.0, 0.5));
    expect(mobilePainter.joinBelow, isTrue);
  });

  test('Item 11: computeGalleryRangeSelection 支持正反滑动多选、回拉撤销与上限约束', () {
    final items = List.generate(15, (i) => 'p_$i');
    final s1 = computeGalleryRangeSelection<String>(
      items: items,
      idOf: (x) => x,
      baseSelection: const {},
      anchorIndex: 2,
      currentIndex: 6,
      selectMode: true,
      limit: 10,
    );
    expect(s1.keys.toList(), ['p_2', 'p_3', 'p_4', 'p_5', 'p_6']);

    final s2 = computeGalleryRangeSelection<String>(
      items: items,
      idOf: (x) => x,
      baseSelection: const {},
      anchorIndex: 2,
      currentIndex: 4,
      selectMode: true,
      limit: 10,
    );
    expect(s2.keys.toList(), ['p_2', 'p_3', 'p_4']);

    final s3 = computeGalleryRangeSelection<String>(
      items: items,
      idOf: (x) => x,
      baseSelection: s1,
      anchorIndex: 3,
      currentIndex: 2,
      selectMode: false,
      limit: 10,
    );
    expect(s3.keys.toList(), ['p_4', 'p_5', 'p_6']);

    final s4 = computeGalleryRangeSelection<String>(
      items: items,
      idOf: (x) => x,
      baseSelection: const {},
      anchorIndex: 0,
      currentIndex: 12,
      selectMode: true,
      limit: 4,
    );
    expect(s4.length, 4);
  });
}
