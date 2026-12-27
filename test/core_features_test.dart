import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/features/home/adaptive.dart';
import 'package:yunhugram/features/messages/attachment_kind.dart';
import 'package:yunhugram/features/messages/media/desktop_media_window.dart';
import 'package:yunhugram/features/messages/media/viewer_transition.dart';
import 'package:yunhugram/features/messages/video/viewer.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/controls/editable_text.dart';
import 'package:yunhugram/ui/page_route.dart';
import 'package:yunhugram/ui/theme/theme.dart';

class _InitCountProbe extends StatefulWidget {
  const _InitCountProbe({
    required this.label,
    required this.onInit,
    super.key,
  });

  final String label;
  final VoidCallback onInit;

  @override
  State<_InitCountProbe> createState() => _InitCountProbeState();
}

class _InitCountProbeState extends State<_InitCountProbe> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  Widget build(BuildContext context) => Text(widget.label);
}

Widget _testApp(Widget home) => WidgetsApp(
  color: const Color(0xFFFFFFFF),
  builder: (context, child) => TgTheme(
    palette: tgAccentPalette(Brightness.light, TgAccent.classic, desktop: true),
    child: child ?? const SizedBox.shrink(),
  ),
  onGenerateRoute: (_) => PageRouteBuilder<void>(
    pageBuilder: (_, _, _) => home,
  ),
);

