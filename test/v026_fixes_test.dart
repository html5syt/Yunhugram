import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/bots/bot_menu_button.dart';
import 'package:yunhugram/features/messages/bots/slash_command_bar.dart';
import 'package:yunhugram/features/messages/media/viewer_chrome.dart';
import 'package:yunhugram/features/messages/page.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/theme/theme.dart';

class _CommandFakeClient implements CoreClient {
  final _updates = StreamController<Map<String, dynamic>>.broadcast();

  @override
  Stream<Map<String, dynamic>> get updates => _updates.stream;

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async => switch (type) {
    'getMessages' => {'list': <Map<String, dynamic>>[], 'hasMore': false},
    'getLocalMessages' => {'list': <Map<String, dynamic>>[]},
    'getChatBoard' => {'boards': <Map<String, dynamic>>[]},
    'getGroupInfo' => {
      'group': {
        'groupId': '302671516',
        'name': 'Yunhugram - 用户群',
        'headcount': 7,
        'permissionLevel': 100,
      },
    },
    'getBotCommands' => {
      'commands': [
        {
          'id': 1055,
          'kind': 5,
          'name': '设置看板',
          'description': '设置看板',
          'botName': '群看板机器人',
          'hint': '',
          'defaultText': '',
          'form': '[]',
        },
        {
          'id': 1056,
          'kind': 2,
          'name': '取消看板',
          'description': '取消看板',
          'botName': '群看板机器人',
          'hint': '',
          'defaultText': '',
          'form': '',
        },
      ],
    },
    _ => const {},
  };

  @override
  Future<void> dispose() => _updates.close();
}

Widget _wrap(Widget child, {required Size size}) => MediaQuery(
  data: MediaQueryData(size: size, disableAnimations: true),
  child: Directionality(
    textDirection: TextDirection.ltr,
    child: TgTheme(
      palette: TgTheme.night,
      child: Navigator(
        onGenerateRoute: (_) => PageRouteBuilder<void>(
          pageBuilder: (_, _, _) => child,
        ),
      ),
    ),
  ),
);

void main() {
  final strings = Strings(const Locale('zh'));
  final groupPeer = Peer(
    id: '302671516',
    type: 2,
    name: 'Yunhugram - 用户群',
    avatar: '',
  );

  testWidgets('桌面端竖屏与横屏群聊均正常显示 / 菜单按钮与 / 候选面板', (tester) async {
    final client = _CommandFakeClient();
    addTearDown(client.dispose);

    // 1. 桌面端竖屏状态（宽 420）
    await tester.binding.setSurfaceSize(const Size(420, 780));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _wrap(
        MessagePage(
          client: client,
          peer: groupPeer,
          generation: 1,
          strings: strings,
        ),
        size: const Size(420, 780),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(BotMenuButton), findsOneWidget);

    await tester.enterText(find.byType(EditableText), '/');
    await tester.pumpAndSettle();
    expect(find.byType(ChatSlashCommandBar), findsOneWidget);
    expect(find.text('/设置看板'), findsOneWidget);

    // 2. 桌面端横屏状态（宽 1100）
    await tester.binding.setSurfaceSize(const Size(1100, 720));
    await tester.pumpWidget(
      _wrap(
        MessagePage(
          key: const ValueKey('landscape_page'),
          client: client,
          peer: groupPeer,
          generation: 1,
          strings: strings,
        ),
        size: const Size(1100, 720),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DesktopBotCommandButton), findsOneWidget);

    await tester.enterText(find.byType(EditableText), '/取消');
    await tester.pumpAndSettle();
    expect(find.text('/取消看板'), findsOneWidget);
  });

  testWidgets('桌面端全屏视频查看器无边距纯黑背景，控制栏隐藏时自动隐去关闭键，Esc 先退出全屏', (tester) async {
    var escaped = false;
    var closed = false;
    await tester.binding.setSurfaceSize(const Size(1280, 720));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      _wrap(
        ChatMediaViewer(
          strings: strings,
          title: '测试视频',
          controlsVisible: false,
          immersive: true,
          fullscreen: true,
          onEscape: () => escaped = true,
          onClose: () => closed = true,
          child: const SizedBox.expand(),
        ),
        size: const Size(1280, 720),
      ),
    );
    await tester.pumpAndSettle();

    final opacityWidgets = tester
        .widgetList<AnimatedOpacity>(find.byType(AnimatedOpacity))
        .toList();
    expect(opacityWidgets, isNotEmpty);
    expect(opacityWidgets.every((w) => w.opacity == 0), isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(escaped, isTrue);
    expect(closed, isFalse);
  });
}
