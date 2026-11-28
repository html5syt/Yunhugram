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
}
