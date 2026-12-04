import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart' show StringCharacters;

import 'data.dart';

/// 按界面语言按需读取离线检索词，不依赖 Telegram 账号或服务。
class ChatEmojiSearch {
  ChatEmojiSearch._(this._terms);

  final List<(int, List<String>)> _terms;
  static final _cache = <String, Future<ChatEmojiSearch>>{};
  static final _glyphs = Expando<Map<String, int>>();
  static final _variation = RegExp(r'[\uFE0E\uFE0F]');
  static final _spaces = RegExp(r'\s+');
  static final _hanOrWords = RegExp(r'[\u3400-\u9fff]|\w');

  static Future<ChatEmojiSearch> load(String language) {
    final key = language == 'en' ? 'en' : 'zh';
    return _cache.putIfAbsent(key, () async {
      try {
        final json = await rootBundle.loadString(
          'assets/emoji_search/$key.json',
        );
        return await compute(_decode, json);
      } catch (_) {
        _cache.remove(key);
        rethrow;
      }
    });
  }

  static ChatEmojiSearch _decode(String json) => ChatEmojiSearch._([
    for (final row in jsonDecode(json) as List)
      (
        (row as List).first as int,
        row.skip(1).cast<String>().map(_normalize).toList(),
      ),
  ]);

  static String _normalize(String text) =>
      text.trim().toLowerCase().replaceAll(_variation, '');

  /// 直接输入表情时保留肤色和组合字素；文字则按短名和关键词排序。
  static List<int>? exact(ChatEmojiData data, String text) {
    final query = _normalize(text);
    if (query.isEmpty ||
        _hanOrWords.hasMatch(query) && !query.contains('\u20e3')) {
      return null;
    }
    final lookup = _glyphs[data] ??= {
      for (var i = 0; i < data.symbols.length; i++)
        _normalize(data.symbols[i]): i,
    };
    final ids = <int>{};
    for (final glyph in query.characters) {
      if (glyph.trim().isEmpty) continue;
      final id = lookup[glyph];
      if (id == null) return null;
      ids.add(id);
    }
    return ids.isEmpty ? null : ids.toList(growable: false);
  }

  List<int> find(String text) {
    final query = _normalize(text);
    if (query.isEmpty) return const [];
    final tokens = query.split(_spaces);
    final matches = List.generate(5, (_) => <int>[]);
    for (final (id, terms) in _terms) {
      if (terms.first == query) {
        matches[0].add(id);
      } else if (terms.skip(1).contains(query)) {
        matches[1].add(id);
      } else if (terms.first.startsWith(query)) {
        matches[2].add(id);
      } else if (terms.any((term) => term.startsWith(query))) {
        matches[3].add(id);
      } else if (tokens.every(
        (token) => terms.any((term) => term.contains(token)),
      )) {
        matches[4].add(id);
      }
    }
    return [for (final bucket in matches) ...bucket];
  }
}
