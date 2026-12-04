import 'package:flutter/foundation.dart';
import '../message.dart';

typedef HistoryRow = ({
  int messageIndex,
  LocalKey key,
  bool isDate,
  DateTime date,
});

/// 消息或日期的位置只在历史记录变化时更新，不在滚动时计算。
class HistoryRows {
  HistoryRows(this._messages) {
    final messages = _messages;
    final oldestByDay = <int, int>{};
    for (var i = 0; i < messages.length; i++) {
      oldestByDay[messages[i].day] = i;
    }
    for (var i = 0; i < messages.length; i++) {
      final message = messages[i];
      final oldest = oldestByDay[message.day]!;
      final date = messages[oldest].sentAt;
      _add((
        messageIndex: i,
        key: ValueKey(message.id),
        isDate: false,
        date: date,
      ));
      if (i == oldest) {
        // 列表从底部向上排列，日期放在当天最早一条消息之后。
        _add((
          messageIndex: i,
          key: ValueKey(message.day),
          isDate: true,
          date: date,
        ));
      }
    }
  }

  final List<ChatMessage> _messages;
  final _rows = <HistoryRow>[];
  final _indices = <Key, int>{};

  void _add(HistoryRow row) {
    _indices[row.key] = _rows.length;
    _rows.add(row);
  }

  int get length => _rows.length;
  HistoryRow operator [](int index) => _rows[index];
  ChatMessage messageAt(HistoryRow row) => _messages[row.messageIndex];

  bool joinsNeighbor(
    HistoryRow row,
    int step, {
    required bool group,
    required bool desktop,
  }) {
    final other = row.messageIndex + step;
    return other >= 0 &&
        other < _messages.length &&
        joinsMessage(
          messageAt(row),
          _messages[other],
          group: group,
          desktop: desktop,
        );
  }

  int? indexOf(Key key) => _indices[key];
}
