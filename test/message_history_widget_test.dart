import 'dart:ui' show FragmentProgram;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/models.dart';
import 'package:yunhugram/features/messages/controller.dart';
import 'package:yunhugram/features/messages/history/history.dart';
import 'package:yunhugram/features/messages/history/history_sliver.dart';
import 'package:yunhugram/features/messages/history/history_top_layer.dart';
import 'package:yunhugram/features/messages/wallpaper/wallpaper.dart';
import 'package:yunhugram/features/messages/wallpaper/wallpaper_edge_fade.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/theme/theme.dart';

class _PagedHistory implements CoreClient {
  @override
  Stream<Map<String, dynamic>> get updates => const Stream.empty();

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async => switch (args['before']) {
    null => {
      'list': [_message(3, 2)],
      'hasMore': true,
    },
    '3' => {
      'list': [_message(2, 2)],
      'hasMore': true,
    },
    _ => {
      'list': [_message(1, 1)],
      'hasMore': false,
    },
  };

  @override
  void dispose() {}
}

class _LongHistory implements CoreClient {
  @override
  Stream<Map<String, dynamic>> get updates => const Stream.empty();

  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async => {
    'list': [for (var id = 36; id > 0; id--) _message(id, id > 18 ? 21 : 2)],
    'hasMore': false,
  };

  @override
  void dispose() {}
}

Map<String, dynamic> _message(int id, int day) => {
  'msgId': '$id',
  'msgSeq': id,
  'sendTimestampMs': DateTime(2020, 1, day, 10, id).millisecondsSinceEpoch,
  'recallTimestamp': 0,
  'sender': {'chatId': '42', 'name': 'Alice'},
  'contentType': 1,
  'content': {'text': '消息 $id'},
};

