import 'strings.dart';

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
  final showYear = now.difference(date).abs() >= const Duration(days: 365);
  if (strings.locale.languageCode == 'en') {
    final day = '${_months[date.month - 1]} ${date.day}';
    return showYear ? '$day, ${date.year}' : day;
  }
  final day = '${date.month}月${date.day}日';
  return showYear ? '${date.year}年$day' : day;
}
