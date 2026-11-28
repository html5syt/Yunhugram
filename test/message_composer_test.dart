import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/page.dart';
import 'package:yunhugram/features/messages/wallpaper.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/composer.dart';

class _ChatClient implements CoreClient {
  _ChatClient({this.history = const []});

  final List<Map<String, dynamic>> history;
  final sent = <String>[];
  final response = Completer<Map<String, dynamic>>();

  @override
  Stream<Map<String, dynamic>> get updates => const Stream.empty();

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    if (type == 'sendMessage') {
      sent.add(args['text']! as String);
      return response.future;
    }
    return {'list': history, 'hasMore': false};
  }

  @override
  void dispose() {}
}

void main() {
  testWidgets('历史延伸到输入栏下方，键盘与草稿高度不改变壁纸的取样范围', (tester) async {
    final client = _ChatClient(
      history: [
        for (var id = 30; id > 0; id--)
          {
            'msgId': '$id',
            'msgSeq': id,
            if (id == 30) 'direction': 'right',
            'sendTimestampMs': DateTime(
              2026,
              1,
              2,
              12,
              id,
            ).millisecondsSinceEpoch,
            'recallTimestamp': 0,
            'contentType': 1,
            'content': {'text': '消息 $id'},
          },
      ],
    );
    final windowState = ValueNotifier((keyboard: 0.0, dark: false));
    addTearDown(windowState.dispose);
    await tester.pumpWidget(
      ValueListenableBuilder(
        valueListenable: windowState,
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: MessagePage(
            client: client,
            peer: Peer.fromJson({'chatId': 'a', 'chatType': 1, 'name': '好友'}),
            generation: 1,
            strings: const Strings(Locale('zh')),
          ),
        ),
        builder: (_, state, child) => MediaQuery(
          data: MediaQueryData(
            size: const Size(800, 600),
            padding: EdgeInsets.only(bottom: state.keyboard == 0 ? 24 : 0),
            viewPadding: const EdgeInsets.only(bottom: 24),
            viewInsets: EdgeInsets.only(bottom: state.keyboard),
            platformBrightness: state.dark ? Brightness.dark : Brightness.light,
            disableAnimations: true,
          ),
          child: child!,
        ),
      ),
    );
    await tester.pump();

    final wallpaper = find.byType(ChatWallpaper);
    final viewport = find.byType(CustomScrollView);
    final composer = find.byType(TgComposer);
    final input = find.byType(EditableText);
    final newest = find.byKey(const ValueKey('30'));
    final wallpaperRect = tester.getRect(wallpaper);
    final composerBox = tester.renderObject(composer);
    final screenBottom =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    expect(wallpaperRect.bottom, screenBottom);
    expect(tester.getRect(viewport).bottom, screenBottom);
    expect(tester.getRect(composer).bottom, screenBottom - 24);
    expect(tester.getRect(newest).bottom, tester.getRect(composer).top - 7);

    await tester.showKeyboard(input);
    windowState.value = (keyboard: 180, dark: false);
    await tester.pump();
    expect(tester.getRect(wallpaper), wallpaperRect);
    expect(tester.getRect(viewport).bottom, screenBottom - 180);
    expect(tester.getRect(composer).bottom, screenBottom - 180);
    final singleLine = tester.getRect(composer);
    await tester.enterText(input, '第一行\n第二行\n第三行');
    await tester.pump();
    final multipleLines = tester.getRect(composer);
    expect(multipleLines.top, lessThan(singleLine.top));
    expect(multipleLines.bottom, singleLine.bottom);
    expect(tester.getRect(newest).bottom, multipleLines.top - 7);

    final drag = await tester.startGesture(
      tester.getCenter(viewport) - const Offset(0, 80),
    );
    await drag.moveBy(const Offset(0, 38));
    await tester.pump();
    expect(tester.getRect(newest).bottom, greaterThan(multipleLines.top));
    expect(tester.getRect(composer), multipleLines);
    await drag.cancel();
    await tester.pump(const Duration(milliseconds: 500));
    final editor = tester.widget<EditableText>(input);
    editor.controller.selection = const TextSelection(
      baseOffset: 0,
      extentOffset: 2,
    );
    final draft = editor.controller.value;
    final scroll = tester
        .state<ScrollableState>(find.byType(Scrollable).first)
        .position;
    final pixels = scroll.pixels;
    final bubble = tester.renderObject(newest);
    expect(bubble.isRepaintBoundary, isTrue);
    windowState.value = (keyboard: 180, dark: true);
    await tester.pump();
    final nightEditor = tester.widget<EditableText>(input);
    expect(nightEditor.style.color, const Color(0xffffffff));
    expect(nightEditor.controller, same(editor.controller));
    expect(nightEditor.controller.value, draft);
    expect(nightEditor.focusNode.hasFocus, isTrue);
    expect(scroll.pixels, pixels);
    expect(tester.renderObject(newest), same(bubble));
    expect(bubble.isRepaintBoundary, isFalse);
    expect(tester.getRect(wallpaper), wallpaperRect);

    windowState.value = (keyboard: 0, dark: false);
    await tester.pump();
    expect(tester.getRect(wallpaper), wallpaperRect);
    expect(tester.getRect(composer).bottom, screenBottom - 24);
    expect(tester.renderObject(composer), same(composerBox));
    expect(bubble.isRepaintBoundary, isTrue);
  });

  testWidgets(
    '键盘和发送键共用发送逻辑，不重复发送或清空下一条',
    (tester) async {
      final semantics = tester.ensureSemantics();
      final client = _ChatClient();
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: MessagePage(
              client: client,
              peer: Peer.fromJson({'chatId': 'a', 'chatType': 1, 'name': '好友'}),
              generation: 1,
              strings: const Strings(Locale('zh')),
            ),
          ),
        ),
      );
      await tester.pump();
      final input = find.byType(EditableText);
      final send = find.bySemanticsLabel('发送');
      final editor = tester.widget<EditableText>(input);
      final desktop = defaultTargetPlatform == TargetPlatform.windows;
      expect(editor.maxLines, desktop ? null : 6);
      expect(send, findsNothing);
      await tester.enterText(input, '  ');
      expect(send, findsNothing);
      await tester.enterText(input, '第一条');
      await tester.pump();
      expect(send, findsOneWidget);
      expect(tester.widget<EditableText>(input), same(editor));
      if (!desktop) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        expect(client.sent, isEmpty);
      }
      await tester.tap(send);
      expect(client.sent, ['第一条']);
      await tester.enterText(input, '下一条');
      if (desktop) {
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      } else {
        await tester.tap(send);
      }
      expect(client.sent, ['第一条']);
      client.response.complete({});
      await tester.pump();
      expect(editor.controller.text, '下一条');
      semantics.dispose();
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );
}
