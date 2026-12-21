import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/a2ui/document.dart';
import 'package:yunhugram/features/messages/a2ui/page.dart';
import 'package:yunhugram/features/messages/attachment_kind.dart';
import 'package:yunhugram/features/messages/bubbles/bubble.dart';
import 'package:yunhugram/features/messages/bubbles/bubble_markdown.dart';
import 'package:yunhugram/features/messages/bubbles/chat_html_view.dart';
import 'package:yunhugram/features/messages/bubbles/render_bubble.dart';
import 'package:yunhugram/features/messages/controller.dart';
import 'package:yunhugram/features/messages/desktop_info_sidebar.dart';
import 'package:yunhugram/features/messages/history/history.dart';
import 'package:yunhugram/features/messages/history/recall_particles.dart';
import 'package:yunhugram/features/messages/info/chat_board.dart';
import 'package:yunhugram/features/messages/info/group_roles.dart';
import 'package:yunhugram/features/messages/info/sender_profile_modal.dart';
import 'package:yunhugram/features/messages/media/bubble_content.dart';
import 'package:yunhugram/features/messages/media/file_uploads.dart';
import 'package:yunhugram/features/messages/message.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/composer/markdown_controller.dart';
import 'package:yunhugram/ui/controls/detail_row.dart';
import 'package:yunhugram/ui/controls/menu_glyphs.dart';
import 'package:yunhugram/ui/theme/preferences.dart';
import 'package:yunhugram/ui/theme/theme.dart';

class _ChatFakeClient implements CoreClient {
  _ChatFakeClient({this.pages = const [], this.failSendNetwork = false});

  final List<Map<String, dynamic>> pages;
  int _pageIndex = 0;
  bool failSendNetwork;
  final _updates = StreamController<Map<String, dynamic>>.broadcast();
  Map<String, dynamic>? lastShareArgs;
  int sendCalls = 0;

  void emit(Map<String, dynamic> event) => _updates.add(event);

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    switch (type) {
      case 'getMessages':
        if (pages.isEmpty) return {'list': const [], 'hasMore': false};
        final idx = _pageIndex < pages.length ? _pageIndex++ : pages.length - 1;
        return pages[idx];
      case 'getChatUser':
        return {
          'user': {
            'id': args['userId'] ?? '5655277',
            'name': '测试好友',
            'avatarUrl': '',
          },
        };
      case 'createShare':
        lastShareArgs = Map<String, dynamic>.from(args);
        return {'url': 'https://yhfx.jwznb.com/share?key=abc&ts=1'};
      case 'sendMessage':
        sendCalls++;
        if (failSendNetwork) {
          throw const ClientError('network', '网络未连接');
        }
        return {'messageId': 'sent_$sendCalls'};
      default:
        return {};
    }
  }

  @override
  void dispose() => _updates.close();
}

Map<String, dynamic> _rawMsg(
  String id,
  int seq, {
  String text = '内容',
  int recallTimestamp = 0,
  int contentType = 1,
  Map<String, dynamic>? content,
}) => {
  'msgId': id,
  'msgSeq': seq,
  'sendTimestampMs': DateTime(2026, 12, 18, 12, seq % 59).millisecondsSinceEpoch,
  'recallTimestamp': recallTimestamp,
  'contentType': contentType,
  'direction': 'left',
  'content': content ?? {'text': text},
};

Widget _wrap(Widget child, {TgPreferencesData? prefs}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: const MediaQueryData(size: Size(1000, 720)),
    child: TgPreferences(
      data: prefs ?? const TgPreferencesData(),
      child: TgTheme(palette: TgTheme.day, child: child),
    ),
  ),
);

