import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/page.dart';
import 'package:yunhugram/l10n/strings.dart';

class _ChatClient implements CoreClient {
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
    return {'list': [], 'hasMore': false};
  }

  @override
  void dispose() {}
}

void main() {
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
      expect(editor.maxLines, 6);
      expect(send, findsNothing);
      await tester.enterText(input, '  ');
      expect(send, findsNothing);
      await tester.enterText(input, '第一条');
      await tester.pump();
      expect(send, findsOneWidget);
      expect(tester.widget<EditableText>(input), same(editor));
      final desktop = defaultTargetPlatform == TargetPlatform.windows;
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      if (!desktop) {
        expect(client.sent, isEmpty);
        await tester.tap(send);
      }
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
