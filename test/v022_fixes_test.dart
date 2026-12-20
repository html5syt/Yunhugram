import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/features/home/detached_chat_window.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/a2ui/document.dart';
import 'package:yunhugram/features/messages/bubbles/chat_html_view.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/theme/theme.dart';

void main() {
  test('parses fenced Markdown A2UI v1.0 interactive card with @path binding', () {
    final payload = [
      {
        'version': '1.0',
        'createSurface': {
          'surfaceId': 'bot_card',
          'catalogId': A2uiDocument.catalog,
          'dataModel': {
            'form': {'message': '你好'},
          },
          'components': [
            {
              'id': 'root',
              'component': 'Column',
              'children': ['input', 'submit'],
            },
            {
              'id': 'input',
              'component': 'TextField',
              'placeholder': '请输入内容',
              'value': {'@path': '/form/message'},
            },
            {
              'id': 'submit',
              'component': 'Button',
              'child': 'btn_text',
              'action': {
                'event': {
                  'name': 'send_form',
                  'context': {
                    'msg': {'@path': '/form/message'},
                  },
                },
              },
            },
            {'id': 'btn_text', 'component': 'Text', 'text': '发送'},
          ],
        },
      },
    ];
    final fenced = '```json\n${jsonEncode(payload)}\n```';
    final docs = A2uiDocument.read(fenced);
    expect(docs, hasLength(1));
    final doc = docs.single;
    expect(doc.id, 'bot_card');
    expect(doc.components['root'], isNotNull);
    expect(doc.components['input']?['placeholder'], '请输入内容');
    expect(doc.resolve({'@path': '/form/message'}), '你好');
  });

  test('DetachedChatManager clamps and resizes cleanly on landscape tablet/phone', () {
    const viewport = Size(960, 540);
    final manager = DetachedChatManager();
    const peer = Peer(
      id: '302671516',
      type: 2,
      name: 'Yunhugram - 用户群',
      avatar: '',
    );
    manager.open(peer);
    expect(manager.entries, hasLength(1));

    final initial = DetachedChatManager.fitRect(manager.entries.first.rect, viewport);
    expect(initial.right, lessThanOrEqualTo(viewport.width));
    expect(initial.bottom, lessThanOrEqualTo(viewport.height));

    manager.resize(peer.key, const Offset(120, -80), viewport, rightEdge: true, bottomEdge: true);
    final resized = manager.entries.first.rect;
    expect(resized.width, greaterThan(initial.width));
    expect(resized.height, lessThan(initial.height));
    expect(resized.height, greaterThanOrEqualTo(DetachedChatManager.minHeightFor(viewport)));

    manager.resize(peer.key, const Offset(-5000, -5000), viewport, rightEdge: true, bottomEdge: true);
    final minClamped = manager.entries.first.rect;
    expect(minClamped.width, closeTo(DetachedChatManager.minWidthFor(viewport), 0.1));
    expect(minClamped.height, closeTo(DetachedChatManager.minHeightFor(viewport), 0.1));
  });

  testWidgets('ChatHtmlRichView renders bot info card table with fixed avatar cell cleanly', (tester) async {
    const html = '''
<div style="max-width:340px;border-radius:12px;overflow:hidden;">
  <a href="yunhu://chat-add?id=71031632&type=bot" style="text-decoration:none;">
    <table style="width:100%;">
      <tr>
        <td style="width:44px;"><img src="https://example.invalid/bot.png" width="44" height="44"/></td>
        <td><div><b>群看板机器人</b></div><div style="opacity:0.7;">自动同步群公告</div></td>
      </tr>
    </table>
  </a>
</div>
''';

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: TgTheme(
          palette: tgAccentPalette(Brightness.light, TgAccent.classic),
          child: Center(
            child: SizedBox(
              width: 360,
              child: ChatHtmlRichView(
                source: html,
                strings: const Strings(Locale('zh')),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('群看板机器人'), findsOneWidget);
    expect(find.textContaining('自动同步群公告'), findsOneWidget);
  });
}
