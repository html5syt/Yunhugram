import 'dart:ui' show PictureRecorder;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/bubbles/bubble.dart';
import 'package:yunhugram/features/messages/attachment_kind.dart';
import 'package:yunhugram/features/messages/info/group_roles.dart';
import 'package:yunhugram/features/messages/bubbles/inline_action.dart';
import 'package:yunhugram/features/messages/info/member_actions.dart';
import 'package:yunhugram/features/messages/message.dart';
import 'package:yunhugram/features/messages/wallpaper/wallpaper.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/controls/list_cell.dart';
import 'package:yunhugram/ui/theme/preferences.dart';
import 'package:yunhugram/ui/theme/theme.dart';
import 'package:yunhugram/ui/painting/text_layout.dart';

Widget _frame(Widget child, {double scale = 1}) => Directionality(
  textDirection: TextDirection.ltr,
  child: MediaQuery(
    data: MediaQueryData(textScaler: TextScaler.linear(scale)),
    child: Align(alignment: Alignment.topLeft, child: child),
  ),
);

ChatMessage _message(
  String sender,
  String text,
  DateTime at, {
  bool outgoing = false,
}) => parseChatMessage({
  'msgId': 'm',
  'msgSeq': 1,
  'sendTimestampMs': at.millisecondsSinceEpoch,
  'sender': {'chatId': sender, 'name': '测试'},
  'direction': outgoing ? 'right' : 'left',
  'contentType': 1,
  'content': {'text': text},
  'recallTimestamp': 0,
});

