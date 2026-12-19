import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/emoji/data.dart';
import 'package:yunhugram/features/messages/emoji/preferences.dart';
import 'package:yunhugram/features/messages/emoji/row.dart';
import 'package:yunhugram/features/messages/emoji/search.dart';
import 'package:yunhugram/features/messages/emoji/search_field.dart';
import 'package:yunhugram/features/messages/mention_bar.dart';
import 'package:yunhugram/features/messages/page.dart';
import 'package:yunhugram/features/messages/wallpaper/wallpaper.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/button.dart';
import 'package:yunhugram/ui/composer/composer.dart';

class _ChatClient implements CoreClient {
  _ChatClient({this.history = const [], this.commands = const []});

  final List<Map<String, dynamic>> history;
  final List<Map<String, dynamic>> commands;
  final sent = <String>[];
  final commandIds = <int?>[];
  final response = Completer<Map<String, dynamic>>();

  @override
  Stream<Map<String, dynamic>> get updates => const Stream.empty();

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async {
    if (type == 'getBotCommands') return {'commands': commands};
    if (type == 'getGroupMembers') {
      return {
        'members': [
          {
            'userInfo': {
              'userId': '7058262',
              'name': '风铃',
              'avatarUrl': '',
            },
          },
          {
            'userInfo': {
              'userId': '3049330',
              'name': '云湖测试员',
              'avatarUrl': '',
            },
          },
        ],
        'hasMore': false,
      };
    }
    if (type == 'sendMessage') {
      commandIds.add(args['commandId'] as int?);
      sent.add(args['text']! as String);
      return response.future;
    }
    return {'list': history, 'hasMore': false};
  }

  @override
  void dispose() {}
}

