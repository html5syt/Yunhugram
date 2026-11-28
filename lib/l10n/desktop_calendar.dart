import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

import 'windows_calendar.dart';

/// 一组系统日期格式供列表复用。滚动时只格式化首次遇到的值。
class DesktopShortCalendar {
  DesktopShortCalendar(TargetPlatform platform, Locale systemLocale)
    : _windows = platform == TargetPlatform.windows && Platform.isWindows
          ? WindowsShortCalendar()
          : null,
      _locale = _readLocale(platform, systemLocale);

  final WindowsShortCalendar? _windows;
  final String _locale;
  late final _fallbackLocale = _intlLocale(_locale);
  late final _shortTime = DateFormat.jm(_fallbackLocale);
  late final _shortDate = DateFormat.yMd(_fallbackLocale);
  final _times = <int, String>{};
  final _dates = <int, String>{};
  static const _capacity = 256;
  static final _intlReady = initializeDateFormatting();

  static String _readLocale(TargetPlatform platform, Locale systemLocale) {
    if (platform != TargetPlatform.linux || !Platform.isLinux) {
      return systemLocale.toLanguageTag();
    }
    // Linux 原版优先使用专用于日期和时间的地区设置。
    final env = Platform.environment;
    for (final key in ['LC_ALL', 'LC_TIME', 'LANG']) {
      final value = env[key];
      if (value != null && value.isNotEmpty) {
        return value.split(RegExp('[.@]')).first;
      }
    }
    return systemLocale.toLanguageTag();
  }

  static String _intlLocale(String locale) {
    // 本地日期数据会在方法返回前写入，无须等待异步读取。
    unawaited(_intlReady);
    return Intl.verifiedLocale(locale, DateFormat.localeExists) ?? 'en_US';
  }

  String time(DateTime value) => _cached(
    _times,
    (value.hour * 60 + value.minute) * 60 + value.second,
    () => _windows?.time(value) ?? _shortTime.format(value),
  );

  String date(DateTime value) => _cached(
    _dates,
    value.year * 512 + value.month * 32 + value.day,
    () => _windows?.date(value) ?? _shortDate.format(value),
  );

  static String _cached(
    Map<int, String> cache,
    int key,
    String Function() format,
  ) {
    final existing = cache[key];
    if (existing != null) return existing;
    if (cache.length == _capacity) cache.remove(cache.keys.first);
    return cache[key] = format();
  }
}
