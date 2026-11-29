import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/a2ui/document.dart';
import 'package:yunhugram/features/messages/controller.dart';

List<Map<String, Object?>> _card({bool circular = false}) => [
  {
    'version': 'v0.9',
    'createSurface': {'surfaceId': 'card', 'catalogId': A2uiDocument.catalog},
  },
  {
    'version': 'v0.9',
    'updateComponents': {
      'surfaceId': 'card',
      'components': [
        {
          'id': 'root',
          'component': 'Column',
          'children': [circular ? 'root' : 'send'],
        },
        {
          'id': 'send',
          'component': 'Button',
          'child': 'label',
          'action': {
            'event': {
              'name': 'test',
              'context': {
                'answer': {'path': '/form/value'},
              },
            },
          },
        },
        {'id': 'label', 'component': 'Text', 'text': '提交'},
      ],
    },
  },
  {
    'version': 'v0.9',
    'updateDataModel': {
      'surfaceId': 'card',
      'path': '/form/value',
      'value': '默认',
    },
  },
];

class _Client implements CoreClient {
  Map<String, dynamic>? report;
  bool recalled = false;

  @override
  Stream<Map<String, dynamic>> get updates => const Stream.empty();

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    if (type == 'submitA2ui') {
      report = args;
      return {};
    }
    return {
      'list': [
        <String, dynamic>{
          'msgId': 'one',
          'msgSeq': 1,
          'sendTimestampMs': 1000,
          'recallTimestamp': recalled ? 2000 : 0,
          'sender': <String, dynamic>{'chatId': 'bot'},
          'contentType': 14,
          'content': <String, dynamic>{'text': jsonEncode(_card())},
        },
      ],
    };
  }

  @override
  void dispose() {}
}

void main() {
  test('表单读取本地目录和字段值，拒绝循环组件及普通 HTML', () {
    final doc = A2uiDocument.read(_card().map(jsonEncode).join('\n')).single;
    final action = A2uiDocument.action(doc.components['send']!)!;
    expect(doc.resolve(action.context['answer']), '默认');
    expect(
      doc.resolve(action.context['answer'], {'/form/value': '已填写'}),
      '已填写',
    );
    expect(A2uiDocument.read(jsonEncode(_card(circular: true))), isEmpty);
    expect(A2uiDocument.read('<button>提交</button>'), isEmpty);
  });

  test('表单按原消息上报，消息撤回后不再提交', () async {
    final client = _Client();
    final model = MessageController(
      client,
      Peer.fromJson({'chatId': 'group', 'chatType': 2}),
      7,
    );
    addTearDown(model.dispose);
    await model.load();
    final message = model.messages.single;
    await model.submitA2ui(message, 'card', 'test', 'send', {'answer': '已填写'});
    final report = client.report!;
    expect(
      [
        report['chatId'],
        report['msgId'],
        report['senderId'],
        report['generation'],
      ],
      ['group', 'one', 'bot', 7],
    );
    expect(
      jsonDecode(report['interactionJson'] as String)['action']['context'],
      report['formContext'],
    );
    client.recalled = true;
    await model.load();
    await expectLater(
      model.submitA2ui(message, 'card', 'test', 'send', {}),
      throwsA(isA<ClientError>()),
    );
  });
}
