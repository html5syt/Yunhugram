import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/controller.dart';
import 'package:yunhugram/features/messages/message.dart';
import 'package:yunhugram/features/messages/attachment_kind.dart';

class _HistoryClient implements CoreClient {
  final requests = <String?>[];
  final media = <Map<String, dynamic>>[];
  bool failSecondMedia = false;
  final older = Completer<Map<String, dynamic>>();
  final latest = <Map<String, dynamic>>[];
  int latestIndex = 0;

  @override
  Stream<Map<String, dynamic>> get updates => const Stream.empty();

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    if (type == 'sendChatAttachment') {
      media.add(args);
      if (failSecondMedia && media.length == 2) {
        throw const ClientError('upload', '上传失败');
      }
      return {};
    }
    final cursor = args['before'] as String?;
    requests.add(cursor);
    if (cursor != null) return older.future;
    if (latest.isNotEmpty) return latest[latestIndex++];
    return _page(requests.length == 1 ? 2 : 3, more: true);
  }

  @override
  void dispose() {}
}

Map<String, dynamic> _page(
  int id, {
  required bool more,
  bool outgoing = false,
}) => {
  'list': [
    <String, dynamic>{
      'msgId': '$id',
      'msgSeq': id,
      'sendTimestampMs': id * 1000,
      'recallTimestamp': 0,
      'contentType': 1,
      'direction': outgoing ? 'right' : 'left',
    },
  ],
  'hasMore': more,
};

void main() {
  test('相册按选择顺序发送，部分失败时刷新已发送的消息', () async {
    final client = _HistoryClient()..failSecondMedia = true;
    final model = MessageController(
      client,
      Peer.fromJson({'chatId': 'a', 'chatType': 1, 'name': '好友'}),
      7,
    );
    addTearDown(model.dispose);
    await expectLater(
      model.sendAttachments(const [
        (kind: ChatAttachmentKind.video, path: 'a.mp4', duration: 6),
        (kind: ChatAttachmentKind.image, path: 'b.jpg', duration: null),
        (kind: ChatAttachmentKind.image, path: 'c.jpg', duration: null),
      ]),
      throwsA(isA<ClientError>()),
    );
    expect(client.media.map((item) => item['path']), ['a.mp4', 'b.jpg']);
    expect(client.media.first['duration'], 6);
    expect(client.media.last['generation'], 7);
    expect(client.requests, [null]);
    expect(model.sending.value, false);
  });

  test('语音时长按秒读取，拒绝非云湖音频地址', () {
    final data =
        (_page(3, more: false)['list'] as List<Map<String, dynamic>>).single;
    data['contentType'] = 11;
    final audio = data['content'] = {'audioUrl': 'voice.m4a', 'audioTime': 67};
    final media = parseChatMessage(data).media!;
    expect(media.kind, ChatAttachmentKind.audio);
    expect(media.seconds, 67);
    expect(media.uri?.host, 'chat-audio1.jwznb.com');
    expect(parseChatMessage(data, local: true).media?.uri, isNull);
    audio['audioUrl'] = 'https://example.test/voice.m4a';
    expect(parseChatMessage(data).media?.uri, isNull);
  });

  test('离线记录不开放机器人按钮，恢复联网后使用服务端记录', () async {
    final archive = _page(3, more: false)['list'] as List<Map<String, dynamic>>;
    archive.single['content'] = {'text': 'hello', 'buttons': 'saved'};
    final client = _HistoryClient()
      ..latest.addAll([
        {'list': [], 'archive': archive, 'offline': '离线'},
        _page(4, more: true),
      ]);
    final controller = MessageController(
      client,
      Peer.fromJson({'chatId': 'a', 'chatType': 1, 'name': '好友'}),
      1,
    );
    addTearDown(controller.dispose);
    await controller.load();
    expect(controller.messages.single.buttons, isEmpty);
    expect(controller.error, '离线');
    await controller.retry();
    expect(controller.messages.single.id, '4');
    expect(controller.hasMore, isTrue);
  });

  test('壁纸只随最新的本人消息变化，不随旧记录、重复刷新或收到的消息变化', () async {
    final client = _HistoryClient()
      ..latest.addAll([
        _page(2, more: true, outgoing: true),
        _page(3, more: true),
        _page(4, more: true, outgoing: true),
        _page(4, more: true, outgoing: true),
      ]);
    final model = MessageController(
      client,
      Peer.fromJson({'chatId': 'a', 'chatType': 1, 'name': '好友'}),
      1,
    );
    addTearDown(model.dispose);
    var advances = 0;
    model.wallpaperUpdates.addListener(() => advances++);
    await model.load();
    client.older.complete(_page(1, more: false, outgoing: true));
    await model.load(older: true);
    await model.load();
    expect(advances, 0);
    await model.load();
    expect(advances, 1);
    await model.load();
    expect(advances, 1);
  });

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
