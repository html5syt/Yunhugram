import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/ui/controls/list_cell.dart';

void main() {
  testWidgets(
    '桌面对话行按普通、悬停和活动三种状态绘制',
    (tester) async {
      final key = GlobalKey();
      Future<void> mount({
        bool selected = false,
        Brightness brightness = Brightness.light,
        bool muted = true,
        DesktopDialogKind kind = DesktopDialogKind.person,
      }) => tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: MediaQueryData(size: const Size(1000, 700), platformBrightness: brightness),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 320,
                child: RepaintBoundary(
                  key: key,
                  child: TgListCell(
                    id: '1:42',
                    title: 'Alice',
                    subtitle: 'Hello',
                    time: '09:15',
                    unread: 8,
                    selected: selected,
                    muted: muted,
                    mentioned: true,
                    desktopKind: kind,
                    onTap: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await mount();
      final row = find.byType(TgListCell);
      expect(tester.getSize(row), const Size(320, 62));
      expect(
        find.descendant(of: row, matching: find.byType(Widget)),
        findsNothing,
      );
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(key),
      );
      Future<void> expectColors(
        int background,
        int badge, {
        int mentionInk = 0xff40a7e3,
      }) async {
        final (colors, mention) = (await tester.runAsync(
          () => _sample(boundary),
        ))!;
        expect(colors, [background, badge, background]);
        expect(mention, contains(mentionInk));
      }

      await expectColors(0xffffffff, 0xffbbbbbb);
      final pointer = await tester.createGesture(
        kind: ui.PointerDeviceKind.mouse,
      );
      await pointer.addPointer(location: const Offset(500, 1));
      await pointer.moveTo(const Offset(200, 10));
      expect(tester.renderObject<RenderBox>(row).debugNeedsLayout, isFalse);
      await tester.pump();
      await expectColors(0xfff1f1f1, 0xffbbbbbb);

      await mount(selected: true);
      await expectColors(0xff419fd9, 0xffc6e1f7, mentionInk: 0xffffffff);
      await mount(selected: true, muted: false);
      await expectColors(0xff419fd9, 0xffffffff, mentionInk: 0xffffffff);

      await mount(muted: false);
      await expectColors(0xfff1f1f1, 0xff40a7e3);
      await pointer.moveTo(const Offset(500, 1));
      await tester.pump();
      await expectColors(0xffffffff, 0xff40a7e3);
      await mount(brightness: Brightness.dark);
      await expectColors(0xff17212b, 0xff3e546a, mentionInk: 0xff6ab3f3);
      await pointer.moveTo(const Offset(200, 10));
      await tester.pump();
      await expectColors(0xff202b36, 0xff4d5762, mentionInk: 0xff6ab3f3);
      await mount(brightness: Brightness.dark, selected: true);
      await expectColors(0xff2b5278, 0xff7aa3ca, mentionInk: 0xffffffff);
      await pointer.removePointer();

      for (final (kind, asset) in [
        (DesktopDialogKind.group, 'dialogs_chat'),
        (DesktopDialogKind.bot, 'dialogs_bot'),
      ]) {
        await tester.runAsync(
          () => precacheImage(
            AssetImage('assets/telegram/$asset.png'),
            tester.element(row),
          ),
        );
        await mount(kind: kind);
        await tester.pumpAndSettle();
        final colors = (await tester.runAsync(
          () => _withPixels(
            boundary,
            (pixel) => [
              for (var y = 13; y < 24; y++)
                for (var x = 69; x < 85; x++) pixel(x, y),
            ],
          ),
        ))!;
        // 图标有不透明笔画和透明空隙，不应把原始灰度图画成纯色矩形。
        expect(colors, contains(0xff222222));
        expect(
          colors.where((value) => value == 0xffffffff).length,
          greaterThan(60),
        );
      }
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );
}

Future<(List<int>, List<int>)> _sample(RenderRepaintBoundary boundary) =>
    _withPixels(
      boundary,
      (pixel) => (
        // 空白区、计数徽标的实色区、提及图标外的透明边。
        [pixel(305, 3), pixel(307, 44), pixel(267, 35)],
        [
          for (var y = 35; y < 52; y++)
            for (var x = 265; x < 283; x++) pixel(x, y),
        ],
      ),
    );

Future<T> _withPixels<T>(
  RenderRepaintBoundary boundary,
  T Function(int Function(int, int)) read,
) async {
  final image = boundary.toImageSync(pixelRatio: 1);
  try {
    final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    int pixel(int x, int y) {
      final rgb = rgba.getUint32((y * image.width + x) * 4);
      return (rgb >>> 8) | 0xff000000;
    }

    return read(pixel);
  } finally {
    image.dispose();
  }
}
