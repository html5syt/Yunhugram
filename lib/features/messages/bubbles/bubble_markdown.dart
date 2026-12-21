import 'dart:convert';

import 'package:flutter/gestures.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'package:markdown/markdown.dart' as md;

/// 气泡正文中一段可点击链接的字符区间与目标地址。
typedef BubbleLinkRange = ({int start, int end, String href});

final _bareUrlPattern = RegExp(r'(?:https?|yunhu)://[^\s<>()\[\]"]+');

final _altAnnotatedLinkPattern = RegExp(
  r'\[([^\]\r\n]+)\]\(\s*(<?(?:https?|yunhu)://[^\s<>()\r\n]+>?)\s+([^\)\r\n]+?)\s*\)',
);

/// 规范化含 alt/标题说明的 Markdown 链接：兼容中文弯引号及未加引号的说明文字，保证均可被解析为可点击链接。
String normalizeMarkdownLinks(String source) {
  if (!source.contains('](')) return source;
  return source.replaceAllMapped(_altAnnotatedLinkPattern, (match) {
    final label = match.group(1)!;
    final url = match.group(2)!;
    var title = match.group(3)!.trim();
    if (title.isEmpty) return match.group(0)!;
    final alreadyQuoted =
        (title.startsWith('"') && title.endsWith('"') && title.length >= 2) ||
        (title.startsWith("'") && title.endsWith("'") && title.length >= 2) ||
        (title.startsWith('(') && title.endsWith(')') && title.length >= 2);
    if (alreadyQuoted) return match.group(0)!;
    if ((title.startsWith('“') && title.endsWith('”') && title.length >= 2) ||
        (title.startsWith('‘') && title.endsWith('’') && title.length >= 2)) {
      title = title.substring(1, title.length - 1).trim();
    }
    final escaped = title.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
    return '[$label]($url "$escaped")';
  });
}

/// 规范化 Markdown 链接地址，兼容 HTML 实体与含空格/中文的路径，支持 http/https 及云湖 yunhu:// 内置访问链接。
Uri? parseChatLinkHref(String? raw) {
  if (raw == null) return null;
  var cleaned = raw.trim().replaceAll('&amp;', '&');
  if (cleaned.startsWith('<') && cleaned.endsWith('>') && cleaned.length > 2) {
    cleaned = cleaned.substring(1, cleaned.length - 1).trim();
  }
  if (cleaned.isEmpty) return null;
  final uri = Uri.tryParse(cleaned) ?? Uri.tryParse(Uri.encodeFull(cleaned));
  if (uri == null ||
      !const {'http', 'https', 'yunhu'}.contains(uri.scheme.toLowerCase()) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty) {
    return null;
  }
  return uri;
}

/// 判断 Markdown 消息是否属于长文或复杂块结构，决定是否展示「展开全文」入口。
bool isLongMarkdownDocument(String source) {
  if ((source.contains('![') && source.contains('](')) ||
      source.contains('<img') ||
      source.contains('<IMG')) {
    return true;
  }
  if (source.runes.length > 220) return true;
  final lines = const LineSplitter().convert(source);
  if (lines.length > 6) return true;
  for (final line in lines) {
    final trimmed = line.trimLeft();
    if (trimmed.startsWith('```') ||
        trimmed.startsWith('# ') ||
        trimmed.startsWith('## ') ||
        trimmed.startsWith('|')) {
      return true;
    }
  }
  return false;
}

/// 将 Markdown 源文本转为自绘气泡使用的 `TextSpan` 并同步提取全部可点击链接区间。
({TextSpan span, List<BubbleLinkRange> links}) buildBubbleMarkdownDocument(
  String source,
  TextStyle baseStyle, {
  required Color linkColor,
  required Color codeBackground,
  int? maxRunes,
}) {
  final normalized = normalizeMarkdownLinks(source);
  final clipped = maxRunes != null && normalized.runes.length > maxRunes
      ? '${String.fromCharCodes(normalized.runes.take(maxRunes))}…'
      : normalized;
  final nodes = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  ).parseLines(const LineSplitter().convert(clipped));
  final builder = _SpanCollector(linkColor: linkColor, codeBg: codeBackground);
  final children = <InlineSpan>[];
  for (var i = 0; i < nodes.length; i++) {
    if (i > 0) children.add(builder.literal('\n'));
    children.add(builder.node(nodes[i], 0));
  }
  if (children.isEmpty) {
    return buildPlainTextLinksDocument(
      clipped,
      baseStyle,
      linkColor: linkColor,
    );
  }
  return (
    span: TextSpan(style: baseStyle, children: children),
    links: builder.links,
  );
}

