import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/app/controller.dart';
import 'package:yunhugram/app/instance_lock.dart';
import 'package:yunhugram/core/account_vault.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/auth/account_conflict_page.dart';
import 'package:yunhugram/features/home/draft_store.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/attachment_kind.dart';
import 'package:yunhugram/features/messages/media/desktop_media_window.dart';
import 'package:yunhugram/features/messages/page.dart';
import 'package:yunhugram/features/settings/audio_input_section.dart';
import 'package:yunhugram/features/settings/wallpaper_section.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/controls/menu_glyphs.dart';
import 'package:yunhugram/ui/theme/preferences.dart';
import 'package:yunhugram/ui/theme/theme.dart';
import 'package:yunhugram/ui/toast.dart';

class _DraftClient implements CoreClient {
  final _updates = StreamController<Map<String, dynamic>>.broadcast();
  final calls = <(String, Map<String, dynamic>)>[];

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    calls.add((type, Map<String, dynamic>.from(args)));
    if (type == 'getMessages') return {'list': const <Map<String, dynamic>>[], 'hasMore': false};
    if (type == 'sendMessage') return {'msgId': 'sent1'};
    return {};
  }

  @override
  void dispose() {
    unawaited(_updates.close());
  }
}

Widget _appHost(Widget child, {Size size = const Size(960, 680)}) => MediaQuery(
  data: MediaQueryData(size: size, disableAnimations: true),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: TgTheme(
      palette: tgAccentPalette(Brightness.light, TgAccent.classic, desktop: true),
      child: Overlay(
        initialEntries: [OverlayEntry(builder: (_) => child)],
      ),
    ),
  ),
);

