import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/home/search_tabs.dart';
import 'package:yunhugram/features/messages/controller.dart';
import 'package:yunhugram/features/messages/message.dart';
import 'package:yunhugram/features/profile/desktop_profile_modal.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/composer/markdown_controller.dart';
import 'package:yunhugram/ui/controls/menu_glyphs.dart';
import 'package:yunhugram/ui/theme/theme.dart';

class _StubClient implements CoreClient {
  final calls = <(String, Map<String, dynamic>)>[];
  final pages = <Map<String, dynamic>>[];
  int pageIndex = 0;

  @override
  Stream<Map<String, dynamic>> get updates => const Stream.empty();

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    calls.add((type, Map<String, dynamic>.from(args)));
    if (type == 'getMessages') {
      if (pages.isNotEmpty) {
        final idx = pageIndex < pages.length ? pageIndex++ : pages.length - 1;
        return pages[idx];
      }
      return {'list': <Map<String, dynamic>>[], 'hasMore': false};
    }
    return {};
  }

  @override
  void dispose() {}
}

Map<String, dynamic> _rawMessage(
  String id,
  int seq, {
  String text = 'hello',
  int recallTimestamp = 0,
  int contentType = 1,
  Map<String, dynamic>? content,
}) => {
  'msgId': id,
  'msgSeq': seq,
  'sendTimestampMs': seq * 1000,
  'recallTimestamp': recallTimestamp,
  'contentType': contentType,
  'direction': 'left',
  'content': content ?? {'text': text},
};

void main() {
  test('上下文菜单图标统一映射到矢量图标', () {
    expect(tgMenuGlyphForIcon('msg_reply'), TgMenuGlyph.reply);
    expect(tgMenuGlyphForIcon('msg_forward'), TgMenuGlyph.forward);
    expect(tgMenuGlyphForIcon('msg_delete'), TgMenuGlyph.delete);
    expect(
      tgMenuGlyphForIcon('msg_select', key: 'selectRange'),
      TgMenuGlyph.selectRange,
    );
    expect(
      tgMenuGlyphForIcon('msg_copy', key: 'copyLink'),
      TgMenuGlyph.copyLink,
    );
    expect(
      tgMenuGlyphForIcon('msg_info', key: 'editHistory'),
      TgMenuGlyph.history,
    );
  });

  test('帖子消息 contentType=6 按 Markdown 解析并保留标题与正文', () {
    final msg = parseChatMessage(
      _rawMessage(
        'p1',
        10,
        contentType: 6,
        content: {
          'postTitle': '更新公告',
          'postContent': '**重要**内容',
          'postContentType': '2',
        },
      ),
    );
    expect(msg.markdown, '# 更新公告\n\n**重要**内容');
    expect(msg.supported, isTrue);
  });

  test('Markdown 输入控制器包裹取消包裹、插入链接并自动切换发送类型', () async {
    expect(hasMarkdownFormatting('普通文本'), isFalse);
    expect(hasMarkdownFormatting('**加粗**'), isTrue);
    expect(hasMarkdownFormatting('[链接](https://example.com)'), isTrue);

    final ctrl = MarkdownTextEditingController(text: 'hello world');
    addTearDown(ctrl.dispose);
    ctrl.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    ctrl.toggleWrap('**');
    expect(ctrl.text, '**hello** world');
    ctrl.toggleWrap('**');
    expect(ctrl.text, 'hello world');

    ctrl.selection = const TextSelection.collapsed(offset: 11);
    ctrl.insertLink();
    expect(ctrl.text, 'hello world[链接](https://)');

    final client = _StubClient();
    final peer = Peer.fromJson({'chatId': 'u1', 'chatType': 1, 'name': '好友'});
    final model = MessageController(client, peer, 1);
    addTearDown(model.dispose);
    await model.send('普通消息');
    await model.send('**加粗消息**');
    final sendCalls = client.calls.where((c) => c.$1 == 'sendMessage').toList();
    expect(sendCalls, hasLength(2));
    expect(sendCalls[0].$2['contentType'], isNull);
    expect(sendCalls[0].$2['markdown'], isNull);
    expect(sendCalls[1].$2['contentType'], 3);
    expect(sendCalls[1].$2['markdown'], isTrue);
  });

  test('默认隐藏撤回消息并触发粒子通知，开启防撤回后保留原内容', () async {
    final peer = Peer.fromJson({'chatId': 'g1', 'chatType': 2, 'name': '群聊'});

    final defaultClient = _StubClient()
      ..pages.addAll([
        {
          'list': [_rawMessage('m1', 1, text: '原文内容')],
          'hasMore': false,
        },
        {
          'list': [
            _rawMessage('m1', 1, text: '原文内容', recallTimestamp: 9999),
          ],
          'hasMore': false,
        },
      ]);
    final hiddenModel = MessageController(
      defaultClient,
      peer,
      1,
      antiRecall: () => false,
    );
    addTearDown(hiddenModel.dispose);
    await hiddenModel.load();
    expect(hiddenModel.messages.map((m) => m.id), ['m1']);
    await hiddenModel.load();
    expect(hiddenModel.messages, isEmpty);
    expect(hiddenModel.liveRecalledIds.value, ['m1']);
    expect(
      defaultClient.calls
          .where((c) => c.$1 == 'getMessages')
          .every((c) => c.$2['antiRecall'] == false),
      isTrue,
    );

    final keepClient = _StubClient()
      ..pages.add({
        'list': [
          _rawMessage('m2', 2, text: '保留内容', recallTimestamp: 9999),
        ],
        'hasMore': false,
      });
    final antiRecallModel = MessageController(
      keepClient,
      peer,
      2,
      antiRecall: () => true,
    );
    addTearDown(antiRecallModel.dispose);
    await antiRecallModel.load();
    expect(antiRecallModel.messages, hasLength(1));
    expect(antiRecallModel.messages.single.recalled, isTrue);
    expect(antiRecallModel.messages.single.text, '保留内容');
    expect(
      keepClient.calls.single.$2['antiRecall'],
      isTrue,
    );
    antiRecallModel.purgeRecalledLocal();
    expect(antiRecallModel.messages, isEmpty);
  });

  testWidgets('搜索常用联系人在大字号下不溢出，桌面浮窗正常展示与关闭', (
    tester,
  ) async {
    var closed = false;
    final conv = Conversation.fromJson({
      'chatId': 'u9',
      'chatType': 1,
      'name': '长名称联系人',
      'unreadCount': 3,
    });
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(420, 720),
          textScaler: TextScaler.linear(1.6),
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: TgTheme(
            palette: TgTheme.day,
            child: Column(
              children: [
                HomeSearchTopPeers(
                  conversations: [conv],
                  strings: const Strings(Locale('zh')),
                  desktop: false,
                  onOpen: (_) {},
                ),
                Expanded(
                  child: DesktopFloatingModalFrame(
                    title: '个人资料',
                    closeLabel: '关闭',
                    onClose: () => closed = true,
                    child: const SizedBox.expand(),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('个人资料'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('关闭'));
    await tester.pump();
    expect(closed, isTrue);
  });
}
