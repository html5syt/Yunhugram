import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/features/messages/media/viewer_chrome.dart';
import 'package:yunhugram/features/messages/media/viewer_transition.dart';
import 'package:yunhugram/l10n/strings.dart';

void main() {
  testWidgets(
    '展开与收回各取当前缩略图，保留查看器状态',
    (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawColor(const Color(0xffff0000), BlendMode.src);
      final picture = recorder.endRecording();
      final image = picture.toImageSync(40, 20);
      picture.dispose();
      addTearDown(image.dispose);

      final visibility = <(int, bool)>[];
      var current = 0;
      var finished = false;
      final navigator = GlobalKey<NavigatorState>();
      const preview = Key('preview');
      const launch = Key('launch');
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xffffffff),
          navigatorKey: navigator,
          pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
            settings: settings,
            pageBuilder: (context, _, _) => builder(context),
          ),
          home: Builder(
            builder: (context) => GestureDetector(
              key: launch,
              behavior: HitTestBehavior.opaque,
              onTap: () async {
                finished = false;
                await pushMediaViewer<void>(
                  context,
                  origin: () {
                    final index = current;
                    if (index > 1) return null;
                    final box = context.findRenderObject()! as RenderBox;
                    return mediaTransitionOrigin(
                      box,
                      Rect.fromLTWH(30.0 + index * 90, 30, 80, 80),
                      image,
                      setHidden: (hidden) => visibility.add((index, hidden)),
                    );
                  },
                  builder: (_) => ChatMediaViewer(
                    strings: const Strings(Locale('zh')),
                    child: StatefulBuilder(
                      key: preview,
                      builder: (_, _) => const SizedBox.expand(),
                    ),
                  ),
                );
                finished = true;
              },
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(launch));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      expect(visibility, [(0, true)]);
      final state = tester.state(find.byKey(preview));
      await tester.pumpAndSettle();
      expect(tester.state(find.byKey(preview)), same(state));
      expect(visibility, [(0, true), (0, false)]);

      current = 1;
      navigator.currentState!.pop();
      await tester.pump();
      expect(visibility.last, (1, true));
      expect(tester.state(find.byKey(preview)), same(state));
      expect(finished, isFalse);
      await tester.pumpAndSettle();
      expect(visibility.last, (1, false));
      expect(finished, isTrue);

      current = 2;
      await tester.tap(find.byKey(launch));
      await tester.pumpAndSettle();
      navigator.currentState!.pop();
      await tester.pumpAndSettle();
      expect(finished, isTrue);
      expect(visibility, [(0, true), (0, false), (1, true), (1, false)]);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );
}
