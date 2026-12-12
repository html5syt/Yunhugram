import 'dart:async';
import 'dart:convert';

import '../../../core/credentials.dart';
import 'data.dart';

/// 表情使用次数和肤色按字符保存，不依赖当前图集里的编号。
class ChatEmojiPreferences {
  ChatEmojiPreferences._();
  static final instance = ChatEmojiPreferences._();
  static const recentLimit = 48;

  final _storage = Credentials();
  final _counts = <int, int>{};
  final _tones = <int, int>{};
  Future<void>? _loaded;
  bool _ready = false;
  bool get ready => _ready;

  List<int> get recent =>
      _counts.keys.toList(growable: false)
        ..sort((a, b) => _counts[b]!.compareTo(_counts[a]!));

  int toneFor(int base) => _tones[base] ?? base;

  Future<void> load(ChatEmojiData data) =>
      _loaded ??= _read(data).whenComplete(() => _ready = true);

  Future<void> _read(ChatEmojiData data) async {
    try {
      final stored = await _storage.readEmoji();
      if (stored == null) return;
      final raw = jsonDecode(stored);
      if (raw is! Map) return;
      final ids = {
        for (final (index, symbol) in data.symbols.indexed) symbol: index,
      };
      if (raw['recent'] case final Map counts) {
        for (final entry in counts.entries.take(recentLimit)) {
          final (id, count) = (ids[entry.key], entry.value);
          if (id != null && count is int && count > 0) _counts[id] = count;
        }
      }
      if (raw['tones'] case final Map tones) {
        for (final entry in tones.entries) {
          final (base, tone) = (ids[entry.key], ids[entry.value]);
          if (base != null &&
              tone != null &&
              data.tones[base]?.contains(tone) == true) {
            _tones[base] = tone;
          }
        }
      }
    } on Exception {
      // 本机存储不可用时，表情仍可正常插入。
    }
  }

  void record(ChatEmojiData data, int id, {int? base}) {
    if (base != null) {
      if (base == id) {
        _tones.remove(base);
      } else {
        _tones[base] = id;
      }
    }
    if (!_counts.containsKey(id) && _counts.length >= recentLimit) {
      _counts.remove(recent.last);
    }
    _counts[id] = (_counts[id] ?? 0) + 1;
    unawaited(_save(data));
  }

  Future<void> clearRecent() async {
    _counts.clear();
    try {
      await _storage.saveEmoji(jsonEncode({'recent': const <String, int>{}, 'tones': const <String, String>{}}));
    } catch (_) {}
  }

  Future<void> _save(ChatEmojiData data) async {
    try {
      await _storage.saveEmoji(
        jsonEncode({
          'recent': {for (final id in recent) data.symbols[id]: _counts[id]},
          'tones': {
            for (final entry in _tones.entries)
              data.symbols[entry.key]: data.symbols[entry.value],
          },
        }),
      );
    } on Exception {
      // 写入失败不影响输入，下一次选择会重新保存。
    }
  }
}
