import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/auth/step_header.dart';
import 'package:yunhugram/features/home/draft_store.dart';
import 'package:yunhugram/features/home/folders/rows.dart';
import 'package:yunhugram/features/messages/attachment_kind.dart';
import 'package:yunhugram/features/messages/bubbles/bubble.dart';
import 'package:yunhugram/features/messages/bubbles/bubble_markdown.dart';
import 'package:yunhugram/features/messages/history/recall_particles.dart';
import 'package:yunhugram/features/messages/info/sender_profile_modal.dart';
import 'package:yunhugram/features/messages/media/bubble_content.dart';
import 'package:yunhugram/features/messages/media/file_uploads.dart';
import 'package:yunhugram/features/messages/message.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/desktop/desktop_drop.dart';
import 'package:yunhugram/ui/desktop/window_title_bar.dart';
import 'package:yunhugram/ui/theme/preferences.dart';
import 'package:yunhugram/ui/theme/theme.dart';
import 'package:yunhugram/ui/theme/theme_reveal.dart';
import 'package:yunhugram/ui/theme/window_chrome.dart';

class _FakeClient implements CoreClient {
  final List<(String, Map<String, dynamic>)> calls = [];
  Map<String, dynamic> userPayload = const {
    'user': {
      'userId': 'u_42',
      'name': '测试好友',
      'avatarUrl': '',
      'remarkInfo': {
        'remarkName': '测试好友',
        'phone': '13800138000',
      },
      'isVip': true,
    },
  };

  @override
  Stream<Map<String, dynamic>> get updates => const Stream.empty();

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    calls.add((type, args));
    if (type == 'getChatUser') return userPayload;
    return const {'ok': true};
  }

  @override
  void dispose() {}
}

ChatMessage _msg({
  String id = '1',
  String text = 'hello',
  bool outgoing = true,
  bool pending = false,
  String? markdown,
  ChatMedia? media,
}) => (
  id: id,
  sequence: 1,
  sentAt: DateTime(2026, 12, 17, 10, 30),
  day: 20261217,
  time: '10:30',
  text: text,
  markdown: markdown,
  html: null,
  media: media,
  buttons: '',
  a2ui: null,
  senderId: outgoing ? 'me' : 'u_42',
  senderAvatar: '',
  sender: outgoing ? '我' : '测试好友',
  senderTags: '',
  quoteId: '',
  quoteText: '',
  edited: false,
  outgoing: outgoing,
  recalled: false,
  supported: true,
  pending: pending,
  uploadId: null,
);

Widget _shell(Widget child, {TgPalette? palette}) => MediaQuery(
  data: const MediaQueryData(size: Size(960, 640), disableAnimations: true),
  child: TgPreferences(
    data: const TgPreferencesData(),
    child: TgTheme(
      palette: palette ?? TgTheme.day,
      child: Directionality(textDirection: TextDirection.ltr, child: child),
    ),
  ),
);

