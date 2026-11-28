import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/features/messages/bubble.dart';
import 'package:yunhugram/features/messages/message.dart';
import 'package:yunhugram/features/messages/wallpaper.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/list_cell.dart';

Widget _frame(Widget child, {double scale = 1}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: Align(alignment: Alignment.topLeft, child: child),
  ),
);

ChatMessage _message(String sender, String text, DateTime at) =>
    parseChatMessage({
      'msgId': 'm',
      'msgSeq': 1,
      'sendTimestampMs': at.millisecondsSinceEpoch,
      'sender': {'chatId': sender, 'name': '测试'},
      'direction': 'left',
      'contentType': 1,
      'content': {'text': text},
      'recallTimestamp': 0,
    });

void main() {
  testWidgets('壁纸换色在半秒后停止，并遵守系统的关闭动画设置', (tester) async {
    final updates = ValueNotifier(0);
    addTearDown(updates.dispose);
    Future<void> mount({required bool disableAnimations}) => tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: ChatWallpaper(updates: updates, child: const SizedBox.shrink()),
      ),
    );

    await mount(disableAnimations: false);
    updates.value++;
    expect(tester.binding.transientCallbackCount, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 499));
    updates.value++;
    await tester.pump(const Duration(milliseconds: 2));
    expect(tester.binding.transientCallbackCount, 0);

    await mount(disableAnimations: true);
    updates.value++;
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('叶子对话行保留点击、长按、读屏语义和 Android 行高', (tester) async {
    final semantics = tester.ensureSemantics();
    var taps = 0, holds = 0;
    await tester.pumpWidget(
      _frame(
        SizedBox(
          width: 320,
          child: TgListCell(
            id: '42',
            title: 'Alice',
            subtitle: 'Hello',
            unread: 2,
            onTap: () => taps++,
            onLongPress: () => holds++,
          ),
        ),
      ),
    );
    final row = find.byType(TgListCell);
    expect(tester.getSize(row).height, 70);
    final data = tester.getSemantics(row).getSemanticsData();
    expect(data.label, 'Alice, Hello, 2');
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(data.hasAction(SemanticsAction.longPress), isTrue);
    await tester.tap(row);
    await tester.longPress(row);
    expect((taps, holds), (1, 1));
    semantics.dispose();
  });

  testWidgets('窄栏下时间另起一行；试测不会污染实际气泡布局', (tester) async {
    final data = _message('42', 'Hello world', DateTime(2026, 1, 1, 12));
    final bubble = MessageBubble(
      data: data,
      strings: const Strings(Locale('en')),
      group: false,
      joinAbove: false,
      joinBelow: false,
    );
    await tester.pumpWidget(_frame(SizedBox(width: 360, child: bubble)));
    final finder = find.byWidget(bubble);
    final wide = tester.getSize(finder).height;
    final box = tester.renderObject<RenderBox>(finder);
    final narrow = box.getDryLayout(const BoxConstraints.tightFor(width: 130));
    expect(narrow.height, greaterThan(wide));
    box.markNeedsPaint();
    await tester.pump();
    expect(tester.getSize(finder).height, wide);
    await tester.pumpWidget(
      _frame(SizedBox(width: 130, child: bubble), scale: 1.6),
    );
    expect(tester.getSize(finder).height, greaterThan(narrow.height));
    expect(tester.takeException(), isNull);
  });

  test('群聊只连接同一发送者的同日邻居', () {
    final first = _message('42', 'a', DateTime(2026, 1, 1, 23, 58));
    final second = _message('42', 'b', DateTime(2026, 1, 1, 23, 59));
    final third = _message('12', 'c', DateTime(2026, 1, 1, 23, 59));
    final fourth = _message('42', 'd', DateTime(2026, 1, 2, 0, 1));
    expect(joinsMessage(first, second, group: true), isTrue);
    expect(joinsMessage(first, third, group: true), isFalse);
    expect(joinsMessage(first, fourth, group: true), isFalse);
  });
}
