import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/controller.dart';

class _HistoryClient implements CoreClient {
  final requests = <String?>[];
  final older = Completer<Map<String, dynamic>>();

  @override
  Stream<Map<String, dynamic>> get updates => const Stream.empty();

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    final cursor = args['before'] as String?;
    requests.add(cursor);
    if (cursor != null) return older.future;
    return _page(requests.length == 1 ? 2 : 3, more: true);
  }

  @override
  void dispose() {}
}

Map<String, dynamic> _page(int id, {required bool more}) => {
  'list': [
    <String, dynamic>{
      'msgId': '$id',
      'msgSeq': id,
      'sendTimestampMs': id * 1000,
      'recallTimestamp': 0,
      'contentType': 1,
    },
  ],
  'hasMore': more,
};

void main() {
  test('历史翻页期间的两次刷新合并一次，保留历史末尾标记', () async {
    final client = _HistoryClient();
    final model = MessageController(
      client,
      Peer.fromJson({'chatId': 'a', 'chatType': 1, 'name': '好友'}),
      1,
    );
    addTearDown(model.dispose);
    await model.load();
    final older = model.load(older: true);
    final latest = model.load();
    final repeated = model.load();
    client.older.complete(_page(1, more: false));
    await Future.wait([older, latest, repeated]);
    expect(client.requests, [null, '2', null]);
    expect(model.messages.map((message) => message.id), ['3', '2', '1']);
    expect(model.hasMore, isFalse);
  });
}