void main() {
  test('1: 草稿首字立即上报并合并 60ms 内连续输入', () async {
    final store = ChatDraftStore.instance;
    store.resetForTest();
    final client = _FakeClient();
    store.setLocal(client, 'chat_1', 'a');
    expect(client.calls.where((c) => c.$1 == 'syncDraft').length, 1);
    expect(client.calls.last.$2['input'], 'a');
    store.setLocal(client, 'chat_1', 'ab');
    store.setLocal(client, 'chat_1', 'abc');
    expect(client.calls.where((c) => c.$1 == 'syncDraft').length, 1);
    store.flush(client, 'chat_1');
    expect(client.calls.where((c) => c.$1 == 'syncDraft').length, 2);
    expect(client.calls.last.$2['input'], 'abc');
    store.resetForTest();
  });

  testWidgets('3: 日夜切换动画支持日间到夜间再回到日间连续切换', (tester) async {
    var brightness = Brightness.light;
    late StateSetter rebuild;
    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) {
          rebuild = setState;
          return _shell(
            TgThemeRevealHost(
              brightness: brightness,
              child: Builder(
                builder: (ctx) => GestureDetector(
                  onTap: () => TgThemeRevealHost.run(
                    ctx,
                    () => rebuild(
                      () => brightness = brightness == Brightness.light
                          ? Brightness.dark
                          : Brightness.light,
                    ),
                    toDark: brightness == Brightness.light,
                  ),
                  child: Text(brightness.name),
                ),
              ),
            ),
          );
        },
      ),
    );
    expect(find.text('light'), findsOneWidget);
    await tester.tap(find.text('light'));
    await tester.pumpAndSettle();
    expect(find.text('dark'), findsOneWidget);
    await tester.tap(find.text('dark'));
    await tester.pumpAndSettle();
    expect(find.text('light'), findsOneWidget);
  });

  test('5: A2UI 全屏按钮文案为全屏查看A2UI', () {
    expect(const Strings(Locale('zh'))('fullScreenViewA2ui'), '全屏查看A2UI');
    expect(
      const Strings(Locale('en'))('fullScreenViewA2ui'),
      'View A2UI Fullscreen',
    );
  });

  test('6: 撤回粒子遵循 Telegram ThanosEffect 重力下坠与相位消散规律', () {
    final particles = RecallParticleController();
    addTearDown(particles.dispose);
    particles.spawn(
      const ui.Rect.fromLTWH(20, 40, 220, 48),
      primary: const Color(0xff229af0),
      secondary: const Color(0xff8e9eaa),
    );
    final burst = particles.bursts.single;
    expect(burst.count, greaterThan(40));
    final vy0 = burst.vy[0];
    burst.advance(0.15);
    expect(burst.phase, greaterThan(0));
    for (var i = 0; i < 12; i++) {
      burst.advance(0.1);
    }
    expect(burst.vy[0], greaterThan(vy0));
    for (var i = 0; i < 60 && !burst.finished; i++) {
      burst.advance(0.1);
    }
    expect(burst.finished, isTrue);
  });

  testWidgets('7: 桌面标题栏默认不渲染标题文本，系统窗口标题同步未读数', (tester) async {
    addTearDown(() => setDesktopWindowTitle('Yunhugram'));
    await tester.pumpWidget(
      _shell(const DesktopWindowTitleBar(title: 'Yunhugram')),
    );
    setDesktopWindowTitle('测试群 – (12)');
    await tester.pump();
    expect(find.text('测试群 – (12)'), findsNothing);
    expect(desktopWindowTitle.value, '测试群 – (12)');
  });

  testWidgets('8: 已发送消息隐藏对勾，发送中保留时钟图标', (tester) async {
    int countCircles(WidgetTester t, Finder finder) {
      final canvas = TestRecordingCanvas();
      t
          .renderObject<RenderBox>(finder)
          .paint(TestRecordingPaintingContext(canvas), Offset.zero);
      return canvas.invocations
          .where((c) => c.invocation.memberName == #drawCircle)
          .length;
    }

    final sent = MessageBubble(
      data: _msg(id: 'sent', outgoing: true, pending: false),
      strings: const Strings(Locale('zh')),
      group: false,
      desktop: true,
    );
    await tester.pumpWidget(_shell(SizedBox(width: 600, child: sent)));
    expect(countCircles(tester, find.byWidget(sent)), 0);

    final pending = MessageBubble(
      data: _msg(id: 'pending', outgoing: true, pending: true),
      strings: const Strings(Locale('zh')),
      group: false,
      desktop: true,
    );
    await tester.pumpWidget(_shell(SizedBox(width: 600, child: pending)));
    expect(countCircles(tester, find.byWidget(pending)), 1);
  });

  test('9 补充: 视频首帧预览地址拼接七牛截帧参数', () {
    final plain = Uri.parse('https://chat-video1.jwznb.com/demo.mp4');
    expect(
      chatVideoPosterUri(plain).toString(),
      'https://chat-video1.jwznb.com/demo.mp4?vframe/jpg/offset/0/w/420',
    );
    final withQuery = Uri.parse('https://chat-video1.jwznb.com/demo.mp4?a=1');
    expect(
      chatVideoPosterUri(withQuery).toString(),
      'https://chat-video1.jwznb.com/demo.mp4?a=1&vframe/jpg/offset/0/w/420',
    );
  });

  testWidgets('10: 桌面拖放控制器与覆盖层正确响应文件拖入与松手', (tester) async {
    final drop = DesktopFileDrop.instance;
    final received = <List<String>>[];
    final sub = drop.onDropped.listen(received.add);
    addTearDown(() async {
      drop.handleDragLeave();
      await sub.cancel();
    });

    await tester.pumpWidget(
      _shell(
        const Stack(
          children: [
            SizedBox.expand(),
            DesktopFileDropOverlay(
              title: '拖放文件到此处发送',
              subtitle: '支持图片、视频与普通文件',
            ),
          ],
        ),
      ),
    );
    drop.handleDragEnter(2);
    await tester.pump();
    expect(drop.hoveringCount.value, 2);
    expect(find.text('拖放文件到此处发送'), findsOneWidget);

    drop.handleDropped(const ['C:\\a.png', 'C:\\b.pdf']);
    await tester.pump();
    expect(drop.hoveringCount.value, 0);
    expect(received.single, const ['C:\\a.png', 'C:\\b.pdf']);
  });

  test('11: 上传进度仓库正确更新与清理字节进度', () {
    final uploads = ChatFileUploads.instance;
    var ticks = 0;
    void onTick() => ticks++;
    uploads.subscribe('up_test', onTick);
    addTearDown(() {
      uploads.unsubscribe('up_test', onTick);
      uploads.finish('up_test');
    });
    uploads.start(
      id: 'up_test',
      kind: ChatAttachmentKind.file,
      localPath: 'C:\\demo.zip',
      name: 'demo.zip',
      total: 1000,
    );
    uploads.update('up_test', 450, 1000);
    final st = uploads.stateOf('up_test');
    expect(st, isNotNull);
    expect(st!.sent, 450);
    expect(st.total, 1000);
    expect(ticks, greaterThanOrEqualTo(2));
    uploads.finish('up_test');
    expect(uploads.stateOf('up_test'), isNull);
  });

  test('12: Markdown 中带 alt 或图片说明的链接均可解析并过滤危险协议', () {
    const style = TextStyle(fontSize: 14, color: Color(0xff000000));
    final doc = buildBubbleMarkdownDocument(
      '查看 [云湖官网](https://yhchat.com "首页") 与 [![示例图](https://chat-img.jwznb.com/a.png)](https://example.com/doc)',
      style,
      linkColor: const Color(0xff229af0),
      codeBackground: const Color(0x11000000),
    );
    expect(doc.links.length, 2);
    expect(doc.links[0].href, 'https://yhchat.com');
    expect(doc.links[1].href, 'https://example.com/doc');
    expect(parseChatLinkHref('javascript:alert(1)'), isNull);
    expect(
      parseChatLinkHref('https://example.com/a')?.toString(),
      'https://example.com/a',
    );
  });

  test('13: 独立窗口启动参数解析会话与预热主题外观', () {
    final payload = base64Url.encode(
      utf8.encode(
        jsonEncode({
          'id': 'g_100',
          'type': 2,
          'name': '开发群',
          'remark': '',
          'avatar': '',
          'locale': 'zh',
          'theme': 'night',
          'themeStyle': 'tinted',
          'accent': 'blue',
        }),
      ),
    );
    final parsed = parseDetachedChatLaunchArg(['--chat-window=$payload']);
    expect(parsed, isNotNull);
    expect(parsed!.peer.id, 'g_100');
    expect(parsed.peer.type, 2);
    expect(parsed.theme, 'night');
    expect(parsed.themeStyle, 'tinted');
    expect(parsed.accent, 'blue');
  });

  testWidgets('14: 点击聊天头像弹出完整 Telegram 风格资料卡', (tester) async {
    final client = _FakeClient();
    await tester.pumpWidget(
      _shell(
        Navigator(
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (ctx, _, _) => GestureDetector(
              onTap: () => showSenderProfileModal(
                ctx,
                client: client,
                strings: const Strings(Locale('zh')),
                userId: 'u_42',
                initialName: '测试好友',
                initialAvatar: '',
              ),
              child: const Text('打开资料'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开资料'));
    await tester.pumpAndSettle();
    expect(find.text('测试好友'), findsOneWidget);
    expect(find.text('u_42'), findsAtLeastNWidgets(1));
    expect(find.text('13800138000'), findsOneWidget);
    expect(find.text('分享联系人信息'), findsOneWidget);
  });

  testWidgets('15: 页面级大型 Lottie 装饰插画默认开启循环播放', (tester) async {
    await tester.pumpWidget(
      _shell(
        const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            AuthStepIllustration('utyan_change_number', 136),
            FolderIntro('folders_in', '按分组整理会话'),
          ],
        ),
      ),
    );
    final lotties = tester.widgetList<LottieBuilder>(find.byType(LottieBuilder)).toList();
    expect(lotties.length, 2);
    for (final lottie in lotties) {
      expect(lottie.repeat, isTrue);
    }
  });
}