void main() {
  testWidgets('A2UI 与 HTML 分别显示全屏查看按钮，且支持 details 折叠与链接点击', (tester) async {
    final s = Strings(const Locale('zh'));

    // 1) HTML 卡片按钮文案与 A2UI 区分显示
    final htmlMsg = parseChatMessage(
      _rawMsg('h1', 1, contentType: 8, content: {'text': '<div>群规</div>'}),
    );
    final a2uiCardMsg = parseChatMessage(
      _rawMsg('a1', 2, contentType: 14, content: {'text': '卡片', 'form': '{}'}),
    );
    await tester.pumpWidget(
      _wrap(
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MessageBubble(
              data: htmlMsg,
              strings: s,
              group: true,
              joinAbove: false,
              joinBelow: false,
              desktop: true,
            ),
            MessageBubble(
              data: a2uiCardMsg,
              strings: s,
              group: true,
              joinAbove: false,
              joinBelow: false,
              desktop: true,
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    final semantics = tester.ensureSemantics();
    try {
      expect(
        tester.getSemantics(find.byType(MessageBubble).first).label,
        contains('全屏查看HTML消息'),
      );
      expect(
        tester.getSemantics(find.byType(MessageBubble).last).label,
        contains('全屏查看A2UI消息'),
      );
    } finally {
      semantics.dispose();
    }

    // 1b) HTML <details> 折叠块与行内 badge 样式
    await tester.pumpWidget(
      _wrap(
        ChatHtmlRichView(
          source:
              '<details><summary style="color:#cc2222;font-weight:500;">发现链接<span style="background:#cc2222;color:#fff;border-radius:99px;padding:2px 6px;">危险链接</span></summary><ol><li>展开详情内容</li></ol></details>',
          strings: s,
        ),
      ),
    );
    await tester.pump();
    expect(find.textContaining('发现链接'), findsOneWidget);
    expect(find.text('危险链接'), findsOneWidget);
    await tester.tap(find.textContaining('发现链接'));
    await tester.pumpAndSettle();
    expect(find.text('展开详情内容'), findsOneWidget);

    // 2) ChatHtmlRichView 中的行内 <a> 与裸网址都挂载了 TapGestureRecognizer
    await tester.pumpWidget(
      _wrap(
        ChatHtmlRichView(
          source:
              '<p>请查看 <a href="https://example.com/guide">使用说明</a> 或直接访问 https://example.com/docs</p>',
          strings: s,
        ),
      ),
    );
    await tester.pump();
    final htmlRich = tester.widget<RichText>(find.byType(RichText).first);
    var htmlTapCount = 0;
    htmlRich.text.visitChildren((span) {
      if (span is TextSpan && span.recognizer is TapGestureRecognizer) {
        htmlTapCount++;
      }
      return true;
    });
    expect(htmlTapCount, 2);

    // 3) A2UI 页面中的 Markdown 链接与裸网址均挂载 TapGestureRecognizer
    const a2uiPayload = '''[
      {"version":"v0.9","createSurface":{"surfaceId":"s1","catalogId":"https://a2ui.org/specification/v0_9/catalogs/basic/catalog.json"}},
      {"version":"v0.9","updateComponents":{"surfaceId":"s1","components":[
        {"id":"root","component":"Column","children":["t1"]},
        {"id":"t1","component":"Text","text":"打开 [帮助文档](https://example.com/a2ui) 或 https://example.com/raw"}
      ]}}
    ]''';
    expect(A2uiDocument.read(a2uiPayload), hasLength(1));
    final client = _ChatFakeClient();
    addTearDown(client.dispose);
    final model = MessageController(
      client,
      const Peer(id: 'b1', type: 3, name: '机器人'),
      1,
    );
    addTearDown(model.dispose);
    final a2uiMsg = parseChatMessage(
      _rawMsg('a1', 2, contentType: 14, content: {'text': '', 'form': a2uiPayload}),
    );
    await tester.pumpWidget(
      _wrap(
        Navigator(
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (context, _, _) => GestureDetector(
              onTap: () => openA2ui(context, s, model, a2uiMsg),
              child: const Text('打开A2UI'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开A2UI'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
    await tester.pumpAndSettle();
    var a2uiTapCount = 0;
    for (final rich in tester.widgetList<RichText>(find.byType(RichText))) {
      rich.text.visitChildren((span) {
        if (span is TextSpan && span.recognizer is TapGestureRecognizer) {
          a2uiTapCount++;
        }
        return true;
      });
    }
    expect(a2uiTapCount, 2);
  });

  testWidgets('右侧群信息栏去除群看板原始 HTML 描述，且群标签弹窗明确区分群身份与自定义标签', (tester) async {
    final s = Strings(const Locale('zh'));
    final client = _ChatFakeClient();
    addTearDown(client.dispose);
    final board = ChatBoard(
      client,
      const Peer(id: '418769995', type: 2, name: '测试群'),
      1,
    );
    addTearDown(board.dispose);
    board.value = {
      'content': '<div style="background:#fffaf5; padding:12px">群规HTML</div>',
      'contentType': 3,
    };

    await tester.pumpWidget(
      _wrap(
        DesktopChatInfoSidebar(
          peer: const Peer(id: '418769995', type: 2, name: '测试群'),
          subtitle: '12 位成员',
          strings: s,
          board: board,
          onClose: () {},
          onOpenFullInfo: () {},
        ),
      ),
    );
    await tester.pump();
    final boardRow = tester
        .widgetList<TgDetailRow>(find.byType(TgDetailRow))
        .singleWhere((r) => r.title == s('chatBoard'));
    expect(boardRow.subtitle, isNull);

    await tester.pumpWidget(
      _wrap(
        Navigator(
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (context, _, _) => Center(
              child: GestureDetector(
                onTap: () => showGroupTags(
                  context,
                  s,
                  '『墨弦』',
                  const ['宝宝', '豹豹猫猫，我长大了'],
                  roleLabel: s('groupAdmin'),
                ),
                child: const Text('打开群标签'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开群标签'));
    await tester.pumpAndSettle();
    expect(find.text('群内标签'), findsOneWidget);
    expect(find.text('群身份'), findsOneWidget);
    expect(find.text('已佩戴的群标签'), findsOneWidget);
    expect(find.text('管理员'), findsOneWidget);
    expect(find.text('宝宝'), findsOneWidget);
    expect(find.text(s('groupTagsHint')), findsOneWidget);
  });

  testWidgets('撤回消息触发粒子消散并平滑收缩下方空隙使上方消息柔和下滑', (tester) async {
    final s = Strings(const Locale('zh'));
    final client = _ChatFakeClient(
      pages: [
        {
          'list': [
            _rawMsg('m3', 3, text: '最底部消息'),
            _rawMsg('m2', 2, text: '将被撤回的中间消息'),
            _rawMsg('m1', 1, text: '上方等待平滑下滑的消息'),
          ],
          'hasMore': false,
        },
        {
          'list': [
            _rawMsg('m3', 3, text: '最底部消息'),
            _rawMsg('m2', 2, text: '将被撤回的中间消息', recallTimestamp: 9999),
            _rawMsg('m1', 1, text: '上方等待平滑下滑的消息'),
          ],
          'hasMore': false,
        },
      ],
    );
    addTearDown(client.dispose);
    final model = MessageController(
      client,
      const Peer(id: 'g1', type: 2, name: '测试群'),
      1,
    );
    addTearDown(model.dispose);
    await model.load();

    await tester.pumpWidget(
      _wrap(
        MessageHistory(
          model: model,
          strings: s,
          group: true,
          desktop: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    final bubblesBefore = tester.widgetList<MessageBubble>(find.byType(MessageBubble)).toList();
    expect(bubblesBefore.map((b) => b.data.id), ['m3', 'm2', 'm1']);
    final m1TopBefore = tester.getTopLeft(
      find.byWidgetPredicate((w) => w is MessageBubble && w.data.id == 'm1'),
    ).dy;

    // 撤回 m2：触发粒子与平滑收缩过渡。
    await model.load();
    await tester.pump();
    expect(model.liveRecalledIds.value, ['m2']);

    // 撤回刚发生时（约 60ms 内），m1 仍基本停留在原位置，未瞬间瞬移到底部。
    await tester.pump(const Duration(milliseconds: 40));
    final m1TopEarly = tester.getTopLeft(
      find.byWidgetPredicate((w) => w is MessageBubble && w.data.id == 'm1'),
    ).dy;
    expect((m1TopEarly - m1TopBefore).abs(), lessThan(8.0));

    // 动画中段（220ms）m1 正在平滑向下移动，位于起止位置之间。
    await tester.pump(const Duration(milliseconds: 180));
    final m1TopMid = tester.getTopLeft(
      find.byWidgetPredicate((w) => w is MessageBubble && w.data.id == 'm1'),
    ).dy;
    await tester.pumpAndSettle();
    final m1TopEnd = tester.getTopLeft(
      find.byWidgetPredicate((w) => w is MessageBubble && w.data.id == 'm1'),
    ).dy;
    expect(m1TopEnd, greaterThan(m1TopBefore + 10.0));
    expect(m1TopMid, greaterThan(m1TopBefore));
    expect(m1TopMid, lessThan(m1TopEnd));

    // 验证 ThanosEffect 粒子遵循重力与相位消散。
    final particles = RecallParticleController();
    particles.spawn(
      const Rect.fromLTWH(20, 20, 140, 48),
      primary: const Color(0xff229af0),
      secondary: const Color(0xff8899aa),
    );
    expect(particles.isActive, isTrue);
    particles.dispose();
  });

  testWidgets('语音预览兼容别名与离线缓存，资料卡二维码弹窗按目标用户创建分享链接', (tester) async {
    final s = Strings(const Locale('zh'));

    final aliasVoice = parseChatMessage(
      _rawMsg(
        'v1',
        1,
        contentType: 11,
        content: {'audio': 'http://chat-audio.jwznb.com/a.m4a', 'audioTime': 9},
      ),
    );
    expect(aliasVoice.media?.uri, Uri.parse('https://chat-audio.jwznb.com/a.m4a'));

    final localVoice = parseChatMessage(
      _rawMsg(
        'v2',
        2,
        contentType: 11,
        content: {'audioUrl': '/voice.m4a', 'audioTime': 6},
      ),
      local: true,
    );
    await tester.pumpWidget(
      _wrap(
        Align(
          alignment: Alignment.topLeft,
          child: MessageBubble(
            data: localVoice,
            strings: s,
            group: false,
            joinAbove: false,
            joinBelow: false,
            desktop: true,
          ),
        ),
      ),
    );
    await tester.pump();
    final render = tester.renderObject<RenderMessageBubble>(
      find.byType(MessageBubble),
    );
    expect(render.size.width, greaterThanOrEqualTo(160));

    final client = _ChatFakeClient();
    addTearDown(client.dispose);
    await tester.pumpWidget(
      _wrap(
        Navigator(
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (context, _, _) => Center(
              child: GestureDetector(
                onTap: () => showSenderProfileModal(
                  context,
                  client: client,
                  strings: s,
                  userId: '5655277',
                  initialName: '测试好友',
                  initialAvatar: '',
                ),
                child: const Text('打开资料卡'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开资料卡'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('二维码'));
    await tester.pumpAndSettle();
    expect(client.lastShareArgs?['chatId'], '5655277');
    expect(find.text('复制链接'), findsOneWidget);
  });

  test('Markdown 说明链接、帖子解析、上传进度、视频首帧、菜单矢量图标与断网待发重连补发', () async {
    // 1) Markdown 含说明文字或图片说明的链接
    final mdDoc = buildBubbleMarkdownDocument(
      '查看 [官网](https://example.com 官方首页) 与 [说明](https://example.com/a “详情”) 与 [非法](javascript:alert(1))',
      const TextStyle(fontSize: 15, color: Color(0xff000000)),
      linkColor: const Color(0xff229af0),
      codeBackground: const Color(0x11000000),
    );
    expect(mdDoc.links.map((l) => l.href), [
      'https://example.com',
      'https://example.com/a',
    ]);

    // 2) 帖子消息与 Markdown 输入控制器
    final post = parseChatMessage(
      _rawMsg(
        'p1',
        1,
        contentType: 6,
        content: {'postTitle': '标题', 'postContent': '正文 **加粗**'},
      ),
    );
    expect(post.markdown, contains('# 标题'));
    final mdCtrl = MarkdownTextEditingController(text: 'hello');
    addTearDown(mdCtrl.dispose);
    mdCtrl.selection = const TextSelection(baseOffset: 0, extentOffset: 5);
    mdCtrl.toggleWrap('**');
    expect(mdCtrl.text, '**hello**');
    expect(hasMarkdownFormatting(mdCtrl.text), isTrue);

    // 3) 视频首帧截帧与上传进度仓库
    final poster = chatVideoPosterUri(
      Uri.parse('https://chat-video1.jwznb.com/a/b.mp4'),
    );
    expect(poster.query, contains('vframe/jpg/offset/0/w/420'));
    final uploads = ChatFileUploads.instance;
    uploads.start(
      id: 'up_1',
      kind: ChatAttachmentKind.file,
      localPath: 'a.zip',
      name: 'a.zip',
      total: 1000,
    );
    uploads.update('up_1', 500, 1000);
    expect(uploads.stateOf('up_1')?.sent, 500);
    expect(uploads.stateOf('up_1')?.total, 1000);
    uploads.finish('up_1');
    expect(uploads.stateOf('up_1'), isNull);

    // 4) 菜单图标映射
    expect(tgMenuGlyphForIcon('msg_fave'), TgMenuGlyph.favorite);
    expect(tgMenuGlyphForIcon('msg_delete'), TgMenuGlyph.delete);

    // 5) 断网发送保留待发时钟，重连后自动重发
    final client = _ChatFakeClient(failSendNetwork: true);
    addTearDown(client.dispose);
    final model = MessageController(
      client,
      const Peer(id: '100', type: 1, name: '好友 100'),
      1,
    );
    addTearDown(model.dispose);
    expect(await model.send('断网消息'), isFalse);
    expect(model.messages.any((m) => m.pending && m.text == '断网消息'), isTrue);
    client.failSendNetwork = false;
    client.emit({'@type': 'updateConnection', 'generation': 1, 'state': 'connected'});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(client.sendCalls, 2);
    expect(model.messages.any((m) => m.pending), isFalse);
  });
}