/// 为普通文本消息提取裸链接并高亮，供气泡直接点击跳转。
({TextSpan span, List<BubbleLinkRange> links}) buildPlainTextLinksDocument(
  String text,
  TextStyle baseStyle, {
  required Color linkColor,
}) {
  if (!text.contains('http://') && !text.contains('https://') && !text.contains('yunhu://')) {
    return (span: TextSpan(text: text, style: baseStyle), links: const []);
  }
  final matches = _bareUrlPattern.allMatches(text).toList(growable: false);
  if (matches.isEmpty) {
    return (span: TextSpan(text: text, style: baseStyle), links: const []);
  }
  final links = <BubbleLinkRange>[];
  final children = <InlineSpan>[];
  var cursor = 0;
  final linkStyle = TextStyle(
    color: linkColor,
    decoration: TextDecoration.underline,
  );
  for (final match in matches) {
    var raw = match.group(0)!;
    while (raw.isNotEmpty && const {'.', ',', ';', '!', '?', ')', '。', '，', '！', '？'}.contains(raw[raw.length - 1])) {
      raw = raw.substring(0, raw.length - 1);
    }
    final uri = parseChatLinkHref(raw);
    if (uri == null) continue;
    final start = match.start;
    final end = start + raw.length;
    if (start > cursor) {
      children.add(TextSpan(text: text.substring(cursor, start)));
    }
    children.add(TextSpan(text: raw, style: linkStyle));
    links.add((start: start, end: end, href: uri.toString()));
    cursor = end;
  }
  if (links.isEmpty) {
    return (span: TextSpan(text: text, style: baseStyle), links: const []);
  }
  if (cursor < text.length) {
    children.add(TextSpan(text: text.substring(cursor)));
  }
  return (span: TextSpan(style: baseStyle, children: children), links: links);
}

/// 将 Markdown 源文本转为自绘气泡使用的 `TextSpan`（支持粗体、斜体、删除线、代码与链接着色）。
TextSpan buildBubbleMarkdownSpan(
  String source,
  TextStyle baseStyle, {
  required Color linkColor,
  required Color codeBackground,
  int? maxRunes,
}) => buildBubbleMarkdownDocument(
  source,
  baseStyle,
  linkColor: linkColor,
  codeBackground: codeBackground,
  maxRunes: maxRunes,
).span;

/// 将引用消息或回复预览中的 Markdown 转为紧凑行内样式，折叠换行为空格并保留粗体、斜体、代码与链接。
TextSpan buildInlineMarkdownSpan(
  String source,
  TextStyle baseStyle, {
  required Color linkColor,
  required Color codeBackground,
  int maxRunes = 160,
}) {
  final normalized = normalizeMarkdownLinks(source);
  final clipped = normalized.runes.length > maxRunes
      ? '${String.fromCharCodes(normalized.runes.take(maxRunes))}…'
      : normalized;
  final nodes = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  ).parseLines(const LineSplitter().convert(clipped));
  final builder = _SpanCollector(
    linkColor: linkColor,
    codeBg: codeBackground,
    inline: true,
  );
  final children = <InlineSpan>[];
  for (var i = 0; i < nodes.length; i++) {
    if (i > 0) children.add(builder.literal(' '));
    children.add(builder.node(nodes[i], 0));
  }
  if (children.isEmpty) {
    return TextSpan(
      text: clipped.replaceAll(RegExp(r'\s+'), ' '),
      style: baseStyle,
    );
  }
  return TextSpan(style: baseStyle, children: children);
}

/// 将 A2UI 或富文本卡片中的 Markdown 转为可点击的 `TextSpan`，支持行内链接与裸网址。
TextSpan buildInteractiveMarkdownSpan(
  String source,
  TextStyle baseStyle, {
  required Color linkColor,
  required Color codeBackground,
  required GestureRecognizer? Function(String href) recognizerFor,
  int maxRunes = 8000,
}) {
  final normalized = normalizeMarkdownLinks(source);
  final clipped = normalized.runes.length > maxRunes
      ? '${String.fromCharCodes(normalized.runes.take(maxRunes))}…'
      : normalized;
  final nodes = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  ).parseLines(const LineSplitter().convert(clipped));
  final builder = _SpanCollector(
    linkColor: linkColor,
    codeBg: codeBackground,
    recognizerFor: recognizerFor,
  );
  final children = <InlineSpan>[];
  for (var i = 0; i < nodes.length; i++) {
    if (i > 0) children.add(builder.literal('\n'));
    children.add(builder.node(nodes[i], 0));
  }
  if (children.isEmpty) {
    return TextSpan(text: clipped, style: baseStyle);
  }
  return TextSpan(style: baseStyle, children: children);
}

class _SpanCollector {
  _SpanCollector({
    required this.linkColor,
    required this.codeBg,
    this.inline = false,
    this.recognizerFor,
  });

  final Color linkColor;
  final Color codeBg;
  final bool inline;
  final GestureRecognizer? Function(String href)? recognizerFor;
  final links = <BubbleLinkRange>[];
  int _offset = 0;

  TextSpan literal(String text, {TextStyle? style, String? href}) {
    final start = _offset;
    _offset += text.length;
    GestureRecognizer? recognizer;
    if (href != null && text.isNotEmpty) {
      links.add((start: start, end: _offset, href: href));
      recognizer = recognizerFor?.call(href);
    }
    return TextSpan(
      text: text,
      style: style,
      recognizer: recognizer,
      mouseCursor: recognizer != null ? SystemMouseCursors.click : null,
    );
  }

