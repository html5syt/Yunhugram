import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/features/messages/bubbles/bubble.dart';
import 'package:yunhugram/features/messages/media/page.dart';
import 'package:yunhugram/features/messages/media/transfer.dart';
import 'package:yunhugram/features/messages/media/viewer_chrome.dart';
import 'package:yunhugram/features/messages/message.dart';
import 'package:yunhugram/l10n/strings.dart';

ChatMessage parse(int kind, Map<String, Object> content) => parseChatMessage({
  'msgId': '1',
  'msgSeq': 1,
  'contentType': kind,
  'sendTimestampMs': 1700000000000,
  'recallTimestamp': 0,
  'content': content,
});

void main() {
  test('照片支持云湖分流地址和旧消息图片字段，文件保留签名', () {
    final photo = parse(2, {
      'image': 'https://chat-img3.jwznb.com/a.webp',
      'width': 3,
      'height': 4,
    });
    expect(photo.media!.uri!.host, 'chat-img3.jwznb.com');
    expect(photo.media!.aspect, .75);
    final file = parse(4, {
      'fileName': r'..\archives\a.zip',
      'fileUrl': 'https://chat-storage1.jwznb.com/a.zip?token=test%2B1',
    });
    expect(file.media!.uri!.query, 'token=test%2B1');
    expect(chatMediaFilename(file.media!), '_archives_a.zip');
    final relative = parse(4, {
      'fileUrl': 'upload/a.zip?token=test%2B1',
      'fileName': '${'文件' * 120}.zip',
    }).media!;
    expect(relative.uri!.query, 'token=test%2B1');
    expect(chatMediaFilename(relative), endsWith('.zip'));
    expect(
      parse(2, {'imageUrl': 'https://chat-img.jwznb.com.invalid/a'}).media!.uri,
      isNull,
    );
  });

  testWidgets(
    'Android 照片从更多菜单保存到相册',
    (tester) async {
      tester.view.physicalSize = const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var saved = false;
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xffffffff),
          home: ChatMediaViewer(
            strings: const Strings(Locale('zh')),
            title: '发送者',
            subtitle: '今天 12:00',
            photoMenu: true,
            onDownload: () => saved = true,
            child: const SizedBox.expand(),
          ),
          pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
            settings: settings,
            pageBuilder: (context, _, _) => builder(context),
          ),
        ),
      );
      expect(find.text('发送者'), findsOneWidget);
      expect(find.bySemanticsLabel('下载'), findsNothing);
      await tester.tap(find.bySemanticsLabel('更多'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存到相册'));
      await tester.pumpAndSettle();
      expect(saved, isTrue);
    },
    variant: const TargetPlatformVariant({TargetPlatform.android}),
  );

  testWidgets(
    '压缩包可从文件气泡进入应用内下载页',
    (tester) async {
      final desktop = defaultTargetPlatform == TargetPlatform.windows;
      tester.view.physicalSize = desktop
          ? const Size(1000, 680)
          : const Size(360, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const strings = Strings(Locale('zh'));
      final file = parse(4, {
        'fileName': 'a.zip',
        'fileUrl': 'a.zip',
        'fileSize': 1024,
      });
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xffffffff),
          home: Builder(
            builder: (context) => Center(
              child: MessageBubble(
                data: file,
                strings: strings,
                group: false,
                onMedia: (_) {
                  openChatMedia(context, strings, file.media!);
                },
              ),
            ),
          ),
          pageRouteBuilder: <T>(settings, builder) => PageRouteBuilder<T>(
            settings: settings,
            pageBuilder: (context, _, _) => builder(context),
          ),
        ),
      );
      final bubble = find.byType(MessageBubble);
      await tester.tapAt(tester.getTopLeft(bubble) + const Offset(45, 30));
      await tester.pumpAndSettle();
      if (defaultTargetPlatform == TargetPlatform.windows) {
        expect(find.bySemanticsLabel('关闭'), findsOneWidget);
        expect(find.text('另存为'), findsOneWidget);
      } else {
        expect(find.text('保存到本地'), findsOneWidget);
      }
      expect(find.text('使用外部程序打开'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('使用外部程序打开'), findsNothing);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.windows,
    }),
  );
}
