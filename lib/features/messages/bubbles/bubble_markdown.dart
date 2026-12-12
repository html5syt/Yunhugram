import 'dart:convert';

import 'package:flutter/painting.dart';
import 'package:markdown/markdown.dart' as md;

/// 判断 Markdown 消息是否属于长文或复杂块结构，决定是否展示「展开全文」入口。
bool isLongMarkdownDocument(String source) {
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

/// 将 Markdown 源文本转为自绘气泡使用的 `TextSpan`（支持粗体、斜体、删除线、代码与链接着色）。
TextSpan buildBubbleMarkdownSpan(
  String source,
  TextStyle baseStyle, {
  required Color linkColor,
  required Color codeBackground,
  int maxRunes = 420,
}) {
  final clipped = source.runes.length > maxRunes
      ? '${String.fromCharCodes(source.runes.take(maxRunes))}…'
      : source;
  final nodes = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  ).parseLines(const LineSplitter().convert(clipped));
  final children = <InlineSpan>[];
  for (var i = 0; i < nodes.length; i++) {
    if (i > 0) children.add(const TextSpan(text: '\n'));
    children.add(_nodeToSpan(nodes[i], linkColor, codeBackground, 0));
  }
  if (children.isEmpty) {
    return TextSpan(text: clipped, style: baseStyle);
  }
  return TextSpan(style: baseStyle, children: children);
}

/// 将引用消息或回复预览中的 Markdown 转为紧凑行内样式，折叠换行为空格并保留粗体、斜体、代码与链接。
TextSpan buildInlineMarkdownSpan(
  String source,
  TextStyle baseStyle, {
  required Color linkColor,
  required Color codeBackground,
  int maxRunes = 160,
}) {
  final clipped = source.runes.length > maxRunes
      ? '${String.fromCharCodes(source.runes.take(maxRunes))}…'
      : source;
  final nodes = md.Document(
    extensionSet: md.ExtensionSet.gitHubFlavored,
    encodeHtml: false,
  ).parseLines(const LineSplitter().convert(clipped));
  final children = <InlineSpan>[];
  for (var i = 0; i < nodes.length; i++) {
    if (i > 0) children.add(const TextSpan(text: ' '));
    children.add(
      _nodeToSpan(nodes[i], linkColor, codeBackground, 0, inline: true),
    );
  }
  if (children.isEmpty) {
    return TextSpan(
      text: clipped.replaceAll(RegExp(r'\s+'), ' '),
      style: baseStyle,
    );
  }
  return TextSpan(style: baseStyle, children: children);
}

InlineSpan _nodeToSpan(
  md.Node node,
  Color linkColor,
  Color codeBg,
  int depth, {
  bool inline = false,
}) {
  if (node is! md.Element || depth >= 20) {
    final text = inline
        ? node.textContent.replaceAll(RegExp(r'\s+'), ' ')
        : node.textContent;
    return TextSpan(text: text);
  }
  final kids = node.children ?? const <md.Node>[];
  if (node.tag == 'br') return TextSpan(text: inline ? ' ' : '\n');
  if (node.tag == 'img') return TextSpan(text: node.attributes['alt'] ?? '');
  if (node.tag == 'hr') return TextSpan(text: inline ? ' ' : '────────');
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
  final start = int.tryParse(node.attributes['start'] ?? '') ?? 1;
  final separate = isList || node.tag == 'blockquote';
  return TextSpan(
    style: style,
    children: [
      for (var i = 0; i < kids.length; i++) ...[
        if (i > 0 && separate) TextSpan(text: inline ? ' ' : '\n'),
        if (isList && !inline)
          TextSpan(text: node.tag == 'ol' ? '${start + i}. ' : '• '),
        if (node.tag == 'blockquote' && i == 0 && !inline)
          const TextSpan(text: '▎ '),
        _nodeToSpan(kids[i], linkColor, codeBg, depth + 1, inline: inline),
      ],
    ],
  );
}
