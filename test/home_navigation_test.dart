import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/features/home/navigation.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/button.dart';

void main() {
  Future<void> show(
    WidgetTester tester,
    ValueNotifier<int> index, {
    bool reduce = false,
  }) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: MediaQueryData(
          disableAnimations: reduce,
          platformBrightness:
              tester.binding.platformDispatcher.platformBrightness,
        ),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: SizedBox(
            width: 360,
            child: ValueListenableBuilder<int>(
              valueListenable: index,
              builder: (_, value, _) => HomeNavigation(
                index: value,
                onChanged: (value) => index.value = value,
                strings: const Strings(Locale('zh')),
                profile: const SizedBox.square(dimension: 22),
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Finder button(String key) => find.byKey(ValueKey('nav_$key'));
  Finder selection(String key) => find.descendant(
    of: button(key),
    matching: find.byKey(const ValueKey('tab_selection')),
  );

  void Function(Canvas) paintSelection(WidgetTester tester, String key) {
    final render = tester.renderObject<RenderCustomPaint>(selection(key));
    return (canvas) => render.painter!.paint(canvas, render.size);
  }

  testWidgets('切换时两端各自绘制选中背景，中间入口不绘制', (tester) async {
    final index = ValueNotifier(0);
    addTearDown(index.dispose);
    await show(tester, index);
    final before = tester.getRect(button('chats'));
    expect(tester.layers.whereType<BackdropFilterLayer>(), hasLength(1));
    await tester.tap(button('profile'));
    await tester.pump();
    final caption = find.text('个人资料');
    final beforeFrame = tester.widget<Text>(caption);
    await tester.pump(const Duration(milliseconds: 160));
    expect(tester.widget<Text>(caption), same(beforeFrame));
    expect(index.value, 4);
    expect(tester.getRect(button('chats')), before);
    expect(paintSelection(tester, 'chats'), paints..rrect());
    expect(paintSelection(tester, 'profile'), paints..rrect());
    expect(paintSelection(tester, 'contacts'), paintsNothing);
    await tester.pumpAndSettle();
    expect(paintSelection(tester, 'chats'), paintsNothing);
    expect(paintSelection(tester, 'profile'), paints..rrect());
  });

  testWidgets('关闭动画时直接切换选中状态和纯色底面', (tester) async {
    final index = ValueNotifier(0);
    addTearDown(index.dispose);
    final platform = tester.binding.platformDispatcher;
    platform.platformBrightnessTestValue = Brightness.dark;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    await show(tester, index, reduce: true);
    await tester.tap(button('profile'));
    await tester.pump();
    expect(tester.layers.whereType<BackdropFilterLayer>(), isEmpty);
    expect(find.byType(TgButton), findsNWidgets(5));
    expect(paintSelection(tester, 'chats'), paintsNothing);
    expect(
      paintSelection(tester, 'profile'),
      paints..rrect(color: const Color(0xff229af0).withValues(alpha: .09)),
    );
  });
}
