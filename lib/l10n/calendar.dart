import 'strings.dart';

const _recentDateCutoff = Duration(days: 365);

const _months = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

/// 聊天日期遵循 Telegram 的语言格式，不足 365 天时不显示年份。
String chatDateLabel(Strings strings, DateTime date, DateTime now) {
  final showYear = now.difference(date).abs() >= _recentDateCutoff;
  return _formatChatDate(strings, date, showYear);
}

/// 桌面版在跨年且相隔超过三个月时显示年份。
String desktopChatDateLabel(Strings strings, DateTime date, DateTime now) {
  final months = (now.year - date.year) * 12 + now.month - date.month;
  return _formatChatDate(
    strings,
    date,
    now.year != date.year && months.abs() > 3,
  );
}

String _formatChatDate(Strings strings, DateTime date, bool showYear) {
  if (strings.locale.languageCode == 'en') {
    final day = '${_months[date.month - 1]} ${date.day}';
    return showYear ? '$day, ${date.year}' : day;
  }
  final day = '${date.month}月${date.day}日';
  return showYear ? '${date.year}年$day' : day;
}

const _englishWeek = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _chineseWeek = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

String _weekday(Strings strings, DateTime date) =>
    (strings.locale.languageCode == 'en'
    ? _englishWeek
    : _chineseWeek)[date.weekday - 1];

DateTime _calendarDay(DateTime date) =>
    DateTime.utc(date.year, date.month, date.day);

/// 桌面版只用界面语言显示星期；时间和短日期由系统格式决定。
String desktopDialogDateLabel(
  Strings strings,
  DateTime date,
  DateTime now, {
  required String Function(DateTime) shortTime,
  required String Function(DateTime) shortDate,
}) {
  if (date.millisecondsSinceEpoch <= 0) return '';
  if ((date.year == now.year &&
          date.month == now.month &&
          date.day == now.day) ||
      now.difference(date).abs() < const Duration(hours: 20)) {
    return shortTime(date);
  }
  // 用日历日比较，避免夏令时改变一天的实际时长。
  final days = _calendarDay(now).difference(_calendarDay(date)).inDays;
  return days.abs() < 7 ? _weekday(strings, date) : shortDate(date);
}

String _two(int value) => value.toString().padLeft(2, '0');

/// 媒体查看器在发送者下显示消息日期和时刻。
String chatMediaDateLabel(
  Strings strings,
  DateTime date,
  DateTime now, {
  required bool use24h,
}) {
  final offset = _calendarDay(now).difference(_calendarDay(date)).inDays;
  final time = _clockLabel(strings, date, use24h);
  if (offset == 0 || offset == 1) {
    return strings(
      offset == 0 ? 'mediaTodayAt' : 'mediaYesterdayAt',
    ).replaceFirst('{time}', time);
  }
  return strings('mediaDateAt')
      .replaceFirst('{date}', chatDateLabel(strings, date, now))
      .replaceFirst('{time}', time);
}

String _clockLabel(Strings strings, DateTime date, bool use24h) {
  final minute = _two(date.minute);
  if (use24h) return '${_two(date.hour)}:$minute';
  final hour = (date.hour + 11) % 12 + 1;
  final pm = date.hour >= 12;
  if (strings.locale.languageCode == 'en') {
    return '$hour:$minute ${pm ? 'PM' : 'AM'}';
  }
  return '${pm ? '下午' : '上午'}$hour:$minute';
}

int _dayOfYear(DateTime d) => DateTime.utc(
  d.year,
  d.month,
  d.day,
).difference(DateTime.utc(d.year)).inDays;

/// Android 版会话时间：最近显示时刻，再依次使用星期、月日和短日期。
String androidDialogDateLabel(
  Strings strings,
  DateTime date,
  DateTime now, {
  required bool use24h,
}) {
  if (date.millisecondsSinceEpoch <= 0) return '';
  final english = strings.locale.languageCode == 'en';
  final elapsed = now.difference(date);
  if (elapsed.abs() >= _recentDateCutoff) {
    final year = _two(date.year % 100);
    final month = _two(date.month);
    final day = _two(date.day);
    return english ? '$day.$month.$year' : '$year.$month.$day';
  }
  // 原版按一年中的第几天比较日期，不把夏令时切换当成跨日。
  final offset = _dayOfYear(date) - _dayOfYear(now);
  if (offset == 0 || (offset == -1 && elapsed < const Duration(hours: 8))) {
    final minute = _two(date.minute);
    if (use24h) return '${_two(date.hour)}:$minute';
    final h = (date.hour + 11) % 12 + 1;
    final period = date.hour < 12 ? 'AM' : 'PM';
    return english ? '$h:$minute $period' : '$period$h:$minute';
  }
  if (offset > -7 && offset < 0) {
    return _weekday(strings, date);
  }
  return english
      ? '${_months[date.month - 1].substring(0, 3)} ${_two(date.day)}'
      : '${date.month}月${date.day}日';
}
