import 'package:flutter/widgets.dart';

/// 判断文本是否包含 Markdown 格式标记，用于发送时切换为 Markdown 消息类型（contentType = 3）。
bool hasMarkdownFormatting(String text) {
  if (text.trim().isEmpty) return false;
  return RegExp(
    r'(\*\*[^\n*]+\*\*|~~[^\n~]+~~|`[^`\n]+`|```[\s\S]+?```|\[[^\]\n]+\]\(https?://[^\s)]+\)|(^|\n)#{1,6}\s+\S|(^|\n)>\s+\S|\*[^\s*\n][^*\n]*\*)',
  ).hasMatch(text);
}

/// 支持 Markdown 实时样式预览的输入框控制器，保持原文偏移不变以免影响光标定位。
/// 同时提供加粗、斜体、删除线、代码和链接的快捷包裹操作。
class MarkdownTextEditingController extends TextEditingController {
  MarkdownTextEditingController({super.text});

  static final _inlinePattern = RegExp(
    r'(\*\*[^\n*]+\*\*|~~[^\n~]+~~|`[^`\n]+`|\[[^\]\n]+\]\([^\s)]+\)|(?<!\*)\*[^\s*\n](?:[^*\n]*[^\s*\n])?\*(?!\*))',
  );

  /// 用指定起止标记包裹或取消包裹当前选区，无选区时在光标处插入成对标记。
  void toggleWrap(String prefix, [String? suffix]) {
    final endMark = suffix ?? prefix;
    final val = value;
    final sel = val.selection;
    if (!sel.isValid) {
      final next = '${val.text}$prefix$endMark';
      value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(
          offset: val.text.length + prefix.length,
        ),
      );
      return;
    }
    final start = sel.start;
    final end = sel.end;
    final text = val.text;
    if (start == end) {
      final next = text.replaceRange(start, end, '$prefix$endMark');
      value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: start + prefix.length),
      );
      return;
    }
    final selected = text.substring(start, end);
    if (start >= prefix.length &&
        end + endMark.length <= text.length &&
        text.substring(start - prefix.length, start) == prefix &&
        text.substring(end, end + endMark.length) == endMark) {
      final next = text.replaceRange(
        start - prefix.length,
        end + endMark.length,
        selected,
      );
      value = TextEditingValue(
        text: next,
        selection: TextSelection(
          baseOffset: start - prefix.length,
          extentOffset: start - prefix.length + selected.length,
        ),
      );
      return;
    }
    if (selected.startsWith(prefix) &&
        selected.endsWith(endMark) &&
        selected.length >= prefix.length + endMark.length) {
      final inner = selected.substring(
        prefix.length,
        selected.length - endMark.length,
      );
      final next = text.replaceRange(start, end, inner);
      value = TextEditingValue(
        text: next,
        selection: TextSelection(
          baseOffset: start,
          extentOffset: start + inner.length,
        ),
      );
      return;
    }
    final wrapped = '$prefix$selected$endMark';
    final next = text.replaceRange(start, end, wrapped);
    value = TextEditingValue(
      text: next,
      selection: TextSelection(
        baseOffset: start + prefix.length,
        extentOffset: start + prefix.length + selected.length,
      ),
    );
  }

  /// 在当前选区插入 Markdown 链接模板，例如 `[链接](https://)`。
  void insertLink() {
    final val = value;
    final sel = val.selection;
    final text = val.text;
    final start = sel.isValid ? sel.start : text.length;
    final end = sel.isValid ? sel.end : text.length;
    final label = start < end ? text.substring(start, end) : '链接';
    final inserted = '[$label](https://)';
    final next = text.replaceRange(start, end, inserted);
    final urlStart = start + label.length + 3;
    value = TextEditingValue(
      text: next,
      selection: TextSelection(
        baseOffset: urlStart,
        extentOffset: urlStart + 8,
      ),
    );
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final base = style ?? const TextStyle();
    final raw = text;
    if (raw.isEmpty) return TextSpan(style: base, text: raw);
    final composing = withComposing && value.isComposingRangeValid
        ? value.composing
        : TextRange.empty;
    if (!composing.isCollapsed) {
      return super.buildTextSpan(
        context: context,
        style: style,
        withComposing: withComposing,
      );
    }
    final markerColor = (base.color ?? const Color(0xff222222)).withValues(
      alpha: 0.42,
    );
    final codeBg = (base.color ?? const Color(0xff222222)).withValues(
      alpha: 0.08,
    );
    const linkColor = Color(0xff168acd);

    final children = <InlineSpan>[];
    final lines = raw.split('\n');
    for (var li = 0; li < lines.length; li++) {
      if (li > 0) children.add(const TextSpan(text: '\n'));
      final line = lines[li];
      final heading = RegExp(r'^(#{1,6}\s+)(.*)$').firstMatch(line);
      if (heading != null) {
        children.add(
          TextSpan(
            text: heading.group(1),
            style: base.copyWith(color: markerColor),
          ),
        );
        _appendInline(
          children,
          heading.group(2)!,
          base.copyWith(fontWeight: FontWeight.w700),
          markerColor,
          codeBg,
          linkColor,
        );
      } else {
        _appendInline(children, line, base, markerColor, codeBg, linkColor);
      }
    }
    return TextSpan(style: base, children: children);
  }

  void _appendInline(
    List<InlineSpan> out,
    String segment,
    TextStyle base,
    Color markerColor,
    Color codeBg,
    Color linkColor,
  ) {
    var cursor = 0;
    for (final m in _inlinePattern.allMatches(segment)) {
      if (m.start > cursor) {
        out.add(TextSpan(text: segment.substring(cursor, m.start), style: base));
      }
      final token = m.group(0)!;
      if (token.startsWith('**') && token.endsWith('**') && token.length > 4) {
        out.add(TextSpan(text: '**', style: base.copyWith(color: markerColor)));
        out.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: base.copyWith(fontWeight: FontWeight.w700),
          ),
        );
        out.add(TextSpan(text: '**', style: base.copyWith(color: markerColor)));
      } else if (token.startsWith('~~') &&
          token.endsWith('~~') &&
          token.length > 4) {
        out.add(TextSpan(text: '~~', style: base.copyWith(color: markerColor)));
        out.add(
          TextSpan(
            text: token.substring(2, token.length - 2),
            style: base.copyWith(decoration: TextDecoration.lineThrough),
          ),
        );
        out.add(TextSpan(text: '~~', style: base.copyWith(color: markerColor)));
      } else if (token.startsWith('`') &&
          token.endsWith('`') &&
          token.length > 2) {
        out.add(TextSpan(text: '`', style: base.copyWith(color: markerColor)));
        out.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: base.copyWith(
              fontFamily: 'monospace',
              backgroundColor: codeBg,
            ),
          ),
        );
        out.add(TextSpan(text: '`', style: base.copyWith(color: markerColor)));
      } else if (token.startsWith('[') && token.contains('](')) {
        final mid = token.indexOf('](');
        out.add(TextSpan(text: '[', style: base.copyWith(color: markerColor)));
        out.add(
          TextSpan(
            text: token.substring(1, mid),
            style: base.copyWith(
              color: linkColor,
              decoration: TextDecoration.underline,
            ),
          ),
        );
        out.add(
          TextSpan(
            text: token.substring(mid),
            style: base.copyWith(color: markerColor),
          ),
        );
      } else if (token.startsWith('*') &&
          token.endsWith('*') &&
          token.length > 2) {
        out.add(TextSpan(text: '*', style: base.copyWith(color: markerColor)));
        out.add(
          TextSpan(
            text: token.substring(1, token.length - 1),
            style: base.copyWith(fontStyle: FontStyle.italic),
          ),
        );
        out.add(TextSpan(text: '*', style: base.copyWith(color: markerColor)));
      } else {
        out.add(TextSpan(text: token, style: base));
      }
      cursor = m.end;
    }
    if (cursor < segment.length) {
      out.add(TextSpan(text: segment.substring(cursor), style: base));
    }
  }
}
