import 'dart:async';
import 'dart:ui' show PointerDeviceKind, SemanticsAction;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:yunhugram/app/app.dart';
import 'package:yunhugram/app/controller.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/auth/controller.dart';
import 'package:yunhugram/features/auth/page.dart';
import 'package:yunhugram/features/auth/slider_puzzle.dart';
import 'package:yunhugram/features/auth/sms_header.dart';
import 'package:yunhugram/features/auth/challenge.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/controls/outline_field.dart';
import 'package:yunhugram/ui/theme/theme.dart';

class FakeClient implements CoreClient {
  final calls = <String>[];
  ClientError? requestError;
  Map<String, dynamic> reply = {'registered': true};
  Completer<Map<String, dynamic>>? pendingReply;
  @override
  Stream<Map<String, dynamic>> get updates => const Stream.empty();
  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    calls.add(type);
    if (requestError case final error?) throw error;
    return pendingReply == null ? reply : await pendingReply!.future;
  }

  @override
  void dispose() {}
}

class PreviewController extends AppController {
  void enterLogin() {
    client = FakeClient();
    phase = AppPhase.login;
    notifyListeners();
  }
}

void main() {
  const s = Strings(Locale('zh'));
  Future<void> showAuth(
    WidgetTester tester,
    FakeClient client,
    MediaQueryData media,
  ) => tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(
        data: media,
        child: AuthPage(
          client: client,
          strings: s,
          onAuthenticated: (_) async {},
          onLanguage: () {},
        ),
      ),
    ),
  );
  testWidgets('登录按钮随底部安全区和键盘移动，并自绘原版箭头', (tester) async {
    final client = FakeClient();
    const safe = EdgeInsets.only(bottom: 24);
    final button = find.byKey(const ValueKey('auth_next'));
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    await showAuth(
      tester,
      client,
      const MediaQueryData(padding: safe, viewPadding: safe),
    );
    expect(tester.getSize(button), const Size.square(56));
    expect(
      tester.getBottomRight(button),
      Offset(screen.width - 20, screen.height - 24 - 14),
    );
    expect(
      button,
      paints
        ..circle(radius: 28, color: const Color(0xff229af0))
        ..line(
          p1: const Offset(21, 28),
          p2: const Offset(35, 28),
          strokeWidth: 2,
        ),
    );
    await showAuth(
      tester,
      client,
      const MediaQueryData(
        viewPadding: safe,
        viewInsets: EdgeInsets.only(bottom: 260),
      ),
    );
    expect(
      tester.getBottomRight(button),
      Offset(screen.width - 20, screen.height - 260 - 14),
    );
  });
  testWidgets('等待登录结果时保留读屏按钮，不再接受操作', (tester) async {
    final semantics = tester.ensureSemantics();
    final client = FakeClient()..pendingReply = Completer();
    await showAuth(
      tester,
      client,
      const MediaQueryData(disableAnimations: true),
    );
    await tester.tap(find.text(s('useEmail')));
    await tester.pump();
    final fields = find.byType(EditableText);
    await tester.enterText(fields.at(0), 'user@example.test');
    await tester.enterText(fields.at(1), 'password');
    final button = find.byKey(const ValueKey('auth_next'));
    await tester.tap(button);
    await tester.pump();
    final label = find.bySemanticsLabel(s('login'));
    expect(
      tester
          .getSemantics(label)
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isFalse,
    );
    expect(
      button,
      paints..arc(rect: const Rect.fromLTWH(19, 19, 18, 18), strokeWidth: 2),
    );
    await tester.tap(button);
    await tester.pump();
    expect(client.calls, ['emailLogin']);
    client.pendingReply!.complete({'token': 'test'});
    await tester.pumpAndSettle();
    expect(
      tester
          .getSemantics(label)
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isTrue,
    );
    semantics.dispose();
  });
  test('中文与英文包含相同文本键', () {
    expect(Strings.zh.keys.toSet(), Strings.en.keys.toSet());
  });
  test('验证码位移转换使用服务器尺寸并限制在拼图可移动范围内', () {
    final c = Challenge({
      'id': 'x',
      'master_image': 'AA==',
      'tile_image': 'AA==',
      'master_size': {'width': 300, 'height': 220},
      'tile_size': {'width': 67, 'height': 67},
      'tile_y': 120,
    }, false);
    expect(c.rawX(50, 150), closeTo(233 / 3, .001));
    expect(c.rawX(300, 150), 233);
    expect(c.rawX(-5, 150), 0);
  });
  testWidgets('验证码抓住滑块哪一点，移动时就保留哪一点', (tester) async {
    const png =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAAC0lEQVR4nGNgAAIAAAUAAXpeqz8AAAAASUVORK5CYII=';
    final challenge = Challenge({
      'id': 'x',
      'master_image': png,
      'tile_image': png,
      'master_size': {'width': 300, 'height': 220},
      'tile_size': {'width': 67, 'height': 67},
      'tile_y': 120,
    }, false);
    double x = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 288,
            child: StatefulBuilder(
              builder: (_, setState) => SliderPuzzle(
                challenge: challenge,
                x: x,
                strings: s,
                onChanged: (value) => setState(() => x = value),
              ),
            ),
          ),
        ),
      ),
    );
    final thumb = find.byType(TgIcon);
    final origin = tester.getCenter(thumb) + const Offset(13, 0);
    final mouse = await tester.startGesture(
      origin,
      kind: PointerDeviceKind.mouse,
    );
    await mouse.moveBy(const Offset(100, 0));
    await tester.pump();
    expect(tester.getCenter(thumb).dx, closeTo(origin.dx + 100 - 13, .01));
    expect(x, closeTo(233 * 100 / 240, .01));
    await mouse.moveBy(const Offset(160, 0));
    await tester.pump();
    expect(x, 233);
    await mouse.up();
  });
  test('注册必须有昵称，成功后回到真实登录而非伪造会话', () async {
    final fake = FakeClient();
    final auth = AuthController(fake, (_) async => fail('没有 token 不能进入主页'));
    auth.toggleRegistration();
    await auth.submit({'mobile': '13800138000', 'captcha': '123456'}, s);
    expect(fake.calls, isEmpty);
    expect(auth.error, s('nicknameRequired'));
    await auth.submit({
      'mobile': '13800138000',
      'captcha': '123456',
      'nickname': '测试',
    }, s);
    expect(fake.calls, ['registerPhone']);
    expect(auth.registering, isFalse);
    auth.dispose();
  });
  test('取消验证码或发码失败不会启动短信阶段和冷却', () async {
    final fake = FakeClient();
    final auth = AuthController(fake, (_) async {});
    addTearDown(auth.dispose);
    const number = '13800138000';
    expect(await auth.sendCode(number, s, () async => null), isFalse);
    expect(fake.calls, isEmpty);
    fake.requestError = const ClientError('network', '请求超时');
    expect(
      await auth.sendCode(number, s, () async => {'proof': 'test'}),
      isFalse,
    );
    expect(fake.calls, ['sendCode']);
    expect(auth.codePhone, isNull);
    expect(auth.cooldown, 0);
    expect(auth.error, s('network'));
  });
  test('手机号与邮箱的格式检查不接受空格或缺失域名', () async {
    final fake = FakeClient();
    final auth = AuthController(fake, (_) async {});
    expect(auth.validatePhone('13800138000', s), isNull);
    expect(auth.validatePhone('+8613800138000', s), isNull);
    auth.changeMode(LoginMode.email);
    await auth.submit({'email': 'a b@example.com', 'password': 'p'}, s);
    expect(fake.calls, isEmpty);
    await auth.submit({'email': 'a@example.com', 'password': 'p'}, s);
    expect(fake.calls, ['emailLogin']);
    auth.dispose();
  });
  testWidgets('描边标签不创建文字控件，点击边框仍能输入', (tester) async {
    final controller = TextEditingController();
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 280,
              child: TgOutlineField(controller: controller, label: '邮箱'),
            ),
          ),
        ),
      ),
    );
    expect(find.text('邮箱'), findsNothing);
    expect(find.bySemanticsLabel('邮箱'), findsOneWidget);
    final field = find.byType(TgOutlineField);
    final edit = find.byType(EditableText);
    expect(tester.getSize(field).height, 58);
    await tester.tapAt(tester.getTopLeft(field) + const Offset(6, 32));
    await tester.pump();
    expect(tester.widget<EditableText>(edit).focusNode.hasFocus, isTrue);
    await tester.enterText(edit, 'user@example.test');
    await tester.pump(const Duration(milliseconds: 350));
    expect(controller.text, 'user@example.test');
    expect(tester.getSize(field).height, 58);
    await tester.pumpWidget(const SizedBox());
    semantics.dispose();
    controller.dispose();
  });
  testWidgets('邮箱页沿用原版插画和间距，键盘不触发小屏布局', (tester) async {
    const size = Size(360, 720);
    const bars = EdgeInsets.only(top: 24, bottom: 24);
    const media = MediaQueryData(
      size: size,
      padding: bars,
      viewPadding: bars,
      disableAnimations: true,
    );
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final semantics = tester.ensureSemantics();
    final client = FakeClient();
    const mailAsset = 'assets/telegram/tsv_setup_mail.json';
    final composition = await tester.runAsync(
      () => AssetLottie(mailAsset).load(),
    );
    expect(composition?.duration, greaterThan(Duration.zero));
    await showAuth(tester, client, media);
    await tester.tap(find.text(s('useEmail')));
    await tester.pump();

    final art = find.byType(LottieBuilder);
    final title = find.text(s('emailLogin'));
    final intro = find.text('请输入云湖账号绑定的邮箱和密码。');
    final fields = find.byType(TgOutlineField);
    final illustration = tester.widget<LottieBuilder>(art);
    expect((illustration.lottie as AssetLottie).assetName, mailAsset);
    expect(illustration.repeat, isFalse);
    expect(illustration.animate, isFalse);
    expect(
      find.ancestor(
        of: art,
        matching: find.byWidgetPredicate(
          (widget) => widget is ExcludeSemantics && widget.excluding,
        ),
      ),
      findsOneWidget,
    );
    expect(tester.getSize(art), const Size.square(120));
    expect(tester.getTopLeft(art), const Offset(120, 54));
    expect(tester.getTopLeft(title).dy - tester.getBottomLeft(art).dy, 16);
    expect(tester.getTopLeft(intro).dy - tester.getBottomLeft(title).dy, 8);
    expect(
      tester.getTopLeft(fields.first).dy - tester.getBottomLeft(intro).dy,
      24,
    );
    expect(tester.getSize(fields.first).height, 58);
    expect(find.bySemanticsLabel(s('password')), findsOneWidget);

    const keyboard = 392.0;
    await showAuth(
      tester,
      client,
      media.copyWith(
        padding: const EdgeInsets.only(top: 24),
        viewInsets: const EdgeInsets.only(bottom: keyboard),
      ),
    );
    expect(art, findsOneWidget);
    await tester.ensureVisible(fields.last);
    await tester.pump();
    expect(
      tester.getBottomLeft(fields.last).dy,
      lessThanOrEqualTo(720 - keyboard),
    );
    expect(tester.getCenter(fields.last).dy, greaterThan(24));
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });
  testWidgets('邮箱插画在小屏和横屏手机上隐藏，在横屏平板上保留', (tester) async {
    const bars = EdgeInsets.only(top: 24, bottom: 24);
    const portrait = Size(360, 698);
    final client = FakeClient();
    addTearDown(() => tester.binding.setSurfaceSize(null));

    Future<void> resize(Size size) async {
      await tester.binding.setSurfaceSize(size);
      await showAuth(
        tester,
        client,
        MediaQueryData(
          size: size,
          viewPadding: bars,
          padding: bars,
          disableAnimations: true,
        ),
      );
    }

    await resize(portrait);
    await tester.tap(find.text(s('useEmail')));
    await tester.pump();
    final art = find.byType(LottieBuilder);
    expect(art, findsNothing);
    await resize(const Size(720, 360));
    expect(art, findsNothing);
    await resize(const Size(960, 720));
    expect(art, findsOneWidget);
  });
  testWidgets(
    'Android 登录页面按进退方向平移，离场输入框不能接收操作',
    (tester) async {
      const size = Size(360, 720);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final semantics = tester.ensureSemantics();
      await showAuth(tester, FakeClient(), const MediaQueryData(size: size));
      final phone = find.text(s('phoneLogin'));
      final email = find.text(s('emailLogin'));
      await tester.enterText(find.byType(EditableText), '13800138000');
      await tester.tap(find.text(s('useEmail')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.getCenter(phone).dx, closeTo(0, .01));
      expect(tester.getCenter(email).dx, closeTo(360, .01));
      expect(find.semantics.byLabel(s('phone')), findsNothing);
      expect(find.semantics.byLabel(s('login')), findsNothing);
      final outgoing = tester.widget<EditableText>(
        find.byType(EditableText).first,
      );
      expect(outgoing.readOnly, isTrue);
      expect(outgoing.autofillHints, isNull);
      await tester.pump(const Duration(milliseconds: 151));
      expect(phone, findsNothing);
      await tester.tap(find.text(s('usePhone')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.getCenter(phone).dx, closeTo(0, .01));
      expect(tester.getCenter(email).dx, closeTo(360, .01));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 500));
      expect(email, findsNothing);
      expect(find.semantics.byLabel(s('sendCode')), findsOneWidget);
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        '13800138000',
      );
      semantics.dispose();
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    'Windows 手机号和邮箱登录同样播放插画，且共用尺寸与顶边位置',
    (tester) async {
      const size = Size(960, 540);
      await tester.binding.setSurfaceSize(size);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      const phoneAsset = 'assets/telegram/phone_flash_call.json';
      final composition = await tester.runAsync(
        () => AssetLottie(phoneAsset).load(),
      );
      expect(composition?.duration, greaterThan(Duration.zero));
      await showAuth(tester, FakeClient(), const MediaQueryData(size: size));
      final art = find.byType(LottieBuilder);
      final phone = tester.widget<LottieBuilder>(art);
      expect((phone.lottie as AssetLottie).assetName, phoneAsset);
      expect(phone.animate, isTrue);
      expect(tester.getSize(art), const Size.square(120));
      final origin = tester.getTopLeft(art);
      await tester.tap(find.text(s('useEmail')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(tester.widget<LottieBuilder>(art).animate, isTrue);
      expect(tester.getSize(art), const Size.square(120));
      expect(tester.getTopLeft(art), origin);
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );
  testWidgets('短信页沿用原版插画尺寸，读屏能找到接收短信的号码', (tester) async {
    final semantics = tester.ensureSemantics();
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(disableAnimations: true),
          child: AuthSmsHeader(strings: s, phone: '13800138000'),
        ),
      ),
    );
    final illustration = find.byType(LottieBuilder);
    expect(tester.getSize(illustration), const Size(64, 64));
    expect(tester.widget<LottieBuilder>(illustration).animate, isFalse);
    expect(find.text('输入验证码'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('13800138000.*短信')), findsOneWidget);
    semantics.dispose();
  });
  testWidgets('账号状态改变时页面随之切换，中文登录界面不溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final controller = PreviewController();
    await tester.pumpWidget(YunhugramApp(controller: controller));
    expect(find.text('正在启动'), findsOneWidget);
    controller.enterLogin();
    await tester.pump();
    expect(find.text('手机号登录'), findsOneWidget);
    await tester.tap(find.text('使用邮箱登录'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('邮箱登录'), findsOneWidget);
    final email = find.byType(EditableText).first;
    await tester.enterText(email, 'draft@example.com');
    final focus = tester.widget<EditableText>(email).focusNode;
    final platform = tester.binding.platformDispatcher;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    platform.platformBrightnessTestValue = Brightness.dark;
    await tester.pump();

    final editor = tester.widget<EditableText>(email);
    final bars = tester
        .widget<AnnotatedRegion<SystemUiOverlayStyle>>(
          find.byType(AnnotatedRegion<SystemUiOverlayStyle>),
        )
        .value;
    expect(bars.statusBarColor, const Color(0xff181819));
    expect(bars.statusBarIconBrightness, Brightness.light);
    expect(editor.style.color, const Color(0xffffffff));
    expect(editor.selectionColor, const Color(0x5a62a9e3));
    expect(editor.controller.text, 'draft@example.com');
    expect(editor.focusNode, same(focus));
    expect(focus.hasFocus, isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });
}
