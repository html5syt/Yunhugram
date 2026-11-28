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
  if (strings.locale.languageCode == 'en') {
    final day = '${_months[date.month - 1]} ${date.day}';
    return showYear ? '$day, ${date.year}' : day;
  }
  final day = '${date.month}月${date.day}日';
  return showYear ? '${date.year}年$day' : day;
}

const _englishWeek = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _chineseWeek = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

String _two(int value) => value.toString().padLeft(2, '0');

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
    return (english ? _englishWeek : _chineseWeek)[date.weekday - 1];
  }
  return english
      ? '${_months[date.month - 1].substring(0, 3)} ${_two(date.day)}'
      : '${date.month}月${date.day}日';
}
