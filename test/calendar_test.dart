import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/l10n/calendar.dart';
import 'package:yunhugram/l10n/strings.dart';

void main() {
  const en = Strings(Locale('en'));
  const zh = Strings(Locale('zh'));
  final now = DateTime.utc(2026, 11, 28, 3);

  test('会话时间区分当天、前夜、当周和旧消息', () {
    String label(DateTime at, {Strings strings = en, bool use24h = true}) =>
        androidDialogDateLabel(strings, at, now, use24h: use24h);
    expect(label(DateTime.utc(2026, 11, 28, 2, 5)), '02:05');
    expect(label(DateTime.utc(2026, 11, 27, 20), use24h: false), '8:00 PM');
    expect(label(DateTime.utc(2026, 11, 27, 19)), 'Fri');
    expect(label(DateTime.utc(2026, 11, 27, 19), strings: zh), '周五');
    expect(label(DateTime.utc(2026, 11, 21)), 'Nov 21');
    expect(label(DateTime.utc(2025, 11, 28, 3)), '28.11.25');
    expect(label(DateTime.utc(2025, 11, 28, 3), strings: zh), '25.11.28');
  });

  test('聊天日期距今天不足 365 天时不显示年份', () {
    expect(
      chatDateLabel(en, DateTime.utc(2025, 11, 28, 4), now),
      'November 28',
    );
    expect(
      chatDateLabel(zh, DateTime.utc(2025, 11, 28, 3), now),
      '2025年11月28日',
    );
  });
}