  InlineSpan node(md.Node node, int depth, {String? activeHref}) {
    if (node is! md.Element || depth >= 20) {
      final raw = inline
          ? node.textContent.replaceAll(RegExp(r'\s+'), ' ')
          : node.textContent;
      if (activeHref != null ||
          inline ||
          (!raw.contains('http://') && !raw.contains('https://'))) {
        return literal(raw, href: activeHref);
      }
      return _splitBareUrls(raw);
    }
    final kids = node.children ?? const <md.Node>[];
    if (node.tag == 'br') return literal(inline ? ' ' : '\n');
    if (node.tag == 'img') {
      final alt = (node.attributes['alt'] ?? '').trim();
      final lower = alt.toLowerCase();
      final label = (alt.isEmpty || lower == 'image' || lower == 'img' || lower == 'picture')
          ? '[图片]'
          : '[图片：$alt]';
      final srcHref = parseChatLinkHref(node.attributes['src'])?.toString();
      return literal(label, href: activeHref ?? srcHref);
    }
    if (node.tag == 'hr') return literal(inline ? ' ' : '────────');
    if (node.tag == 'tr') {
      final cells = <InlineSpan>[
        for (var i = 0; i < kids.length; i++) ...[
          if (i > 0) literal(inline ? ' ' : '  |  '),
          this.node(kids[i], depth + 1, activeHref: activeHref),
        ],
      ];
      return TextSpan(children: cells);
    }
    if (node.tag == 'thead' || node.tag == 'tbody' || node.tag == 'table') {
      final rows = <InlineSpan>[
        for (var i = 0; i < kids.length; i++) ...[
          if (i > 0) literal(inline ? ' ' : '\n'),
          this.node(kids[i], depth + 1, activeHref: activeHref),
        ],
      ];
      return TextSpan(children: rows);
    }
    final parsedHref = node.tag == 'a'
        ? parseChatLinkHref(node.attributes['href'])?.toString()
        : null;
    final nextHref = parsedHref ?? activeHref;
    final style = switch (node.tag) {
      'strong' || 'b' => const TextStyle(fontWeight: FontWeight.w700),
      'em' || 'i' => const TextStyle(fontStyle: FontStyle.italic),
      'del' || 's' => const TextStyle(decoration: TextDecoration.lineThrough),
      'code' || 'pre' => TextStyle(
        fontFamily: 'monospace',
        backgroundColor: codeBg,
      ),
      'a' => TextStyle(
        color: linkColor,
        decoration: TextDecoration.underline,
      ),
      'h1' || 'h2' || 'h3' || 'h4' || 'h5' || 'h6' => const TextStyle(
        fontWeight: FontWeight.w700,
      ),
      _ => null,
    };
    final isList = node.tag == 'ul' || node.tag == 'ol';
    final startNum = int.tryParse(node.attributes['start'] ?? '') ?? 1;
    final separate = isList || node.tag == 'blockquote';
    final startOffset = _offset;
    final built = <InlineSpan>[];
    for (var i = 0; i < kids.length; i++) {
      if (i > 0 && separate) built.add(literal(inline ? ' ' : '\n'));
      if (isList && !inline) {
        built.add(literal(node.tag == 'ol' ? '${startNum + i}. ' : '• '));
      }
      if (node.tag == 'blockquote' && i == 0 && !inline) {
        built.add(literal('▎ '));
      }
      built.add(this.node(kids[i], depth + 1, activeHref: nextHref));
    }
    if (node.tag == 'a' && parsedHref != null && _offset == startOffset) {
      final fallback = (node.attributes['title'] ?? parsedHref).trim();
      if (fallback.isNotEmpty) {
        built.add(literal(fallback, href: parsedHref));
      }
    }
    return TextSpan(style: style, children: built);
  }

  InlineSpan _splitBareUrls(String text) {
    final matches = _bareUrlPattern.allMatches(text).toList(growable: false);
    if (matches.isEmpty) return literal(text);
    final parts = <InlineSpan>[];
    var cursor = 0;
    final linkStyle = TextStyle(
      color: linkColor,
      decoration: TextDecoration.underline,
    );
    for (final match in matches) {
      var raw = match.group(0)!;
      while (raw.isNotEmpty &&
          const {'.', ',', ';', '!', '?', ')', '。', '，', '！', '？'}.contains(raw[raw.length - 1])) {
        raw = raw.substring(0, raw.length - 1);
      }
      final uri = parseChatLinkHref(raw);
      if (uri == null) continue;
      if (match.start > cursor) {
        parts.add(literal(text.substring(cursor, match.start)));
      }
      parts.add(literal(raw, style: linkStyle, href: uri.toString()));
      cursor = match.start + raw.length;
    }
    if (cursor == 0) return literal(text);
    if (cursor < text.length) parts.add(literal(text.substring(cursor)));
    return TextSpan(children: parts);
  }
}