void main() {
  testWidgets('同日翻页不重复显示日期，跨日日期位于当天消息上方', (tester) async {
    final model = MessageController(
      _PagedHistory(),
      Peer.fromJson({'chatId': 'a', 'chatType': 1, 'name': '好友'}),
      1,
    );
    addTearDown(model.dispose);
    final semantics = tester.ensureSemantics();
    await model.load();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: MessageHistory(
            model: model,
            strings: const Strings(Locale('zh')),
            group: false,
          ),
        ),
      ),
    );
    final newest = find.byKey(const ValueKey('3'));
    final sameDay = find.bySemanticsLabel('2020年1月2日');
    final earlierDay = find.bySemanticsLabel('2020年1月1日');
    final position = tester.getBottomLeft(newest);
    final renderObject = tester.renderObject(newest);
    expect(sameDay, findsOneWidget);

    final dateRenderObject = tester.renderObject(sameDay);
    await model.load(older: true);
    await tester.pump();
    expect(sameDay, findsOneWidget);
    expect(tester.renderObject(sameDay), same(dateRenderObject));
    expect(
      tester.getTopLeft(sameDay).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('2'))).dy),
    );

    await model.load(older: true);
    await tester.pump();
    expect(
      tester.getTopLeft(earlierDay).dy,
      lessThan(tester.getTopLeft(find.byKey(const ValueKey('1'))).dy),
    );
    expect(
      tester.getTopLeft(find.byKey(const ValueKey('1'))).dy,
      lessThan(tester.getTopLeft(sameDay).dy),
    );
    expect(tester.getBottomLeft(newest), position);
    expect(tester.renderObject(newest), same(renderObject));
    semantics.dispose();
  });

  testWidgets('普通日期和浮动日期按位置取色，顶部渐隐先于浮动日期绘制', (tester) async {
    final updates = ValueNotifier(0);
    addTearDown(updates.dispose);
    final model = MessageController(
      _LongHistory(),
      Peer.fromJson({'chatId': 'a', 'chatType': 1, 'name': '好友'}),
      1,
    );
    addTearDown(model.dispose);
    await model.load();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 320,
              height: 360,
              child: ChatWallpaper(
                updates: updates,
                child: Column(
                  children: [
                    Expanded(
                      child: MessageHistory(
                        model: model,
                        strings: const Strings(Locale('zh')),
                        group: false,
                        topObstruction: 56,
                      ),
                    ),
                    const SizedBox(height: 56),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final wallpaper = find.byType(ChatWallpaper);
    await tester.runAsync(() async {
      await FragmentProgram.fromAsset(WallpaperEdgeFade.asset);
      await precacheImage(
        const AssetImage('assets/telegram/default_gradient_frames.webp'),
        tester.element(wallpaper),
      );
    });
    await tester.pump();
    final wallpaperTop = tester.getTopLeft(wallpaper).dy;
    final wallpaperSize = tester.getSize(wallpaper);
    final history = find.byType(Scrollable);
    final position = tester.state<ScrollableState>(history).position;
    final layer = tester.renderObject(find.byType(HistoryTopLayer));

    position.jumpTo(
      14 * tester.getSize(find.byKey(const ValueKey('35'))).height,
    );
    await tester.pump();
    final row = find.byKey(const ValueKey(20200121));
    final arrival = position.pixels - tester.getTopLeft(row).dy + wallpaperTop;
    position.jumpTo(arrival + 44);
    await tester.pump();
    final top = tester.getTopLeft(row).dy - wallpaperTop;
    expect(tester.renderObject(row), _wallpaperSample(wallpaperSize, -top));

    position.jumpTo(36);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 150));
    final floatingRect = Offset.zero & wallpaperSize;
    expect(
      layer,
      paints
        ..rect(rect: const Rect.fromLTWH(0, 0, 320, 57))
        ..drawImageRect(destination: floatingRect),
    );

    updates.value++;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    expect(
      layer,
      paints
        ..drawImageRect(destination: floatingRect)
        ..drawImageRect(destination: floatingRect),
    );
  });

  testWidgets('桌面群聊头像由组尾接到可见底边，不随整组滚出', (tester) async {
    final model = MessageController(
      _LongHistory(),
      Peer.fromJson({'chatId': 'g', 'chatType': 2, 'name': '群聊'}),
      1,
    );
    addTearDown(model.dispose);
    await model.load();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 380,
              height: 240,
              child: MessageHistory(
                model: model,
                strings: const Strings(Locale('zh')),
                group: true,
                desktop: true,
              ),
            ),
          ),
        ),
      ),
    );
    final sliver = tester.renderObject<RenderSliver>(
      find.byType(HistorySliver),
    );
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    Offset avatar() {
      final canvas = TestRecordingCanvas();
      sliver.paint(TestRecordingPaintingContext(canvas), Offset.zero);
      final calls = canvas.invocations.map((call) => call.invocation).toList();
      final circle = calls.indexWhere((call) => call.memberName == #drawCircle);
      expect(circle, greaterThan(0));
      expect(
        calls.where((call) => call.memberName == #drawCircle),
        hasLength(1),
      );
      final args = calls[circle - 1].positionalArguments;
      return Offset(args[0] as double, args[1] as double);
    }

    expect(avatar(), const Offset(14, 205));
    final rowHeight = tester.getSize(find.byKey(const ValueKey('36'))).height;
    position.jumpTo(rowHeight + 8);
    await tester.pump();
    expect(avatar(), const Offset(14, 205));
  });

  testWidgets('桌面浮动日期区分滚动方向，切换日夜不移动历史', (tester) async {
    final model = MessageController(
      _LongHistory(),
      Peer.fromJson({'chatId': 'a', 'chatType': 1, 'name': '好友'}),
      1,
    );
    addTearDown(model.dispose);
    await model.load();
    Future<void> show(TgPalette palette) => tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: TgTheme(
            palette: palette,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 320,
                height: 240,
                child: MessageHistory(
                  model: model,
                  strings: const Strings(Locale('zh')),
                  group: false,
                  desktop: true,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await show(TgTheme.day);
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    final layer = tester.renderObject(find.byType(HistoryTopLayer));
    PaintPattern pill(Color color) => paints
      ..something(
        (method, arguments) =>
            method == #drawRRect &&
            (arguments[0] as RRect).top == 10 &&
            (arguments[1] as Paint).color.toARGB32() == color.toARGB32(),
      );
    final day = pill(TgTheme.day.desktopDateBackground);
    final night = pill(TgTheme.night.desktopDateBackground);
    Future<void> move(double pixels) async {
      position.jumpTo(pixels);
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
    }

    expect(layer, isNot(day));
    await move(40);
    expect(layer, day);
    await show(TgTheme.night);
    expect(layer, night);
    expect(position.pixels, 40);
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(layer, isNot(night));
    await move(20);
    expect(layer, isNot(night));

    final dateRow = find.byKey(const ValueKey(20200121));
    final rowHeight = tester.getSize(find.byKey(const ValueKey('35'))).height;
    await move(rowHeight * 13);
    final crossing = position.pixels - tester.getTopLeft(dateRow).dy;
    final dateHeight = tester.getSize(dateRow).height;
    expect(tester.renderObject(dateRow), night);
    await move(crossing + 55);
    await move(crossing - dateHeight - 40);
    expect(layer, night);
    await tester.pump(const Duration(milliseconds: 2700));
    expect(layer, night);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    expect(layer, isNot(night));
  });

  for (final top in [0.0, 80.0]) {
    testWidgets('浮动日期以 $top 为顶边，停滚半秒后淡出', (tester) async {
      final model = MessageController(
        _LongHistory(),
        Peer.fromJson({'chatId': 'a', 'chatType': 1, 'name': '好友'}),
        1,
      );
      addTearDown(model.dispose);
      await model.load();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: const MediaQueryData(),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 320,
                height: 240,
                child: MessageHistory(
                  model: model,
                  strings: const Strings(Locale('zh')),
                  group: false,
                  topObstruction: top,
                ),
              ),
            ),
          ),
        ),
      );
      final scrollable = find.byType(Scrollable);
      final layer = tester.renderObject(find.byType(HistoryTopLayer));
      final pill = paints..rrect(color: const Color(0x21000000));
      expect(layer, isNot(pill));

      final row = find.byKey(const ValueKey('35'));
      final originalRow = tester.widget(row);
      tester.state<ScrollableState>(scrollable).position.jumpTo(36);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(layer, pill);
      expect(tester.widget(row), same(originalRow));
      await tester.pump(const Duration(milliseconds: 349));
      expect(layer, pill);
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(layer, isNot(pill));

      // 把跨日分隔行滚到顶边附近，先检查推挤，再检查半截日期行交接。
      final position = tester.state<ScrollableState>(scrollable).position;
      position.jumpTo(tester.getSize(row).height * 14);
      await tester.pump();
      final dateRow = find.byKey(const ValueKey(20200121));
      final atTop = position.pixels - tester.getTopLeft(dateRow).dy + top;
      position.jumpTo(atTop + 14);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(
        layer,
        paints
          ..something(
            (method, arguments) =>
                method == #clipRect &&
                arguments[0] == Rect.fromLTRB(0, top, 320, 240),
          )
          ..something(_isPillAt(top + 18 - tester.getSize(dateRow).height)),
      );

      position.jumpTo(atTop - 4);
      await tester.pump();
      expect(layer, _pillAt(top + 4));
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(layer, _pillAt(top + 4));

      if (top > 0) {
        position.jumpTo(position.maxScrollExtent - 4);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 150));
        final earliest = find.byKey(const ValueKey(20200102));
        expect(
          tester.getTopLeft(earliest).dy,
          inExclusiveRange(top, top + tester.getSize(earliest).height),
        );
        expect(layer, isNot(pill));
      }
    });
  }
}

PaintPattern _pillAt(double y) => paints..something(_isPillAt(y));

bool Function(Symbol, List<Object?>) _isPillAt(double y) =>
    (method, arguments) =>
        method == #drawRRect &&
        ((arguments[0] as RRect).top - y).abs() < 0.01 &&
        (arguments[1] as Paint).color.toARGB32() == 0x21000000;

PaintPattern _wallpaperSample(Size size, double y) =>
    paints..drawImageRect(destination: Offset(0, y) & size);