void main() {
  test('附件地址只接受云湖 HTTPS 分发地址或存储键', () {
    final photo = ChatAttachmentKind.image;
    expect(
      photo.resolve('group/a b.png').toString(),
      'https://chat-img.jwznb.com/group/a%20b.png',
    );
    expect(photo.resolve('//example.com/photo.png'), isNull);
    expect(photo.resolve('https://example.com/photo.png'), isNull);
    expect(photo.resolve('file:///test.png'), isNull);
  });

  test('群主优先于管理员，自定义标签不会提升权限', () {
    final roles = GroupRoles({
      'owner': 'a',
      'admin': ['a', 'b'],
    });
    expect(roles.title('a', false), 'groupOwner');
    expect(roles.title('b', false), 'groupAdmin');
    expect(roles.title('c', true), 'groupMember');
    expect(roles.title('c', false), isNull);
  });

  test('只有群主和管理员能操作其他普通成员', () {
    Peer peer(String id, int role) =>
        Peer.fromJson({'chatId': id, 'chatType': 1, 'permissionLevel': role});
    expect(canManageMember(2, 'me', peer('other', 0)), isTrue);
    expect(canManageMember(100, 'me', peer('other', 2)), isFalse);
    expect(canManageMember(2, 'me', peer('me', 0)), isFalse);
    expect(canManageMember(0, 'me', peer('other', 0)), isFalse);
  });

  testWidgets('自绘键盘按下实际按钮，过滤不安全链接', (tester) async {
    final rows = parseInlineActions(
      '[[{"text":"选择","actionType":3,"value":"x"},'
      '{"text":"链接","actionType":1,"url":"javascript:alert(1)"}]]',
    );
    expect(rows.single, hasLength(1));
    String? selected;
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(
      _frame(
        MessageBubble(
          data: _message('a', '消息', DateTime(2026)),
          strings: Strings(const Locale('zh')),
          group: false,
          actions: rows,
          onAction: (action) async {
            selected = action.value;
          },
        ),
      ),
    );
    final button = find.semantics.byLabel('选择').evaluate().single;
    await tester.tapAt(button.rect.center);
    await tester.pumpAndSettle();
    handle.dispose();
    expect(selected, 'x');
  });

  testWidgets('过长标题在 16dp 内渐隐，日夜共用文字位置', (tester) async {
    await tester.runAsync(() async {
      final line = TgTextLayout.fadingLine();
      addTearDown(line.dispose);
      line.layout('XXXXXXXXXXXX', const TextStyle(fontSize: 10), (
        scale: TextScaler.noScaling,
        direction: TextDirection.ltr,
        locale: null,
      ), 80);
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder);
      line.paint(canvas, const Offset(4, 0), color: const Color(0xff000000));
      line.paint(canvas, const Offset(4, 10), color: const Color(0xffffffff));
      final picture = recorder.endRecording();
      addTearDown(picture.dispose);
      final image = await picture.toImage(90, 20);
      addTearDown(image.dispose);
      final bytes = (await image.toByteData())!;
      int pixel(int x, int y, int channel) =>
          bytes.getUint8((y * 90 + x) * 4 + channel);
      for (final y in [5, 15]) {
        expect(pixel(66, y, 3), 255);
        expect(pixel(76, y, 3), closeTo(120, 4));
        expect(pixel(85, y, 3), 0);
      }
      expect(pixel(76, 5, 0), 0);
      expect(pixel(76, 15, 0), pixel(76, 15, 3));
    });
  });

  testWidgets('壁纸换色在半秒后停止，并遵守系统的关闭动画设置', (tester) async {
    final updates = ValueNotifier(0);
    addTearDown(updates.dispose);
    Future<void> mount({required bool disableAnimations}) => tester.pumpWidget(
      MediaQuery(
        data: MediaQueryData(disableAnimations: disableAnimations),
        child: ChatWallpaper(updates: updates, child: const SizedBox.shrink()),
      ),
    );

    await mount(disableAnimations: false);
    updates.value++;
    expect(tester.binding.transientCallbackCount, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 499));
    updates.value++;
    await tester.pump(const Duration(milliseconds: 2));
    expect(tester.binding.transientCallbackCount, 0);

    await mount(disableAnimations: true);
    updates.value++;
    expect(tester.binding.transientCallbackCount, 0);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('叶子对话行保留点击、长按、读屏语义和 Android 行高', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final semantics = tester.ensureSemantics();
    var taps = 0, holds = 0;
    await tester.pumpWidget(
      _frame(
        SizedBox(
          width: 320,
          child: TgListCell(
            id: '42',
            title: 'Alice',
            subtitle: 'Hello',
            unread: 2,
            onTap: () => taps++,
            onLongPress: () => holds++,
          ),
        ),
      ),
    );
    final row = find.byType(TgListCell);
    expect(tester.getSize(row).height, 70);
    final data = tester.getSemantics(row).getSemanticsData();
    expect(data.label, 'Alice, Hello, 2');
    expect(data.hasAction(SemanticsAction.tap), isTrue);
    expect(data.hasAction(SemanticsAction.longPress), isTrue);
    await tester.tap(row);
    await tester.longPress(row);
    expect((taps, holds), (1, 1));
    semantics.dispose();
  });

  testWidgets('窄栏下时间另起一行；试测不会污染实际气泡布局', (tester) async {
    final data = _message('42', 'Hello world', DateTime(2026, 1, 1, 12));
    final bubble = MessageBubble(
      data: data,
      strings: const Strings(Locale('en')),
      group: false,
      joinAbove: false,
      joinBelow: false,
    );
    await tester.pumpWidget(_frame(SizedBox(width: 360, child: bubble)));
    final finder = find.byWidget(bubble);
    final wide = tester.getSize(finder).height;
    final box = tester.renderObject<RenderBox>(finder);
    final narrow = box.getDryLayout(const BoxConstraints.tightFor(width: 130));
    expect(narrow.height, greaterThan(wide));
    box.markNeedsPaint();
    await tester.pump();
    expect(tester.getSize(finder).height, wide);
    await tester.pumpWidget(
      _frame(SizedBox(width: 130, child: bubble), scale: 1.6),
    );
    expect(tester.getSize(finder).height, greaterThan(narrow.height));
    expect(tester.takeException(), isNull);
  });

  testWidgets('桌面气泡换色不改尺寸，宽栏改从左边绘制', (tester) async {
    tester.view.physicalSize = const Size(1024, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final data = _message('42', 'Hi', DateTime(2026, 1, 1, 12), outgoing: true);
    final bubble = MessageBubble(
      data: data,
      strings: const Strings(Locale('en')),
      group: false,
      desktop: true,
      desktopTime: '12:00',
    );
    Future<void> mount(
      double width,
      TgPalette palette, {
      bool alignLeftWide = false,
    }) => tester.pumpWidget(
      _frame(
        TgPreferences(
          data: TgPreferencesData(alignMessagesLeftWide: alignLeftWide),
          child: TgTheme(
            palette: palette,
            child: SizedBox(width: width, child: bubble),
          ),
        ),
      ),
    );
    final row = find.byWidget(bubble);
    Rect shape(Color fill) {
      final canvas = TestRecordingCanvas();
      tester
          .renderObject<RenderBox>(row)
          .paint(TestRecordingPaintingContext(canvas), Offset.zero);
      final draw = canvas.invocations
          .lastWhere((call) => call.invocation.memberName == #drawRRect)
          .invocation;
      final args = draw.positionalArguments;
      expect((args[1] as Paint).color.toARGB32(), fill.toARGB32());
      return (args[0] as RRect).outerRect;
    }

    await mount(600, TgTheme.day);
    final box = tester.renderObject<RenderBox>(row);
    final height = box.size.height;
    expect(shape(const Color(0xffeffdde)).right, 584);
    await mount(600, TgTheme.night);
    expect(tester.renderObject(row), same(box));
    expect(box.size.height, height);
    expect(shape(const Color(0xff2b5278)).right, 584);
    await mount(900, TgTheme.night, alignLeftWide: false);
    expect(shape(const Color(0xff2b5278)).right, 884);
    await mount(900, TgTheme.night, alignLeftWide: true);
    expect(shape(const Color(0xff2b5278)).left, 56);
  });

  test('群聊只连接同一发送者的同日邻居', () {
    final first = _message('42', 'a', DateTime(2026, 1, 1, 23, 58));
    final second = _message('42', 'b', DateTime(2026, 1, 1, 23, 59));
    final third = _message('12', 'c', DateTime(2026, 1, 1, 23, 59));
    final fourth = _message('42', 'd', DateTime(2026, 1, 2, 0, 1));
    expect(joinsMessage(first, second, group: true), isTrue);
    expect(joinsMessage(first, third, group: true), isFalse);
    expect(joinsMessage(first, fourth, group: true), isFalse);
    final newer = _message('42', 'e', DateTime(2026, 1, 1, 22, 15));
    final almost = _message('42', 'a', DateTime(2026, 1, 1, 22, 0, 1));
    final boundary = _message('42', 'a', DateTime(2026, 1, 1, 22));
    expect(joinsMessage(almost, newer, group: true), isFalse);
    expect(joinsMessage(almost, newer, group: true, desktop: true), isTrue);
    expect(joinsMessage(boundary, newer, group: true, desktop: true), isFalse);
  });
}
