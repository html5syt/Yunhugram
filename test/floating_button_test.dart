import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/ui/controls/floating_button.dart';

void main() {
  testWidgets('键盘可激活按钮，进度隐藏后不再请求绘制', (tester) async {
    var presses = 0;
    final loading = ValueNotifier(false);
    addTearDown(loading.dispose);
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        onGenerateRoute: (_) => PageRouteBuilder<void>(
          pageBuilder: (context, _, _) => Center(
            child: ValueListenableBuilder(
              valueListenable: loading,
              builder: (context, value, _) => TgFloatingButton(
                glyph: paintTgLoginArrow,
                label: '继续',
                loading: value,
                onPressed: () => presses++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(presses, 1);
    final button = find.byType(TgFloatingButton);
    loading.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(button, paints..arc(strokeWidth: 2));
    expect(tester.binding.hasScheduledFrame, isTrue);
    loading.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump();
    expect(button, isNot(paints..arc()));
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
