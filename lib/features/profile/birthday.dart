import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/dialogs.dart';
import '../../ui/theme/theme.dart';

const _firstYear = 1900;
const _itemHeight = 38.0;

/// 生日按当地日历展示；云湖保存完整日期，不支持只保存月和日。
const _enShortMonths = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _formatMonthShort(int month, String lang) {
  try {
    return DateFormat.MMM(lang).format(DateTime(2000, month));
  } catch (_) {
    return lang == 'zh' ? '$month月' : _enShortMonths[(month - 1).clamp(0, 11)];
  }
}

String profileBirthdayLabel(int timestamp, Strings strings) {
  final dt = DateTime.fromMillisecondsSinceEpoch(timestamp * 1000);
  final lang = strings.locale.languageCode;
  try {
    return DateFormat.yMMMd(lang).format(dt);
  } catch (_) {
    return lang == 'zh'
        ? '${dt.year}年${dt.month}月${dt.day}日'
        : '${_enShortMonths[(dt.month - 1).clamp(0, 11)]} ${dt.day}, ${dt.year}';
  }
}

Future<int?> pickProfileBirthday(
  BuildContext context,
  Strings strings,
  int value,
) => showTgPanel<int>(
  context,
  (_) => _BirthdayPicker(strings, value),
  label: strings('birthday'),
);

class _BirthdayPicker extends StatefulWidget {
  const _BirthdayPicker(this.strings, this.value);
  final Strings strings;
  final int value;

  @override
  State<_BirthdayPicker> createState() => _BirthdayPickerState();
}

class _BirthdayPickerState extends State<_BirthdayPicker> {
  final _today = DateTime.now();
  late final _initial = widget.value == 0
      ? DateTime(_today.year - 18, 1, 1)
      : DateTime.fromMillisecondsSinceEpoch(widget.value * 1000);
  late int _year = _initial.year.clamp(_firstYear, _today.year);
  late int _month = _initial.month, _day = _initial.day;
  late final _dayScroll = FixedExtentScrollController(initialItem: _day - 1);
  late final _monthScroll = FixedExtentScrollController(
    initialItem: _month - 1,
  );
  late final _yearScroll = FixedExtentScrollController(
    initialItem: _year - _firstYear,
  );

  int get _months => _year == _today.year ? _today.month : 12;
  int get _days => _year == _today.year && _month == _today.month
      ? _today.day
      : DateTime(_year, _month + 1, 0).day;

  void _change({int? year, int? month, int? day}) {
    setState(() {
      _year = year ?? _year;
      _month = math.min(month ?? _month, _months);
      _day = math.min(day ?? _day, _days);
    });
    if (_monthScroll.selectedItem >= _months) {
      _monthScroll.jumpToItem(_month - 1);
    }
    if (_dayScroll.selectedItem >= _days) _dayScroll.jumpToItem(_day - 1);
  }

  @override
  void dispose() {
    _dayScroll.dispose();
    _monthScroll.dispose();
    _yearScroll.dispose();
    super.dispose();
  }

  Widget _wheel(
    String label,
    int count,
    int selected,
    FixedExtentScrollController controller,
    String Function(int) text,
    ValueChanged<int> onChange,
  ) {
    final palette = TgTheme.of(context);
    return Expanded(
      child: Semantics(
        label: label,
        child: ListWheelScrollView.useDelegate(
          controller: controller,
          itemExtent: _itemHeight,
          diameterRatio: 7,
          physics: const FixedExtentScrollPhysics(),
          onSelectedItemChanged: onChange,
          childDelegate: ListWheelChildBuilderDelegate(
            childCount: count,
            builder: (_, i) => Center(
              child: Text(
                text(i),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Tg.text(
                  17,
                  color: i == selected
                      ? palette.primaryText
                      : palette.secondaryText,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    final lang = s.locale.languageCode;
    final year = _wheel(
      s('year'),
      _today.year - _firstYear + 1,
      _year - _firstYear,
      _yearScroll,
      (i) => '${i + _firstYear}',
      (i) => _change(year: i + _firstYear),
    );
    final month = _wheel(
      s('month'),
      _months,
      _month - 1,
      _monthScroll,
      (i) => _formatMonthShort(i + 1, lang),
      (i) => _change(month: i + 1),
    );
    final day = _wheel(
      s('day'),
      _days,
      _day - 1,
      _dayScroll,
      (i) => '${i + 1}',
      (i) => _change(day: i + 1),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          s('birthday'),
          style: Tg.text(
            20,
            weight: FontWeight.w500,
            color: palette.primaryText,
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: _itemHeight * 5,
          child: Stack(
            alignment: Alignment.center,
            children: [
              SizedBox(
                height: _itemHeight,
                width: double.infinity,
                child: ColoredBox(color: palette.panel.recessed),
              ),
              Row(
                children: s.locale.languageCode == 'zh'
                    ? [year, month, day]
                    : [month, day, year],
              ),
            ],
          ),
        ),
        Wrap(
          alignment: WrapAlignment.end,
          children: [
            if (widget.value != 0)
              TgTextButton(
                s('removeBirthday'),
                onPressed: () => Navigator.pop(context, 0),
              ),
            TgTextButton(s('cancel'), onPressed: () => Navigator.pop(context)),
            TgTextButton(
              s('confirm'),
              onPressed: () => Navigator.pop(
                context,
                DateTime(_year, _month, _day).millisecondsSinceEpoch ~/ 1000,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
