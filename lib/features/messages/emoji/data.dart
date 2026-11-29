import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

const emojiAssetRoot = 'assets/telegram/emoji';
const emojiAtlasSize = 64;

/// 表情名称、分类和肤色来自 Telegram 的表情包索引。
class ChatEmojiData {
  ChatEmojiData._(this.symbols, this.groups, this.tones, this.recent);

  final List<String> symbols;
  final List<List<int>> groups;
  final List<int> recent;
  final Map<int, List<int>> tones;
  static Future<ChatEmojiData>? _pending;
  static ChatEmojiData? _cached;

  static Future<ChatEmojiData> load() {
    if (_cached case final data?) return SynchronousFuture(data);
    return _pending ??= _load();
  }

  static Future<ChatEmojiData> _load() async {
    try {
      return _cached = await _read();
    } finally {
      _pending = null;
    }
  }

  static Future<ChatEmojiData> _read() async {
    final json =
        jsonDecode(await rootBundle.loadString('$emojiAssetRoot/index.json'))
            as Map<String, dynamic>;
    return ChatEmojiData._(
      List<String>.from(json['symbols'] as List),
      [for (final list in json['groups'] as List) List<int>.from(list as List)],
      (json['tones'] as Map<String, dynamic>).map(
        (key, value) => MapEntry(int.parse(key), List<int>.from(value as List)),
      ),
      List<int>.from(json['recent'] as List),
    );
  }
}

/// 在选区插入表情，或按完整的字素退格。
void editChatEmoji(TextEditingController controller, String replacement) {
  final value = controller.value;
  final text = value.text;
  final selection = value.selection;
  var start = selection.isValid
      ? selection.start.clamp(0, text.length)
      : text.length;
  final end = selection.isValid ? selection.end.clamp(0, text.length) : start;
  if (replacement.isEmpty && start == end) {
    if (start == 0) return;
    start -= text.substring(0, start).characters.last.length;
  }
  controller.value = TextEditingValue(
    text: text.replaceRange(start, end, replacement),
    selection: TextSelection.collapsed(offset: start + replacement.length),
  );
}
