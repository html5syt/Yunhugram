import 'dart:ui' show PointerDeviceKind, SemanticsAction, Tristate;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lottie/lottie.dart';
import 'package:vector_graphics/vector_graphics.dart';
import 'package:yunhugram/core/client.dart';
import 'package:yunhugram/features/home/controller.dart';
import 'package:yunhugram/features/contacts/invitations.dart';
import 'package:yunhugram/features/contacts/page.dart';
import 'package:yunhugram/l10n/strings.dart';
import 'package:yunhugram/ui/controls/action_row.dart';
import 'package:yunhugram/ui/controls/floating_button.dart';

class ContactsFake implements CoreClient {
  @override
  Stream<Map<String, dynamic>> get updates => const Stream.empty();
  @override
  Future<Map<String, dynamic>> request(
    String type, [
    Map<String, dynamic> args = const {},
  ]) async => {
    'list': type == 'getContacts'
        ? [
            {
              'chatType': 1,
              'data': [
                {'chatId': 'u', 'name': '测试好友'},
              ],
            },
            {
              'chatType': 2,
              'data': [
                {'chatId': 'g', 'name': '测试群组'},
              ],
            },
            {
              'chatType': 3,
              'data': [
                {'chatId': 'b', 'name': '测试机器人'},
              ],
            },
          ]
        : [],
  };
  @override
  void dispose() {}
}

void main() {
  testWidgets('联系人提供两种邀请并可独立折叠，更新列表不丢失折叠状态', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final semantics = tester.ensureSemantics();
    final invited = <InviteTarget>[];
    var addCount = 0;
    final home = HomeController(ContactsFake(), 1, accountId: 'test');
    await home.refresh();
    await tester.runAsync(
      () => AssetLottie('assets/telegram/write_contacts_fab_icon.json').load(),
    );
    await tester.pumpWidget(
      WidgetsApp(
        color: const Color(0xffffffff),
        onGenerateRoute: (settings) => PageRouteBuilder<void>(
          pageBuilder: (context, a, b) => ContactsView(
            home: home,
            strings: const Strings(Locale('zh')),
            sortName: false,
            onOpen: (_) {},
            onInvite: invited.add,
            bottomPadding: 74,
            selected: '2:g',
            onAdd: () => addCount++,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final add = find.byType(TgFloatingButton);
    expect(tester.getSize(add), const Size.square(48));
    expect(tester.getBottomRight(add), const Offset(340, 632));
    expect(add, paints..path(color: const Color(0xffffffff)));
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(addCount, 1);
    for (final (target, label) in [
      (InviteTarget.wechat, '邀请微信好友'),
      (InviteTarget.qq, '邀请QQ好友'),
    ]) {
      final row = find.descendant(
        of: find.byKey(ValueKey(target)),
        matching: find.byType(TgColorIconRow),
      );
      expect(tester.getSize(row), const Size(340, 50));
      expect(
        row,
        paints..rrect(
          rrect: RRect.fromRectAndRadius(
            const Rect.fromLTWH(18, 12, 28, 28),
            const Radius.circular(10),
          ),
        ),
      );
      final icon = find.descendant(
        of: row,
        matching: find.byType(VectorGraphic),
      );
      expect(
        tester.widget<VectorGraphic>(icon).loader,
        const AssetBytesLoader('assets/telegram/settings_invite.vec'),
      );
      expect(tester.getSize(icon), const Size.square(24));
      expect(
        tester.getTopLeft(icon) - tester.getTopLeft(row),
        const Offset(20, 14),
      );
      expect(find.text(label), findsNothing);
      await tester.tap(find.bySemanticsLabel(label));
      await tester.pump();
    }
    expect(invited, [InviteTarget.wechat, InviteTarget.qq]);
    expect(find.text('最近通话'), findsNothing);
    expect(find.byKey(const ValueKey('peer_1:u')), findsOneWidget);
    final group = find.byKey(const ValueKey('contact_group_1'));
    await tester.runAsync(
      () => precacheImage(
        const AssetImage('assets/telegram/msg_arrowright.webp'),
        tester.element(group),
      ),
    );
    await tester.pump();
    expect(tester.getSize(group), const Size(360, 32));
    expect(
      group,
      paints
        ..rect(color: const Color(0xfff5f5f5))
        ..drawImageRect(),
    );
    final expanded = tester.getSemantics(group).getSemanticsData();
    expect(expanded.label, '好友');
    expect(expanded.value, '1');
    expect(expanded.flagsCollection.isExpanded, Tristate.isTrue);
    expect(expanded.hasAction(SemanticsAction.tap), isTrue);
    await tester.tap(group);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('peer_1:u')), findsNothing);
    expect(find.byKey(const ValueKey('peer_2:g')), findsOneWidget);
    await home.refresh(force: true);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('peer_1:u')), findsNothing);
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    await tester.pumpAndSettle();
    expect(
      find.byType(ContactsView),
      paints..rect(color: const Color(0xff181819)),
    );
    expect(group, paints..rect(color: const Color(0xff0b0b0c)));
    expect(
      find.byKey(const ValueKey('peer_2:g')),
      paints..rect(color: const Color(0x0fffffff)),
    );
    final collapsed = tester.getSemantics(group).getSemanticsData();
    expect(collapsed.flagsCollection.isExpanded, Tristate.isFalse);
    expect(find.byKey(const ValueKey('peer_1:u')), findsNothing);
    expect(tester.takeException(), isNull);
    semantics.dispose();
    await tester.pumpWidget(const SizedBox());
    home.dispose();
  });
  testWidgets(
    '桌面联系人用原版行高与悬停色，日夜切换不重排行',
    (tester) async {
      final home = HomeController(ContactsFake(), 1, accountId: 'test');
      addTearDown(home.dispose);
      await home.refresh();
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.light;
      addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
      final invited = <InviteTarget>[];
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xffffffff),
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (_, a, b) => ContactsView(
              home: home,
              strings: const Strings(Locale('zh')),
              sortName: false,
              onOpen: (_) {},
              onInvite: invited.add,
              onAdd: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final invite = find.byKey(const ValueKey(InviteTarget.wechat));
      final peer = find.byKey(const ValueKey('peer_1:u'));
      final section = find.byKey(const ValueKey('contact_group_1'));
      expect(tester.getSize(peer).height, 52);
      expect(tester.getSize(section).height, 29);
      expect(find.byType(TgFloatingButton), findsNothing);
      expect(peer, paints..rect(color: const Color(0xffffffff)));
      await tester.tap(invite);
      expect(invited, [InviteTarget.wechat]);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: tester.getCenter(peer));
      await tester.pump();
      expect(peer, paints..rect(color: const Color(0xfff1f1f1)));
      final position = tester.getTopLeft(peer);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(peer), position);
      expect(peer, paints..rect(color: const Color(0xff1f2c39)));
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox());
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );
}
