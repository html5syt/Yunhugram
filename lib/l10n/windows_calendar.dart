import 'dart:ffi';

import 'package:ffi/ffi.dart';

const _bufferLength = 255;
const _shortTimePattern = 0x0079;
const _digitSubstitution = 0x1014;
const _nativeDigits = 0x0013;
const _shortDateFlag = 0x00000001;

typedef _Format =
    Int32 Function(
      Pointer<Utf16>,
      Uint32,
      Pointer<_SystemTime>,
      Pointer<Utf16>,
      Pointer<Utf16>,
      Int32,
    );
typedef _FormatDart =
    int Function(
      Pointer<Utf16>,
      int,
      Pointer<_SystemTime>,
      Pointer<Utf16>,
      Pointer<Utf16>,
      int,
    );

/// 读取 Windows 用户自选的短时间、短日期和数字样式。
class WindowsShortCalendar {
  static final _kernel = DynamicLibrary.open('kernel32.dll');
  static final _localeInfo = _kernel
      .lookupFunction<
        Int32 Function(Pointer<Utf16>, Uint32, Pointer<Utf16>, Int32),
        int Function(Pointer<Utf16>, int, Pointer<Utf16>, int)
      >('GetLocaleInfoEx');
  static final _time = _kernel.lookupFunction<_Format, _FormatDart>(
    'GetTimeFormatEx',
  );
  static final _date = _kernel
      .lookupFunction<
        Int32 Function(
          Pointer<Utf16>,
          Uint32,
          Pointer<_SystemTime>,
          Pointer<Utf16>,
          Pointer<Utf16>,
          Int32,
          Pointer<Utf16>,
        ),
        int Function(
          Pointer<Utf16>,
          int,
          Pointer<_SystemTime>,
          Pointer<Utf16>,
          Pointer<Utf16>,
          int,
          Pointer<Utf16>,
        )
      >('GetDateFormatEx');

  final _pattern = _setting(_shortTimePattern);
  final _digits = _setting(_digitSubstitution) == '2'
      ? _setting(_nativeDigits).runes.toList(growable: false)
      : const <int>[];

  static String _setting(int kind) => using((arena) {
    final result = arena<Uint16>(_bufferLength).cast<Utf16>();
    final length = _localeInfo(nullptr, kind, result, _bufferLength);
    return length > 0 ? result.toDartString(length: length - 1) : '';
  });

  String? time(DateTime value) => _format(value, date: false);
  String? date(DateTime value) => _format(value, date: true);

  String? _format(DateTime value, {required bool date}) => using((arena) {
    final input = arena<_SystemTime>();
    input.ref
      ..year = value.year
      ..month = value.month
      ..day = value.day
      ..hour = value.hour
      ..minute = value.minute
      ..second = value.second;
    final output = arena<Uint16>(_bufferLength).cast<Utf16>();
    final count = date
        ? _date(
            nullptr,
            _shortDateFlag,
            input,
            nullptr,
            output,
            _bufferLength,
            nullptr,
          )
        : _time(
            nullptr,
            0,
            input,
            _pattern.isEmpty
                ? nullptr
                : _pattern.toNativeUtf16(allocator: arena),
            output,
            _bufferLength,
          );
    if (count <= 1) return null;
    final text = output.toDartString(length: count - 1);
    if (_digits.length != 10 || _digits.first == 48) return text;
    return String.fromCharCodes(
      text.runes.map(
        (code) => code >= 48 && code <= 57 ? _digits[code - 48] : code,
      ),
    );
  });
}

final class _SystemTime extends Struct {
  @Uint16()
  external int year;
  @Uint16()
  external int month;
  @Uint16()
  external int dayOfWeek;
  @Uint16()
  external int day;
  @Uint16()
  external int hour;
  @Uint16()
  external int minute;
  @Uint16()
  external int second;
  @Uint16()
  external int millisecond;
}
