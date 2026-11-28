import 'package:flutter/foundation.dart';
import 'message.dart';

typedef HistoryRow = ({int messageIndex, LocalKey key, bool isDate});

/// 消息或日期的位置只在历史记录变化时更新，不在滚动时计算。
class HistoryRows {
  HistoryRows(List<ChatMessage> messages) {
    final oldestByDay = <int, int>{};
    for (var i = 0; i < messages.length; i++) {
      oldestByDay[messages[i].day] = i;
    }
    for (var i = 0; i < messages.length; i++) {
      final message = messages[i];
      _add((messageIndex: i, key: ValueKey(message.id), isDate: false));
      if (i == oldestByDay[message.day]) {
        // 列表从底部向上排列，日期放在当天最早一条消息之后。
        _add((messageIndex: i, key: ValueKey(message.day), isDate: true));
      }
    }
  }

  final _rows = <HistoryRow>[];
  final _indices = <Key, int>{};

  void _add(HistoryRow row) {
    _indices[row.key] = _rows.length;
    _rows.add(row);
  }

  int get length => _rows.length;
  HistoryRow operator [](int index) => _rows[index];
  int? indexOf(Key key) => _indices[key];
}