void main() {
  testWidgets('表情面板使用原版表情替换选区并整字退格', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    FlutterSecureStorage.setMockInitialValues({});
    final data = await tester.runAsync(() async {
      final data = await ChatEmojiData.load();
      await ChatEmojiPreferences.instance.load(data);
      return data;
    });
    final emoji = data!.symbols[data.recent.first];
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(360, 720),
          disableAnimations: true,
        ),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: MessagePage(
            client: _ChatClient(),
            peer: const Peer(id: 'friend', type: 1, name: '好友'),
            generation: 1,
            strings: const Strings(Locale('zh')),
          ),
        ),
      ),
    );
    final editor = tester.widget<EditableText>(find.byType(EditableText));
    editor.controller.value = const TextEditingValue(
      text: 'abc',
      selection: TextSelection(baseOffset: 1, extentOffset: 2),
    );
    await tester.tap(
      find.byWidgetPredicate(
        (widget) => widget is TgButton && widget.label == '表情',
      ),
    );
    await tester.pumpAndSettle();
    final firstRow = find.byType(ChatEmojiRow).first;
    final cell = tester.widget<ChatEmojiRow>(firstRow).cell;
    await tester.tapAt(
      tester.getTopLeft(firstRow) + Offset(cell / 2, cell / 2),
    );
    expect(editor.controller.text, 'a${emoji}c');
    await tester.pumpAndSettle();
    expect(editor.controller.selection.baseOffset, 1 + emoji.length);
    final search = find.descendant(
      of: find.byType(ChatEmojiSearchField),
      matching: find.byType(EditableText),
    );
    await tester.tap(search);
    await tester.pump();
    expect(tester.widget<EditableText>(search).focusNode.hasFocus, isTrue);
    await tester.enterText(search, '\u{1f44d}\u{1f3fd}');
    await tester.pumpAndSettle();
    final result = tester.widget<ChatEmojiRow>(find.byType(ChatEmojiRow));
    expect(data.symbols[result.ids.single], '\u{1f44d}\u{1f3fd}');
    await tester.tapAt(
      tester.getTopLeft(find.byType(ChatEmojiRow)) + Offset(cell / 2, cell / 2),
    );
    await tester.pumpAndSettle();
    expect(editor.controller.text, 'a$emoji\u{1f44d}\u{1f3fd}c');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(search).controller.text, isEmpty);
    final back = find.byWidgetPredicate(
      (widget) => widget is TgButton && widget.label == '删除上一个字符',
    );
    await tester.tap(back);
    await tester.pump();
    expect(editor.controller.text, 'a${emoji}c');
    await tester.tap(back);
    await tester.pump();
    expect(editor.controller.text, 'ac');
    expect(tester.takeException(), isNull);
  });

  test('按中英文短名检索表情', () async {
    final data = await ChatEmojiData.load();
    final zh = await ChatEmojiSearch.load('zh');
    final en = await ChatEmojiSearch.load('en');
    final dog = data.symbols.indexOf('\u{1f436}');
    expect(zh.find('\u72d7\u8138'), contains(dog));
    expect(en.find(' Dog Face '), contains(dog));
    expect(en.find('invalidquery'), isEmpty);
  });

  testWidgets('选择普通机器人指令后按原编号发送输入内容', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();
    final client = _ChatClient(
      commands: const [
        {
          'id': 42,
          'kind': 1,
          'name': 'weather',
          'description': '查天气',
          'botName': '',
          'hint': '城市',
          'defaultText': '上海',
          'form': '',
        },
      ],
    )..response.complete({});
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xff229af0),
        builder: (_, child) => MediaQuery(
          data: const MediaQueryData(
            size: Size(800, 600),
            disableAnimations: true,
          ),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: child!,
          ),
        ),
        onGenerateRoute: (_) => PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => MessagePage(
            client: client,
            peer: const Peer(id: 'bot', type: 3, name: '机器人'),
            generation: 1,
            strings: const Strings(Locale('zh')),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('指令菜单'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('/weather'));
    await tester.pumpAndSettle();
    final editor = find.byType(EditableText);
    expect(tester.widget<EditableText>(editor).controller.text, '上海');
    await tester.enterText(editor, '杭州');
    await tester.pump();
    await tester.tap(find.bySemanticsLabel('发送'));
    await tester.pumpAndSettle();
    expect(client.commandIds, [42]);
    expect(client.sent, ['杭州']);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets('历史延伸到输入栏下方，键盘与草稿高度不改变壁纸的取样范围', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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
            size: const Size(360, 720),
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
    await drag.moveBy(const Offset(0, 20));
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
      final desktop = defaultTargetPlatform == TargetPlatform.windows;
      final client = _ChatClient();
      await tester.pumpWidget(
        MediaQuery(
          data: MediaQueryData(
            size: desktop ? const Size(1000, 680) : const Size(360, 720),
            disableAnimations: true,
          ),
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

  testWidgets('Item 7: 群聊输入 @ 时左侧显示群昵称、右侧显示成员编号', (tester) async {
    final client = _ChatClient();
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    Peer? picked;

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(900, 600), disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ChatMentionBar(
              client: client,
              groupId: 'g1',
              controller: controller,
              desktop: true,
              onPick: (member, _, _) => picked = member,
            ),
          ),
        ),
      ),
    );

    controller.value = const TextEditingValue(
      text: '@fen',
      selection: TextSelection.collapsed(offset: 4),
    );
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pump();

    final nickFinder = find.text('风铃');
    final idFinder = find.text('7058262');
    expect(nickFinder, findsOneWidget);
    expect(idFinder, findsOneWidget);
    expect(find.text('云湖测试员'), findsOneWidget);
    expect(find.text('3049330'), findsOneWidget);

    final nickRect = tester.getRect(nickFinder);
    final idRect = tester.getRect(idFinder);
    expect(nickRect.right, lessThan(idRect.left));

    await tester.tap(nickFinder);
    await tester.pump();
    expect(picked?.name, '风铃');
    expect(picked?.id, '7058262');
  });
}
