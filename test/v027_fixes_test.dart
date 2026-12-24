import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/live/live_controller.dart';
import 'package:yunhugram/features/live/live_record_dialog.dart';
import 'package:yunhugram/features/live/live_settings_dialog.dart';
import 'package:yunhugram/features/messages/history/page_down_button.dart';
import 'package:yunhugram/features/settings/recording_merge_dialog.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/theme/theme.dart';

class _MergeFakeClient implements CoreClient {
  final _updates = StreamController<Map<String, dynamic>>.broadcast();
  final List<(String, Map<String, dynamic>)> calls = [];

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    calls.add((type, args));
    if (type == 'callRecordInspect') {
      return {
        'manifestPath': args['manifestPath'],
        'durationMs': 125000,
        'videoTrackCount': 2,
        'audioTrackCount': 1,
        'participantCount': 3,
      };
    }
    if (type == 'callRecordMerge' || type == 'callRecordMergeStart') {
      return {
        'jobId': 'job_1',
        'state': 'completed',
        'progress': 1.0,
        'outputPath': 'D:/recordings/out.mkv',
        'format': args['format'],
        'singleTrack': args['singleTrack'],
        'rawPreserved': true,
      };
    }
    return const {};
  }

  @override
  void dispose() => _updates.close();
}

Widget _wrap(Widget child) => Directionality(
  textDirection: TextDirection.ltr,
  child: TgTheme(
    palette: TgTheme.day,
    child: MediaQuery(
      data: const MediaQueryData(size: Size(960, 720)),
      child: child,
    ),
  ),
);

void main() {
  test('Item 7: sharedAudio 与新录制文案在中英文下均已完整汉化', () {
    final zh = Strings(const Locale('zh'));
    final en = Strings(const Locale('en'));
    expect(zh('sharedAudio'), '音频');
    expect(en('sharedAudio'), 'Audio');
    expect(zh('liveCameraDevice'), isNot('liveCameraDevice'));
    expect(zh('liveRecordAutoMergeHint'), '稍后也可在应用设置-高级设置中合并录制文件');
    expect(zh('mergeCallRecording'), '合并通话录制文件');
  });

  test('Item 4: shapeLiveMicLevel 对微弱人声灵敏提升且不会溢出', () {
    expect(shapeLiveMicLevel(0.0), 0.0);
    expect(shapeLiveMicLevel(0.02), greaterThan(0.10));
    expect(shapeLiveMicLevel(0.08), greaterThan(0.28));
    expect(shapeLiveMicLevel(0.5), greaterThan(0.75));
    expect(shapeLiveMicLevel(1.5), 1.0);
  });

  testWidgets('Item 3: 视频通话设置弹窗展示摄像头选择项与麦克风电平', (tester) async {
    final fake = _MergeFakeClient();
    addTearDown(fake.dispose);
    final ctrl = LiveCallController(
      client: fake,
      chatId: 'g1',
      chatType: 2,
      initialTitle: '测试房间',
      selfId: 'u1',
      selfName: '我',
      enableLiveKit: false,
    );
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      _wrap(
        Navigator(
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (ctx, _, _) => Center(
              child: GestureDetector(
                onTap: () => showLiveSettingsDialog(
                  context: ctx,
                  controller: ctrl,
                  strings: const Strings(Locale('zh')),
                  onEndCall: () {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('live_settings_camera')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_settings_microphone')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_settings_speaker')), findsOneWidget);
  });

  testWidgets('Item 5: 录制前对话框支持自动合并开关、格式/单多轨/分辨率选项', (tester) async {
    LiveRecordConfig? captured;
    await tester.pumpWidget(
      _wrap(
        Navigator(
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (ctx, _, _) => Center(
              child: GestureDetector(
                onTap: () async {
                  captured = await showLiveRecordDialog(
                    context: ctx,
                    strings: const Strings(Locale('zh')),
                    defaultTitle: '周会',
                    pickSavePath: (_, _) async => 'D:/tmp_rec',
                  );
                },
                child: const Text('start_rec'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('start_rec'));
    await tester.pumpAndSettle();

    // 默认关闭自动合并，附带描述正确显示，展开项隐藏
    expect(find.text('稍后也可在应用设置-高级设置中合并录制文件'), findsOneWidget);
    expect(find.byKey(const ValueKey('live_record_fmt_mkv')), findsNothing);

    // 打开自动合并开关
    await tester.tap(find.byKey(const ValueKey('live_record_auto_merge_switch')));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('live_record_fmt_mkv')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_record_fmt_mp4')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_record_fmt_ts')), findsOneWidget);
    expect(find.byKey(const ValueKey('live_record_res_1080p')), findsOneWidget);

    // 选择 MKV、关闭单轨合并 -> 分辨率选择隐藏，再重新打开选 1440p
    await tester.tap(find.byKey(const ValueKey('live_record_fmt_mkv')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('live_record_single_track_switch')));
    await tester.pump();
    expect(find.byKey(const ValueKey('live_record_res_1080p')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('live_record_single_track_switch')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('live_record_res_1440p')));
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('live_record_continue_btn')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('live_record_start_btn')));
    await tester.pumpAndSettle();

    expect(captured, isNotNull);
    expect(captured!.autoMerge, isTrue);
    expect(captured!.mergeFormat, 'mkv');
    expect(captured!.mergeSingleTrack, isTrue);
    expect(captured!.mergeResolution, '1440p');
  });

  testWidgets('Item 5: 高级设置独立合并入口解析操作记录并提交合并参数', (tester) async {
    final fake = _MergeFakeClient();
    addTearDown(fake.dispose);

    await tester.pumpWidget(
      _wrap(
        Navigator(
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (ctx, _, _) => Center(
              child: GestureDetector(
                onTap: () => showRecordingMergeDialog(
                  context: ctx,
                  client: fake,
                  strings: const Strings(Locale('zh')),
                  pickManifestPath: () async => 'D:/recordings/rec_1/session.yhrec.json',
                ),
                child: const Text('open_merge'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('open_merge'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('merge_pick_manifest_btn')));
    await tester.pumpAndSettle();

    expect(find.textContaining('视频轨 2 条'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('live_record_fmt_ts')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('live_record_single_track_switch')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('merge_start_btn')));
    await tester.pumpAndSettle();

    final mergeCall = fake.calls.lastWhere((c) => c.$1 == 'callRecordMergeStart');
    expect(mergeCall.$2['format'], 'ts');
    expect(mergeCall.$2['singleTrack'], isFalse);
  });

  testWidgets('Item 8: 回到底部未读角标随数字递减平滑动画且归零隐藏', (tester) async {
    final count = ValueNotifier<int>(5);
    addTearDown(count.dispose);

    await tester.pumpWidget(
      _wrap(
        Center(
          child: ValueListenableBuilder<int>(
            valueListenable: count,
            builder: (_, unread, _) => ChatPageDownButton(
              visible: true,
              label: 'down',
              desktop: true,
              unreadCount: unread,
              onPressed: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.byKey(const ValueKey('page_down_unread_badge')), findsOneWidget);

    count.value = 3;
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(const ValueKey('page_down_unread_badge')), findsOneWidget);

    count.value = 0;
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('page_down_unread_badge')), findsNothing);
  });
}