void main() {
  const zh = Strings(Locale('zh'));

  test('2: 添加到表情菜单项映射到星标矢量图标', () {
    expect(tgMenuGlyphForIcon('msg_fave'), TgMenuGlyph.favorite);
    expect(
      tgMenuGlyphForIcon('unknown', key: 'addExpression'),
      TgMenuGlyph.favorite,
    );
  });

  test('3: 桌面视频全屏悬浮窗数据完整编解码', () {
    final payload = DesktopMediaWindowPayload(
      media: (
        kind: ChatAttachmentKind.video,
        uri: Uri.parse('https://chat-video1.jwznb.com/demo.mp4'),
        name: 'demo.mp4',
        seconds: 12,
        bytes: 4096,
        aspect: 1.77,
      ),
      localeCode: 'zh',
      sender: '张三',
      sentAtMs: 1700000000000,
      isVideo: true,
    );
    final decoded = DesktopMediaWindowPayload.fromJson(payload.toJson());
    expect(decoded, isNotNull);
    expect(decoded!.isVideo, isTrue);
    expect(decoded.sender, '张三');
    expect(decoded.media.uri.toString(), 'https://chat-video1.jwznb.com/demo.mp4');
  });

  testWidgets('4: showTgToast 展示非打断性底部提示并自动消失', (tester) async {
    await tester.pumpWidget(
      _appHost(
        Builder(
          builder: (ctx) => GestureDetector(
            onTap: () => showTgToast(
              ctx,
              zh('addedToExpressions'),
              duration: const Duration(milliseconds: 200),
            ),
            child: const SizedBox.expand(child: Text('trigger')),
          ),
        ),
      ),
    );
    await tester.tap(find.text('trigger'));
    await tester.pump();
    expect(find.text(zh('addedToExpressions')), findsOneWidget);
    expect(find.text(zh('ok')), findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(find.text(zh('addedToExpressions')), findsNothing);
  });

  test('5: 桌面账号实例锁阻止同账号重复持有，释放后允许重新获取', () async {
    final temp = await Directory.systemTemp.createTemp('yh_lock_test_');
    addTearDown(() => temp.delete(recursive: true));
    final lockA = AccountInstanceLock(directory: temp);
    final lockB = AccountInstanceLock(directory: temp);
    addTearDown(lockA.release);
    addTearDown(lockB.release);

    expect(await lockA.tryAcquire('acc_1001'), isTrue);
    expect(await lockB.isLockedByOther('acc_1001'), isTrue);
    expect(await lockB.tryAcquire('acc_1001'), isFalse);

    // 另一账号不受影响
    expect(await lockB.tryAcquire('acc_2002'), isTrue);

    await lockA.release();
    expect(await lockB.isLockedByOther('acc_1001'), isFalse);
  });

  testWidgets('5: 账号冲突页展示其他已登录账号与登录新账号按钮', (tester) async {
    String? picked;
    var loginNew = false;
    await tester.pumpWidget(
      _appHost(
        AccountConflictPage(
          strings: zh,
          conflictAccountId: 'u1',
          accounts: const [
            AccountProfile('u1', '主账号', ''),
            AccountProfile('u2', '小号', ''),
          ],
          lockedIds: const {'u1'},
          busy: false,
          onSelectAccount: (id) => picked = id,
          onLoginNew: () => loginNew = true,
          onRecheck: () {},
        ),
      ),
    );
    await tester.pump();
    expect(find.text(zh('accountAlreadyOpenTitle')), findsOneWidget);
    expect(find.text('小号'), findsOneWidget);
    expect(find.text('主账号'), findsNothing);
    await tester.tap(find.text('小号'));
    expect(picked, 'u2');
    await tester.tap(find.text(zh('loginNewAccount')));
    expect(loginNew, isTrue);
  });

  testWidgets('6 & 7: 偏好保存麦克风与壁纸设置，聊天壁纸卡片支持宽屏左对齐切换', (tester) async {
    const prefs = TgPreferencesData(
      preferredMicId: 'mic-usb-1',
      alignMessagesLeftWide: true,
      chatWallpaperUrl: 'https://chat-img.jwznb.com/background9.webp',
    );
    final roundTrip = TgPreferencesData.fromJson(prefs.toJson());
    expect(roundTrip, prefs);

    final app = AppController();
    addTearDown(app.dispose);
    await tester.pumpWidget(
      _appHost(
        ListView(
          children: [
            ChatWallpaperSettingsSection(app: app, strings: zh),
            AudioInputSettingsSection(app: app, strings: zh),
          ],
        ),
      ),
    );
    await tester.pump();
    expect(find.text(zh('chatWallpaperSection')), findsOneWidget);
    expect(find.text(zh('chooseFromGallery')), findsOneWidget);
    expect(find.text(zh('chooseFromFile')), findsOneWidget);
    expect(find.text(zh('alignMessagesLeftWide')), findsOneWidget);
    expect(find.text(zh('audioInputSection')), findsOneWidget);

    await tester.tap(find.text(zh('alignMessagesLeftWide')));
    await tester.pump();
    expect(app.preferences.alignMessagesLeftWide, isTrue);
  });

  testWidgets('8: 多端实时草稿同步更新输入框并防抖上行同步，发送后清空', (tester) async {
    ChatDraftStore.instance.resetForTest();
    addTearDown(ChatDraftStore.instance.resetForTest);

    final client = _DraftClient();
    addTearDown(client.dispose);

    await tester.pumpWidget(
      _appHost(
        MessagePage(
          client: client,
          peer: Peer.fromJson({'chatId': 'peer_draft', 'chatType': 1, 'name': '好友'}),
          generation: 1,
          strings: zh,
        ),
      ),
    );
    await tester.pump();

    // 模拟另一端发来实时草稿同步推送
    ChatDraftStore.instance.applyRemote('peer_draft', '手机端正在输入');
    await tester.pump();
    final editable = tester.widget<EditableText>(find.byType(EditableText));
    expect(editable.controller.text, '手机端正在输入');

    // 本地修改后 350ms 防抖发送 syncDraft
    await tester.enterText(find.byType(EditableText), '桌面继续编辑');
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      client.calls.any(
        (c) => c.$1 == 'syncDraft' && c.$2['chatId'] == 'peer_draft' && c.$2['input'] == '桌面继续编辑',
      ),
      isTrue,
    );

    // 立即清空并同步空草稿
    ChatDraftStore.instance.clearAndSync(client, 'peer_draft');
    await tester.pump();
    expect(ChatDraftStore.instance.draftOf('peer_draft'), isEmpty);
    expect(
      client.calls.any(
        (c) => c.$1 == 'syncDraft' && c.$2['chatId'] == 'peer_draft' && c.$2['input'] == '',
      ),
      isTrue,
    );
  });
}