void main() {
  testWidgets('桌面端点击视频立即居中显示转圈遮罩并屏蔽连点，打开后自动恢复', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    MediaViewerGuard.release(clearCooldown: true);
    var launchCount = 0;
    final completer = Completer<bool>();
    final s = Strings(const Locale('zh'));
    final media = (
      kind: ChatAttachmentKind.video,
      uri: Uri.parse('https://example.com/demo.mp4'),
      name: 'demo.mp4',
      seconds: 12,
      bytes: 1024,
      aspect: 16 / 9,
    );

    await tester.pumpWidget(
      _testApp(
        Builder(
          builder: (context) => Center(
            child: GestureDetector(
              key: const ValueKey('open-video-btn'),
              behavior: HitTestBehavior.opaque,
              onTap: () => openChatVideo(
                context,
                s,
                media,
                launchNativeOverride: () {
                  launchCount++;
                  return completer.future;
                },
              ),
              child: const SizedBox(width: 120, height: 48),
            ),
          ),
        ),
      ),
    );

    // 首次点击后立即显示居中加载转圈，并拦截连续多次点击
    await tester.tap(find.byKey(const ValueKey('open-video-btn')));
    await tester.pump();
    expect(find.byKey(const ValueKey('desktop-video-launch-spinner')), findsOneWidget);
    expect(launchCount, 1);

    // 在视频查看器打开前再次快速连点不应重复触发
    await tester.tap(find.byKey(const ValueKey('open-video-btn')), warnIfMissed: false);
    await tester.tap(find.byKey(const ValueKey('open-video-btn')), warnIfMissed: false);
    await tester.pump();
    expect(launchCount, 1);

    // 视频查看器打开完成后，遮罩自动移除恢复交互
    completer.complete(true);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('desktop-video-launch-spinner')), findsNothing);
    MediaViewerGuard.release(clearCooldown: true);
  });

  test('DesktopMediaWindowPayload 序列化保留 readySignalPath', () {
    final payload = DesktopMediaWindowPayload(
      media: (
        kind: ChatAttachmentKind.video,
        uri: Uri.parse('https://example.com/v.mp4'),
        name: 'v.mp4',
        seconds: 5,
        bytes: 2048,
        aspect: 1.5,
      ),
      localeCode: 'zh',
      isVideo: true,
      readySignalPath: '/tmp/yh_media_1.ready',
    );
    final decoded = DesktopMediaWindowPayload.fromJson(payload.toJson());
    expect(decoded, isNotNull);
    expect(decoded!.isVideo, isTrue);
    expect(decoded.readySignalPath, '/tmp/yh_media_1.ready');
  });

  testWidgets('TgEditableText 支持鼠标拖动选择文字', (tester) async {
    final controller = TextEditingController(text: 'Hello Yunhugram');
    final focusNode = FocusNode();
    addTearDown(() {
      controller.dispose();
      focusNode.dispose();
    });

    await tester.pumpWidget(
      _testApp(
        Center(
          child: SizedBox(
            width: 300,
            child: TgEditableText(
              controller: controller,
              focusNode: focusNode,
              style: const TextStyle(fontSize: 16, color: Color(0xFF000000)),
              cursorColor: const Color(0xFF3390EC),
              backgroundCursorColor: const Color(0xFFCCCCCC),
            ),
          ),
        ),
      ),
    );

    final box = tester.getRect(find.byType(TgEditableText));
    final gesture = await tester.startGesture(
      Offset(box.left + 2, box.center.dy),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await gesture.moveTo(Offset(box.left + 120, box.center.dy));
    await tester.pump();
    await gesture.up();
    await tester.pump();

    expect(controller.selection.isCollapsed, isFalse);
    expect(controller.selection.textInside(controller.text).isNotEmpty, isTrue);
  });

  test('夜间主题使用 AMOLED 纯黑背景，深色主题保持蓝灰背景', () {
    final night = tgAccentPalette(
      Brightness.dark,
      TgAccent.classic,
      style: TgThemeStyle.night,
    );
    final tinted = tgAccentPalette(
      Brightness.dark,
      TgAccent.classic,
      style: TgThemeStyle.tinted,
    );
    expect(night.isAmoledNight, isTrue);
    expect(night.surface, const Color(0xff000000));
    expect(night.groupedSurface, const Color(0xff000000));
    expect(night.bar.surface, const Color(0xff000000));
    expect(night.desktopHeader.surface, const Color(0xff000000));
    expect(night.desktopComposer.surface, const Color(0xff000000));
    expect(tinted.isAmoledNight, isFalse);
    expect(tinted.surface, const Color(0xff17212b));
  });

  testWidgets('移动端 pushTgPage 支持 Android 预见性返回手势（取消与提交）', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    late BuildContext rootCtx;
    await tester.pumpWidget(
      _testApp(
        Builder(
          builder: (ctx) {
            rootCtx = ctx;
            return const Text('root-page');
          },
        ),
      ),
    );

    var detailInitCount = 0;
    unawaited(
      pushTgPage<void>(
        rootCtx,
        (_) => _InitCountProbe(
          label: 'detail-page',
          onInit: () => detailInitCount++,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('detail-page'), findsOneWidget);
    expect(detailInitCount, 1);

    // 模拟预见性返回起手 -> 拖拽 -> 取消回弹（页面状态不得重建）
    final messenger = tester.binding.defaultBinaryMessenger;
    const codec = StandardMethodCodec();
    await messenger.handlePlatformMessage(
      'flutter/backgesture',
      codec.encodeMethodCall(
        const MethodCall('startBackGesture', <String, Object?>{
          'touchOffset': <double>[12.0, 400.0],
          'progress': 0.0,
          'swipeEdge': 0,
        }),
      ),
      (_) {},
    );
    await tester.pump();
    await messenger.handlePlatformMessage(
      'flutter/backgesture',
      codec.encodeMethodCall(
        const MethodCall('updateBackGestureProgress', <String, Object?>{
          'touchOffset': <double>[80.0, 400.0],
          'progress': 0.5,
          'swipeEdge': 0,
        }),
      ),
      (_) {},
    );
    await tester.pump();
    expect(detailInitCount, 1);
    await messenger.handlePlatformMessage(
      'flutter/backgesture',
      codec.encodeMethodCall(const MethodCall('cancelBackGesture')),
      (_) {},
    );
    // 取消回弹尚未结束时再次起手拖拽（含 NaN 触摸坐标保护），应能打断回弹并直接提交返回。
    await tester.pump(const Duration(milliseconds: 50));
    await messenger.handlePlatformMessage(
      'flutter/backgesture',
      codec.encodeMethodCall(
        const MethodCall('startBackGesture', <String, Object?>{
          'touchOffset': <double>[double.nan, double.nan],
          'progress': 0.0,
          'swipeEdge': 0,
        }),
      ),
      (_) {},
    );
    await tester.pump();
    await messenger.handlePlatformMessage(
      'flutter/backgesture',
      codec.encodeMethodCall(
        const MethodCall('updateBackGestureProgress', <String, Object?>{
          'touchOffset': <double>[140.0, 400.0],
          'progress': 0.7,
          'swipeEdge': 0,
        }),
      ),
      (_) {},
    );
    await tester.pump();
    expect(detailInitCount, 1);
    expect(
      tester
          .widgetList<Transform>(find.byType(Transform))
          .any((t) => t.transform.storage[0] < 0.95),
      isTrue,
    );
    await messenger.handlePlatformMessage(
      'flutter/backgesture',
      codec.encodeMethodCall(const MethodCall('commitBackGesture')),
      (_) {},
    );
    await tester.pumpAndSettle();
    expect(find.text('detail-page'), findsNothing);
    expect(find.text('root-page'), findsOneWidget);
    expect(detailInitCount, 1);
  });

  testWidgets(
    '移动端单栏会话页完整支持 Android 预见性返回（lazyStart、DPR 换算、收起键盘、子页优先与不重载）',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final frameworkBackStates = <bool>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemNavigator.setFrameworkHandlesBack') {
            frameworkBackStates.add(call.arguments as bool);
          }
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        );
      });

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);

      var selected = false;
      var chatInitCount = 0;
      late StateSetter rebuild;
      late BuildContext detailCtx;
      final inputFocus = FocusNode();
      addTearDown(inputFocus.dispose);

      await tester.pumpWidget(
        _testApp(
          StatefulBuilder(
            builder: (ctx, setState) {
              rebuild = setState;
              return HomeAdaptive(
                left: const Text('chat-list'),
                placeholder: const SizedBox.shrink(),
                selected: selected,
                searching: false,
                onBack: () => setState(() => selected = false),
                details: (_) => Builder(
                  builder: (dCtx) {
                    detailCtx = dCtx;
                    return Focus(
                      focusNode: inputFocus,
                      child: _InitCountProbe(
                        key: const ValueKey('chat_probe'),
                        label: 'chat-detail',
                        onInit: () => chatInitCount++,
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. 打开聊天后必须通知 Android 框架接管返回，才能在 Android 16 触发预见性返回。
      rebuild(() => selected = true);
      await tester.pumpAndSettle();
      expect(frameworkBackStates, isNotEmpty);
      expect(frameworkBackStates.last, isTrue);
      expect(chatInitCount, 1);

      final messenger = tester.binding.defaultBinaryMessenger;
      const codec = StandardMethodCodec();
      Future<void> sendGesture(String method, [Map<String, Object?>? args]) =>
          messenger.handlePlatformMessage(
            'flutter/backgesture',
            codec.encodeMethodCall(MethodCall(method, args)),
            (_) {},
          );

      // 2. 子页压栈时由顶层 pushTgPage 优先消费，弹出后仍保持 frameworkHandlesBack == true 且不重载会话。
      unawaited(pushTgPage<void>(detailCtx, (_) => const Text('chat-info')));
      await tester.pumpAndSettle();
      await sendGesture('startBackGesture', <String, Object?>{
        'touchOffset': <double>[0.0, 0.0],
        'progress': 0.0,
        'swipeEdge': 0,
      });
      await tester.pump();
      await sendGesture('updateBackGestureProgress', <String, Object?>{
        'touchOffset': <double>[180.0, 1200.0],
        'progress': 0.6,
        'swipeEdge': 0,
      });
      await tester.pump();
      await sendGesture('commitBackGesture');
      await tester.pumpAndSettle();
      expect(find.text('chat-info'), findsNothing);
      expect(find.text('chat-detail'), findsOneWidget);
      expect(selected, isTrue);
      expect(chatInitCount, 1);
      expect(frameworkBackStates.last, isTrue);

      // 3. 兼容 Offset.zero 起手与 0.015 lazyStart 阈值；越过阈值后自动失焦收起键盘、正确换算 DPR 并支持取消。
      inputFocus.requestFocus();
      await tester.pump();
      expect(inputFocus.hasFocus, isTrue);

      await sendGesture('startBackGesture', <String, Object?>{
        'touchOffset': <double>[0.0, 0.0],
        'progress': 0.0,
        'swipeEdge': 0,
      });
      await tester.pump();
      await sendGesture('updateBackGestureProgress', <String, Object?>{
        'touchOffset': <double>[20.0, 1200.0],
        'progress': 0.01,
        'swipeEdge': 0,
      });
      await tester.pump();
      // 未超过 lazyStart (0.015) 时尚未进入拖拽态，不提前缩放也不失焦。
      expect(inputFocus.hasFocus, isTrue);
      expect(
        tester
            .widgetList<Transform>(find.byType(Transform))
            .any((t) => t.transform.storage[0] < 0.99),
        isFalse,
      );

      await sendGesture('updateBackGestureProgress', <String, Object?>{
        'touchOffset': <double>[180.0, 1200.0],
        'progress': 0.5,
        'swipeEdge': 0,
      });
      await tester.pump();
      expect(inputFocus.hasFocus, isFalse);
      expect(chatInitCount, 1);
      final scaled = tester
          .widgetList<Transform>(find.byType(Transform))
          .where((t) => t.transform.storage[0] < 0.95);
      expect(scaled, isNotEmpty);
      // 1200px / 3.0 DPR = 400dp，对应 800dp 屏高的中点（alignY == 0.0）。
      expect((scaled.first.alignment as Alignment).y.abs(), lessThan(0.1));

      await sendGesture('cancelBackGesture');
      await tester.pumpAndSettle();
      expect(selected, isTrue);
      expect(chatInitCount, 1);

      // 4. 拖拽提交后返回会话列表、全程不重载会话，并交还系统返回。
      await sendGesture('startBackGesture', <String, Object?>{
        'touchOffset': <double>[12.0, 1200.0],
        'progress': 0.0,
        'swipeEdge': 0,
      });
      await tester.pump();
      await sendGesture('updateBackGestureProgress', <String, Object?>{
        'touchOffset': <double>[240.0, 1200.0],
        'progress': 0.7,
        'swipeEdge': 0,
      });
      await tester.pump();
      await sendGesture('commitBackGesture');
      await tester.pumpAndSettle();
      expect(selected, isFalse);
      expect(find.text('chat-detail'), findsNothing);
      expect(chatInitCount, 1);
      expect(frameworkBackStates.last, isFalse);

      // 5. 实体/三键返回（touchOffset 为 null 且无进度直接 commit）仍正常退出聊天。
      rebuild(() => selected = true);
      await tester.pumpAndSettle();
      await sendGesture('startBackGesture', <String, Object?>{
        'touchOffset': null,
        'progress': 0.0,
        'swipeEdge': 0,
      });
      await sendGesture('commitBackGesture');
      await tester.pumpAndSettle();
      expect(selected, isFalse);
      expect(frameworkBackStates.last, isFalse);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );

  testWidgets(
    '媒体查看器退出后保持原有软键盘状态（收起时不误弹，打开时恢复弹出）',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);

      final textInputMethods = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.textInput,
        (call) async {
          textInputMethods.add(call.method);
          return null;
        },
      );
      addTearDown(() {
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.textInput,
          null,
        );
      });

      final controller = TextEditingController();
      final focusNode = FocusNode();
      addTearDown(() {
        controller.dispose();
        focusNode.dispose();
      });

      late BuildContext pageCtx;
      await tester.pumpWidget(
        _testApp(
          Builder(
            builder: (ctx) {
              pageCtx = ctx;
              return TgEditableText(
                controller: controller,
                focusNode: focusNode,
                style: const TextStyle(fontSize: 16, color: Color(0xFF000000)),
                cursorColor: const Color(0xFF3390EC),
                backgroundCursorColor: const Color(0xFF999999),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 场景 1：Android 用户收起了软键盘（viewInsets.bottom == 0），但输入框 FocusNode 仍残留焦点。
      // 打开并退出媒体查看器后不应重新获得焦点或触发 TextInput.show。
      focusNode.requestFocus();
      await tester.pump();
      expect(focusNode.hasFocus, isTrue);
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pump();
      textInputMethods.clear();

      final viewerFuture1 = pushMediaViewer<void>(
        pageCtx,
        builder: (_) => const Text('media-viewer-1'),
      );
      await tester.pumpAndSettle();
      expect(find.text('media-viewer-1'), findsOneWidget);
      Navigator.of(pageCtx, rootNavigator: true).pop();
      await tester.pumpAndSettle();
      await viewerFuture1;

      expect(focusNode.hasFocus, isFalse);
      expect(textInputMethods.contains('TextInput.show'), isFalse);

      // 场景 2：点击查看媒体前软键盘处于打开状态（viewInsets.bottom > 0）。
      // 浏览期间释放焦点收起键盘，退出查看器后自动恢复焦点并再次触发 TextInput.show。
      focusNode.requestFocus();
      await tester.pump();
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      await tester.pump();
      textInputMethods.clear();

      final viewerFuture2 = pushMediaViewer<void>(
        pageCtx,
        builder: (_) => const Text('media-viewer-2'),
      );
      await tester.pumpAndSettle();
      expect(find.text('media-viewer-2'), findsOneWidget);
      expect(focusNode.hasFocus, isFalse);
      Navigator.of(pageCtx, rootNavigator: true).pop();
      await tester.pumpAndSettle();
      await viewerFuture2;

      expect(focusNode.hasFocus, isTrue);
      expect(textInputMethods.contains('TextInput.show'), isTrue);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
