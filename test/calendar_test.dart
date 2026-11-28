import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/l10n/calendar.dart';
import 'package:yunhugram/l10n/desktop_calendar.dart';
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

  test('桌面版跨午夜仍显示系统时间，满 20 小时切换为星期', () {
    final now = DateTime.utc(2026, 11, 28, 2);
    String label(DateTime date, {Strings strings = en}) =>
        desktopDialogDateLabel(
          strings,
          date,
          now,
          shortTime: (_) => '系统时间',
          shortDate: (_) => '系统日期',
        );
    expect(label(DateTime.utc(2026, 11, 27, 6, 0, 1)), '系统时间');
    expect(label(DateTime.utc(2026, 11, 27, 6)), 'Fri');
    expect(label(DateTime.utc(2026, 11, 27, 6), strings: zh), '周五');
    expect(label(DateTime.utc(2026, 11, 28, 23)), '系统时间');
    expect(label(DateTime.utc(2026, 11, 28, 23, 59)), '系统时间');
    expect(label(DateTime.utc(2026, 11, 29, 2)), 'Sun');
  });

  test('桌面版按日历日比较日期，满 7 天显示系统日期', () {
    final now = DateTime.utc(2026, 1, 6);
    String label(DateTime date) => desktopDialogDateLabel(
      en,
      date,
      now,
      shortTime: (_) => '系统时间',
      shortDate: (_) => '系统日期',
    );
    expect(label(DateTime.utc(2025, 12, 31, 23, 59)), 'Wed');
    expect(label(DateTime.utc(2025, 12, 30, 23, 59)), '系统日期');
    expect(label(DateTime.utc(2026, 1, 13)), '系统日期');
    expect(label(DateTime.fromMillisecondsSinceEpoch(0, isUtc: true)), '');
  });

  test('通用格式依系统地区选择日月顺序和时制', () {
    final at = DateTime.utc(2026, 8, 7, 14, 4);
    final us = DesktopShortCalendar(
      TargetPlatform.macOS,
      const Locale('en', 'US'),
    );
    final uk = DesktopShortCalendar(
      TargetPlatform.macOS,
      const Locale('en', 'GB'),
    );
    expect(us.time(at), '2:04 PM');
    expect(uk.time(at), '14:04');
    expect(us.date(at), '8/7/2026');
    expect(uk.date(at), '07/08/2026');
  });

  test('桌面聊天日期跨年且相隔超过三个月才显示年份', () {
    final january = DateTime(2026, 1, 2);
    expect(
      desktopChatDateLabel(en, DateTime(2025, 10, 1), january),
      'October 1',
    );
    expect(
      desktopChatDateLabel(zh, DateTime(2025, 9, 30), january),
      '2025年9月30日',
    );
    expect(
      desktopChatDateLabel(en, DateTime(2026, 12, 1), january),
      'December 1',
    );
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
