import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/controller.dart';
import 'package:yunhugram/features/messages/history.dart';
import 'package:yunhugram/l10n/strings.dart';

class _PagedHistory implements CoreClient {
  @override
  Stream<Map<String, dynamic>> get updates => const Stream.empty();

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async => switch (args['before']) {
    null => {
      'list': [_message(3, 2)],
      'hasMore': true,
    },
    '3' => {
      'list': [_message(2, 2)],
      'hasMore': true,
    },
    _ => {
      'list': [_message(1, 1)],
      'hasMore': false,
    },
  };

  @override
  void dispose() {}
}

class _LongHistory implements CoreClient {
  @override
  Stream<Map<String, dynamic>> get updates => const Stream.empty();

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async => {
    'list': [for (var id = 36; id > 0; id--) _message(id, id > 18 ? 21 : 2)],
    'hasMore': false,
  };

  @override
  void dispose() {}
}

Map<String, dynamic> _message(int id, int day) => {
  'msgId': '$id',
  'msgSeq': id,
  'sendTimestampMs': DateTime(2020, 1, day, 10, id).millisecondsSinceEpoch,
  'recallTimestamp': 0,
  'contentType': 1,
  'content': {'text': '消息 $id'},
};

void main() {
  testWidgets('同日翻页不重复显示日期，跨日日期位于当天消息上方', (tester) async {
    final model = MessageController(
      _PagedHistory(),
      Peer.fromJson({'chatId': 'a', 'chatType': 1, 'name': '好友'}),
      1,
    );
    addTearDown(model.dispose);
    final semantics = tester.ensureSemantics();
    await model.load();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: MessageHistory(
            model: model,
            strings: const Strings(Locale('zh')),
            group: false,
          ),
        ),
      ),
    );
    final newest = find.byKey(const ValueKey('3'));
    final sameDay = find.bySemanticsLabel('2020年1月2日');
    final earlierDay = find.bySemanticsLabel('2020年1月1日');
    final position = tester.getBottomLeft(newest);
    final renderObject = tester.renderObject(newest);
    expect(sameDay, findsOneWidget);

    final dateRenderObject = tester.renderObject(sameDay);
    await model.load(older: true);
    await tester.pump();
    expect(sameDay, findsOneWidget);
    expect(tester.renderObject(sameDay), same(dateRenderObject));
    expect(
      tester.getTopLeft(sameDay).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('2'))).dy),
    );

    await model.load(older: true);
    await tester.pump();
    expect(
      tester.getTopLeft(earlierDay).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('1'))).dy),
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('1'))).dy,
      lessThan(tester.getTopLeft(sameDay).dy),
    );
    expect(tester.getBottomLeft(newest), position);
    expect(tester.renderObject(newest), same(renderObject));
    semantics.dispose();
  });

  testWidgets('浮动日期随历史滚动显示，停滚半秒后淡出', (tester) async {
    final model = MessageController(
      _LongHistory(),
      Peer.fromJson({'chatId': 'a', 'chatType': 1, 'name': '好友'}),
      1,
    );
    addTearDown(model.dispose);
    await model.load();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 320,
              height: 240,
              child: MessageHistory(
                model: model,
                strings: const Strings(Locale('zh')),
                group: false,
              ),
            ),
          ),
        ),
      ),
    );
    final scrollable = find.byType(Scrollable);
    final sliver = tester
        .renderObject<RenderViewport>(find.byType(Viewport))
        .firstChild!;
    final pill = paints..rrect(color: const Color(0x2d000000));
    expect(sliver, isNot(pill));

    final row = find.byKey(const ValueKey('35'));
    final originalRow = tester.widget(row);
    tester.state<ScrollableState>(scrollable).position.jumpTo(36);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(sliver, pill);
    expect(tester.widget(row), same(originalRow));
    await tester.pump(const Duration(milliseconds: 349));
    expect(sliver, pill);
    await tester.pump(const Duration(milliseconds: 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(sliver, isNot(pill));

    // 把跨日分隔行滚到顶边附近，先检查推挤，再检查半截日期行交接。
    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(tester.getSize(row).height * 14);
    await tester.pump();
    final dateRow = find.byKey(const ValueKey(20200121));
    final atTop = position.pixels - tester.getTopLeft(dateRow).dy;
    position.jumpTo(atTop + 14);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(sliver, _pillAt(14 - tester.getSize(dateRow).height));

    position.jumpTo(atTop - 4);
    await tester.pump();
    expect(sliver, _pillAt(0));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    expect(sliver, _pillAt(0));
  });
}

PaintPattern _pillAt(double y) => paints
  ..something(
    (method, arguments) =>
        method == #drawRRect &&
        ((arguments[0] as RRect).top - y).abs() < 0.01 &&
        (arguments[1] as Paint).color.toARGB32() == 0x2d000000,
  );
