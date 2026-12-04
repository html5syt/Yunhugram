import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/ui/desktop/desktop_action_row.dart';
import 'package:yunhugram/ui/controls/menu.dart';

void main() {
  testWidgets(
    '桌面菜单对齐顶栏，切换夜间后仍可用键盘选择',
    (tester) async {
      final dispatcher = tester.binding.platformDispatcher;
      addTearDown(dispatcher.clearPlatformBrightnessTestValue);
      String? choice;
      await tester.pumpWidget(
        WidgetsApp(
          color: const Color(0xffffffff),
          onGenerateRoute: (_) => PageRouteBuilder<void>(
            pageBuilder: (context, _, _) => Align(
              alignment: Alignment.topRight,
              child: Builder(
                builder: (anchor) => GestureDetector(
                  key: const ValueKey('open'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () async => choice = await showTgMenu(anchor, const [
                    TgMenuItem(
                      'group',
                      'Group',
                      'msg_contacts',
                      desktopIcon: 'groups_create',
                    ),
                    TgMenuItem(
                      'bot',
                      'Bot',
                      'msg_addbot',
                      desktopIcon: 'bot_add',
                    ),
                  ], label: '更多'),
                  child: const SizedBox(width: 48, height: 54),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open')));
      await tester.pumpAndSettle();
      final rows = find.byType(TgDesktopActionRow);
      expect(rows, findsNWidgets(2));
      expect(tester.getRect(rows.first), const Rect.fromLTWH(638, 50, 156, 34));

      dispatcher.platformBrightnessTestValue = Brightness.dark;
      await tester.pumpAndSettle();
      final row = tester.widget<TgDesktopActionRow>(rows.last);
      expect(row.ink, const Color(0xfff5f5f5));
      expect(row.icon, const AssetImage('assets/telegram/bot_add.png'));
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      expect(
        tester.widget<TgDesktopActionRow>(rows.last).focusNode!.hasFocus,
        isTrue,
      );
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(choice, 'bot');
      expect(rows, findsNothing);
    },
    variant: const TargetPlatformVariant({TargetPlatform.windows}),
  );
}
