import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as html_parser;
import '../../../core/deep_link.dart';
import '../../../ui/controls/selectable_area.dart';

import '../../../l10n/strings.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import '../media/page.dart';
import '../media/photo.dart';
import 'bubble_markdown.dart';

/// 安全富文本 HTML 渲染器（用于群看板 HTML 与 HTML 富消息）：
/// 完整解析常见内联 CSS、`<style>` 样式表、Flex 布局、卡片背景/圆角/阴影、表格与 `<img>` 头像图片，绝不执行脚本。
class ChatHtmlRichView extends StatefulWidget {
  const ChatHtmlRichView({
    required this.source,
    required this.strings,
    this.author = '',
    this.subtitle = '',
    this.inline = false,
    this.baseFontSize,
    this.baseTextColor,
    super.key,
  });

  final String source, author, subtitle;
  final Strings strings;
  final bool inline;
  final double? baseFontSize;
  final Color? baseTextColor;

  @override
  State<ChatHtmlRichView> createState() => _ChatHtmlRichViewState();
}

class _ChatHtmlRichViewState extends State<ChatHtmlRichView> {
  static const _ignored = {
    'script',
    'noscript',
    'template',
    'iframe',
    'object',
    'embed',
    'meta',
    'link',
    'title',
    'head',
  };
  static final _bareUrlPattern = RegExp(r'(?:https?|yunhu)://[^\s<>()\[\]"]+');

  final _recognizers = <TapGestureRecognizer>[];

  Strings get strings => widget.strings;
  String get author => widget.author;
  String get subtitle => widget.subtitle;

  void _clearRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  TapGestureRecognizer _linkRecognizer(BuildContext context, Uri uri) {
    final r = TapGestureRecognizer()
      ..onTap = () => _openLink(context, uri);
    _recognizers.add(r);
    return r;
  }

  Future<void> _openLink(BuildContext context, Uri uri) =>
      openChatLink(context, strings, uri);

  Uri? _resolveElementHref(dom.Element el) =>
      parseChatLinkHref(
        el.attributes['href'] ??
            el.attributes['data-href'] ??
            el.attributes['data-url'],
      );

  @override
  void dispose() {
    _clearRecognizers();
    super.dispose();
  }

  static const _maxCacheEntries = 48;
  static final _parseCache =
      <String, (dom.Document, Map<String, Map<String, String>>)>{};

  (dom.Document, Map<String, Map<String, String>>) _resolveParsed(
    String clipped,
  ) {
    final hit = _parseCache.remove(clipped);
    if (hit != null) {
      _parseCache[clipped] = hit;
      return hit;
    }
    final doc = html_parser.parse(clipped);
    final rules = _parseStyleSheets(doc);
    final entry = (doc, rules);
    _parseCache[clipped] = entry;
    while (_parseCache.length > _maxCacheEntries) {
      _parseCache.remove(_parseCache.keys.first);
    }
    return entry;
  }

  @override
  Widget build(BuildContext context) {
    _clearRecognizers();
    final palette = TgTheme.of(context);
    const limit = 256 * 1024;
    final clipped = widget.source.length > limit
        ? widget.source.substring(0, limit)
        : widget.source;
    final (doc, rules) = _resolveParsed(clipped);
    final body = doc.body;
    final children = body == null
        ? const <Widget>[]
        : _buildNodeList(
            context,
            body.nodes,
            rules,
            palette,
            _CssStyle(
              color: widget.baseTextColor ?? palette.primaryText,
              fontSize: widget.baseFontSize ?? (widget.inline ? 14.5 : 15),
            ),
            0,
          );
    if (widget.inline) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (children.isEmpty)
            Text(
              strings('chatBoardRichUnsupported'),
              style: Tg.text(14.5, color: palette.secondaryText),
            )
          else
            ...children,
        ],
      );
    }
    final hasHeader = author.isNotEmpty || subtitle.isNotEmpty;
    return ColoredBox(
      color: palette.surface,
      child: TgSelectableArea(
        strings: strings,
        child: ListView(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
          children: [
            if (hasHeader)
              Padding(
                padding: const EdgeInsets.only(bottom: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (author.isNotEmpty)
                      Text(
                        author,
                        style: Tg.text(
                          15,
                          color: palette.accentText,
                          weight: FontWeight.w600,
                        ),
                      ),
                    if (subtitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: Tg.text(13, color: palette.secondaryText),
                      ),
                    ],
                    const SizedBox(height: 10),
                    ColoredBox(
                      color: palette.divider,
                      child: const SizedBox(height: 0.5, width: double.infinity),
                    ),
                  ],
                ),
              ),
            if (children.isEmpty)
              Text(
                strings('chatBoardRichUnsupported'),
                style: Tg.text(15, color: palette.secondaryText),
              )
            else
              ...children,
          ],
        ),
      ),
    );
  }

  Map<String, Map<String, String>> _parseStyleSheets(dom.Document doc) {
    final out = <String, Map<String, String>>{};
    for (final styleEl in doc.querySelectorAll('style')) {
      final raw = styleEl.text.replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '');
      for (final match in RegExp(r'([^{}]+)\{([^{}]*)\}').allMatches(raw)) {
        final selectors = match.group(1)!.split(',');
        final decls = _parseInlineCss(match.group(2)!);
        if (decls.isEmpty) continue;
        for (final sel in selectors) {
          final key = sel.trim();
          if (key.isEmpty || key.startsWith('@')) continue;
          out.putIfAbsent(key, () => <String, String>{}).addAll(decls);
        }
      }
    }
    return out;
  }

  Map<String, String> _parseInlineCss(String css) {
    final map = <String, String>{};
    for (final part in css.split(';')) {
      final i = part.indexOf(':');
      if (i <= 0) continue;
      final k = part.substring(0, i).trim().toLowerCase();
      final v = part
          .substring(i + 1)
          .replaceAll('!important', '')
          .trim();
      if (k.isNotEmpty && v.isNotEmpty) map[k] = v;
    }
    return map;
  }

  Map<String, String> _matchedCss(
    dom.Element el,
    Map<String, Map<String, String>> rules,
  ) {
    final combined = <String, String>{};
    final tag = el.localName?.toLowerCase();
    if (tag != null && rules[tag] != null) combined.addAll(rules[tag]!);
    for (final cls in el.classes) {
      if (rules['.$cls'] != null) combined.addAll(rules['.$cls']!);
      if (tag != null && rules['$tag.$cls'] != null) {
        combined.addAll(rules['$tag.$cls']!);
      }
    }
    final id = el.id;
    if (id.isNotEmpty && rules['#$id'] != null) combined.addAll(rules['#$id']!);
    final inline = el.attributes['style'];
    if (inline != null && inline.isNotEmpty) {
      combined.addAll(_parseInlineCss(inline));
    }
    return combined;
  }

  List<Widget> _buildNodeList(
    BuildContext context,
    List<dom.Node> nodes,
    Map<String, Map<String, String>> rules,
    TgPalette palette,
    _CssStyle inherited,
    int depth, {
    bool insideLink = false,
  }) {
    if (depth >= 24) return const [];
    final out = <Widget>[];
    final inlineBuf = <dom.Node>[];

    void flushInline() {
      if (inlineBuf.isEmpty) return;
      final spans = <InlineSpan>[];
      for (final n in inlineBuf) {
        _collectInlineSpan(context, n, rules, palette, inherited, spans, depth);
      }
      inlineBuf.clear();
      final hasWidgetSpan = spans.any((e) => e is WidgetSpan);
      final plain = spans.map((e) => e.toPlainText()).join().trim();
      if (plain.isEmpty && !hasWidgetSpan) return;
      out.add(
        Text.rich(
          TextSpan(style: inherited.toTextStyle(), children: spans),
          textAlign: inherited.textAlign ?? TextAlign.start,
        ),
      );
    }

    for (final node in nodes) {
      if (node is dom.Text) {
        if (node.data.trim().isNotEmpty || inlineBuf.isNotEmpty) {
          inlineBuf.add(node);
        }
        continue;
      }
      if (node is! dom.Element) continue;
      final tag = node.localName?.toLowerCase() ?? '';
      if (_ignored.contains(tag) || tag == 'style') continue;
      final css = _matchedCss(node, rules);
      if (css['display'] == 'none' || node.attributes.containsKey('hidden')) {
        continue;
      }
      final isInlineTag = const {
        'span',
        'a',
        'strong',
        'b',
        'em',
        'i',
        'del',
        's',
        'code',
        'small',
        'sup',
        'sub',
        'br',
      }.contains(tag);
      final forceBlock =
          css['display'] == 'flex' ||
          css['display'] == 'block' ||
          css['display'] == 'inline-flex' ||
          (tag == 'a' &&
              node.children.any(
                (c) => const {
                  'div',
                  'table',
                  'p',
                  'section',
                  'article',
                  'ul',
                  'ol',
                  'details',
                }.contains(c.localName?.toLowerCase()),
              ));
      if (isInlineTag && !forceBlock) {
        inlineBuf.add(node);
        continue;
      }
      flushInline();
      final built = _buildElement(
        context,
        node,
        tag,
        css,
        rules,
        palette,
        inherited,
        depth + 1,
        insideLink: insideLink,
      );
      if (built != null) out.add(built);
    }
    flushInline();
    return out;
  }

  void _collectInlineSpan(
    BuildContext context,
    dom.Node node,
    Map<String, Map<String, String>> rules,
    TgPalette palette,
    _CssStyle inherited,
    List<InlineSpan> out,
    int depth, {
    Uri? activeLink,
  }) {
    if (depth >= 24) return;
    if (node is dom.Text) {
      final clean = node.data.replaceAll(RegExp(r'\s+'), ' ');
      if (clean.isEmpty) return;
      final base = inherited.toTextStyle();
      if (activeLink != null) {
        out.add(
          TextSpan(
            text: clean,
            style: base,
            recognizer: _linkRecognizer(context, activeLink),
            mouseCursor: SystemMouseCursors.click,
          ),
        );
        return;
      }
      var cursor = 0;
      for (final m in _bareUrlPattern.allMatches(clean)) {
        var end = m.end;
        while (end > m.start &&
            const {'.', ',', ';', ':', '!', '?', ')', ']', '，', '。', '！', '？'}.contains(clean[end - 1])) {
          end--;
        }
        final raw = clean.substring(m.start, end);
        final uri = parseChatLinkHref(raw);
        if (uri == null) continue;
        if (m.start > cursor) {
          out.add(TextSpan(text: clean.substring(cursor, m.start), style: base));
        }
        out.add(
          TextSpan(
            text: raw,
            style: base.copyWith(
              color: palette.accentText,
              decoration: TextDecoration.underline,
              decorationColor: palette.accentText,
            ),
            recognizer: _linkRecognizer(context, uri),
            mouseCursor: SystemMouseCursors.click,
          ),
        );
        cursor = end;
      }
      if (cursor < clean.length) {
        out.add(TextSpan(text: clean.substring(cursor), style: base));
      }
      return;
    }
    if (node is! dom.Element) return;
    final tag = node.localName?.toLowerCase() ?? '';
    if (tag == 'br') {
      out.add(const TextSpan(text: '\n'));
      return;
    }
    if (tag == 'img') {
      var img = _buildImage(context, node, _matchedCss(node, rules), palette, allowPreviewTap: activeLink == null);
      if (img != null) {
        if (activeLink != null) {
          final target = activeLink;
          img = MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => _openLink(context, target),
              child: img,
            ),
          );
        }
        out.add(WidgetSpan(alignment: PlaceholderAlignment.middle, child: img));
      }
      return;
    }
    final css = _matchedCss(node, rules);
    var style = inherited.merge(css, tag: tag, palette: palette);
    final link = tag == 'a' ? (_resolveElementHref(node) ?? activeLink) : activeLink;
    if (tag == 'a') {
      style = style.copyWith(color: style.color ?? palette.accentText);
    }
    final children = <InlineSpan>[];
    for (final child in node.nodes) {
      _collectInlineSpan(
        context,
        child,
        rules,
        palette,
        style,
        children,
        depth + 1,
        activeLink: link,
      );
    }
    final inlineBg = _parseColor(css['background-color'] ?? css['background']);
    final inlineGrad = _parseLinearGradient(css['background'] ?? '');
    final inlineBorder = _parseBorderColor(css['border']);
    final inlineRad = _parsePx(css['border-radius']) ?? 0.0;
    final inlinePad = _parseEdges(css['padding']);
    final inlineMargin = _parseEdges(css['margin']);
    final hasInlineBox =
        inlineBg != null ||
        inlineGrad != null ||
        inlineBorder != null ||
        inlinePad != EdgeInsets.zero ||
        inlineMargin != EdgeInsets.zero ||
        inlineRad > 0;
    if (hasInlineBox && children.isNotEmpty) {
      Widget badge = Container(
        margin: inlineMargin == EdgeInsets.zero ? null : inlineMargin,
        padding: inlinePad == EdgeInsets.zero ? null : inlinePad,
        decoration: BoxDecoration(
          color: inlineGrad == null ? inlineBg : null,
          gradient: inlineGrad,
          borderRadius: inlineRad > 0 ? BorderRadius.circular(inlineRad) : null,
          border: inlineBorder != null
              ? Border.all(color: inlineBorder, width: 1)
              : null,
        ),
        child: Text.rich(
          TextSpan(style: style.toTextStyle(), children: children),
        ),
      );
      if (link != null) {
        final target = link;
        badge = MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => _openLink(context, target),
            child: badge,
          ),
        );
      }
      out.add(WidgetSpan(alignment: PlaceholderAlignment.middle, child: badge));
      return;
    }
    out.add(TextSpan(style: style.toTextStyle(), children: children));
  }

  Widget? _buildImage(
    BuildContext context,
    dom.Element el,
    Map<String, String> css,
    TgPalette palette, {
    bool allowPreviewTap = true,
  }) {
    final src = (el.attributes['src'] ?? '').trim().replaceAll('&amp;', '&');
    final parsed = Uri.tryParse(src);
    final uri = (parsed != null && (parsed.scheme == 'http' || parsed.scheme == 'https'))
        ? parsed
        : ChatAttachmentKind.image.resolve(src);
    if (uri == null) {
      return null;
    }
    final w =
        _parsePx(css['width']) ??
        double.tryParse(el.attributes['width'] ?? '');
    final h =
        _parsePx(css['height']) ??
        double.tryParse(el.attributes['height'] ?? '');
    final radRaw = css['border-radius'] ?? '';
    final isCircle = radRaw.contains('50%') || radRaw.contains('999');
    final radius = isCircle
        ? ((w ?? h ?? 40) / 2)
        : (_parsePx(radRaw) ?? 6.0);
    final Widget pic = ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: Image(
        image: ChatPhoto(uri),
        width: w,
        height: h,
        fit: (w != null && h != null) ? BoxFit.cover : BoxFit.contain,
        errorBuilder: (_, _, _) => Container(
          width: w ?? 36,
          height: h ?? 36,
          color: palette.groupedSurface,
        ),
      ),
    );
    if (!allowPreviewTap) return pic;
    final media = (
      kind: ChatAttachmentKind.image,
      seconds: 0,
      bytes: 0,
      uri: uri,
      aspect: null,
      name: (el.attributes['alt'] ?? '').trim(),
    );
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: () => openChatMedia(context, widget.strings, media),
        child: pic,
      ),
    );
  }

  Widget? _buildElement(
    BuildContext context,
    dom.Element el,
    String tag,
    Map<String, String> css,
    Map<String, Map<String, String>> rules,
    TgPalette palette,
    _CssStyle inherited,
    int depth, {
    bool insideLink = false,
  }) {
    if (tag == 'hr') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: ColoredBox(
          color: palette.divider,
          child: const SizedBox(height: 0.75, width: double.infinity),
        ),
      );
    }
    if (tag == 'img') {
      final img = _buildImage(
        context,
        el,
        css,
        palette,
        allowPreviewTap: !insideLink,
      );
      if (img == null) return null;
      final margin = _parseEdges(css['margin']);
      return margin == EdgeInsets.zero
          ? img
          : Padding(padding: margin, child: img);
    }

    final childInsideLink =
        insideLink || (tag == 'a' && _resolveElementHref(el) != null);
    final style = inherited.merge(css, tag: tag, palette: palette);
    final display = (css['display'] ?? '').toLowerCase();
    final flexDir = (css['flex-direction'] ?? 'row').toLowerCase();
    final gap = _parsePx(css['gap'] ?? css['column-gap'] ?? css['row-gap']) ?? 8.0;

    Widget content;
    if (tag == 'details') {
      dom.Element? summaryEl;
      final bodyNodes = <dom.Node>[];
      for (final node in el.nodes) {
        if (summaryEl == null &&
            node is dom.Element &&
            node.localName?.toLowerCase() == 'summary') {
          summaryEl = node;
        } else {
          bodyNodes.add(node);
        }
      }
      final summaryCss = summaryEl == null
          ? const <String, String>{}
          : _matchedCss(summaryEl, rules);
      final summaryStyle = summaryEl == null
          ? style
          : style.merge(summaryCss, tag: 'summary', palette: palette);
      final summaryWidgets = summaryEl == null
          ? <Widget>[
              Text(
                strings('details'),
                style: summaryStyle.toTextStyle(),
              ),
            ]
          : _buildNodeList(
              context,
              summaryEl.nodes,
              rules,
              palette,
              summaryStyle,
              depth + 1,
              insideLink: childInsideLink,
            );
      final bodyWidgets = _buildNodeList(
        context,
        bodyNodes,
        rules,
        palette,
        style,
        depth + 1,
        insideLink: childInsideLink,
      );
      final summaryChild = summaryWidgets.isEmpty
          ? Text(strings('details'), style: summaryStyle.toTextStyle())
          : (summaryWidgets.length == 1
                ? summaryWidgets.first
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: summaryWidgets,
                  ));
      final bodyChild = bodyWidgets.isEmpty
          ? const SizedBox.shrink()
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              spacing: 4,
              children: bodyWidgets,
            );
      content = _HtmlDetailsBlock(
        initiallyOpen: el.attributes.containsKey('open'),
        arrowColor: summaryStyle.color ?? palette.primaryText,
        summary: summaryChild,
        body: bodyChild,
      );
    } else if (tag == 'ol' || tag == 'ul') {
      final listItems = <Widget>[];
      var itemIndex = int.tryParse(el.attributes['start'] ?? '') ?? 1;
      for (final node in el.nodes) {
        if (node is! dom.Element) continue;
        final cTag = node.localName?.toLowerCase() ?? '';
        if (cTag != 'li') {
          final built = _buildElement(
            context,
            node,
            cTag,
            _matchedCss(node, rules),
            rules,
            palette,
            style,
            depth + 1,
            insideLink: childInsideLink,
          );
          if (built != null) listItems.add(built);
          continue;
        }
        final itemCss = _matchedCss(node, rules);
        final itemStyle = style.merge(itemCss, tag: 'li', palette: palette);
        final itemChildren = _buildNodeList(
          context,
          node.nodes,
          rules,
          palette,
          itemStyle,
          depth + 1,
          insideLink: childInsideLink,
        );
        if (itemChildren.isEmpty) continue;
        final marker = tag == 'ol' ? '${itemIndex++}.' : '•';
        listItems.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: 24,
                  child: Text(
                    marker,
                    style: itemStyle.toTextStyle().copyWith(
                      color: itemStyle.color ?? palette.secondaryText,
                    ),
                  ),
                ),
                Expanded(
                  child: itemChildren.length == 1
                      ? itemChildren.first
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          mainAxisSize: MainAxisSize.min,
                          spacing: 4,
                          children: itemChildren,
                        ),
                ),
              ],
            ),
          ),
        );
      }
      if (listItems.isEmpty) return null;
      content = Padding(
        padding: const EdgeInsets.only(left: 4, top: 4, bottom: 4),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: listItems,
        ),
      );
    } else if (tag == 'tr') {
      final cellWidgets = <Widget>[];
      for (final node in el.nodes) {
        if (node is! dom.Element) continue;
        final cTag = node.localName?.toLowerCase() ?? '';
        if (cTag != 'td' && cTag != 'th') continue;
        final cCss = _matchedCss(node, rules);
        final built = _buildElement(
          context,
          node,
          cTag,
          cCss,
          rules,
          palette,
          style,
          depth + 1,
          insideLink: childInsideLink,
        );
        if (built == null) continue;
        final fixedW =
            _parsePx(cCss['width']) ??
            double.tryParse(node.attributes['width'] ?? '');
        if (fixedW != null && fixedW > 0) {
          cellWidgets.add(SizedBox(width: fixedW, child: built));
        } else {
          cellWidgets.add(Expanded(child: built));
        }
      }
      if (cellWidgets.isEmpty) return null;
      content = Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: cellWidgets,
      );
    } else {
      final children = _buildNodeList(
        context,
        el.nodes,
        rules,
        palette,
        style,
        depth,
        insideLink: childInsideLink,
      );
      if (children.isEmpty) return null;
      if (display == 'flex' || display == 'inline-flex') {
        final isRow = !flexDir.startsWith('column');
        final mainAlign = _parseMainAxis(css['justify-content']);
        final crossAlign = _parseCrossAxis(css['align-items']);
        if (isRow) {
          final rowChildren = <Widget>[];
          for (var i = 0; i < children.length; i++) {
            if (i > 0 && gap > 0) rowChildren.add(SizedBox(width: gap));
            rowChildren.add(Flexible(child: children[i]));
          }
          content = Row(
            mainAxisAlignment: mainAlign,
            crossAxisAlignment: crossAlign,
            mainAxisSize: display == 'inline-flex'
                ? MainAxisSize.min
                : MainAxisSize.max,
            children: rowChildren,
          );
        } else {
          content = Column(
            mainAxisAlignment: mainAlign,
            crossAxisAlignment: crossAlign,
            spacing: gap,
            children: children,
          );
        }
      } else if (children.length == 1) {
        content = children.first;
      } else {
        final align = switch (style.textAlign) {
          TextAlign.center => CrossAxisAlignment.center,
          TextAlign.right || TextAlign.end => CrossAxisAlignment.end,
          _ => CrossAxisAlignment.stretch,
        };
        content = Column(
          crossAxisAlignment: align,
          spacing: math.min(gap, 8),
          children: children,
        );
      }
    }

    final padding = _parseEdges(css['padding']);
    final margin = _parseEdges(css['margin'], defaultBottom: _defaultMargin(tag));
    final bgColor = _parseColor(css['background-color'] ?? css['background']);
    final gradient = _parseLinearGradient(css['background'] ?? '');
    final borderColor = _parseBorderColor(css['border']);
    final borderRad = _parsePx(css['border-radius']) ?? 0.0;
    final boxW = _parsePx(css['width']);
    final boxH = _parsePx(css['height']);
    final maxW = _parsePx(css['max-width']);
    final opacity = double.tryParse((css['opacity'] ?? '').trim());

    if (padding != EdgeInsets.zero) {
      content = Padding(padding: padding, child: content);
    }
    if (boxW != null || boxH != null) {
      content = SizedBox(width: boxW, height: boxH, child: content);
    }
    if (bgColor != null || gradient != null || borderColor != null || borderRad > 0) {
      content = DecoratedBox(
        decoration: BoxDecoration(
          color: gradient == null ? bgColor : null,
          gradient: gradient,
          borderRadius: borderRad > 0 ? BorderRadius.circular(borderRad) : null,
          border: borderColor != null
              ? Border.all(color: borderColor, width: 1)
              : null,
        ),
        child: content,
      );
      if (borderRad > 0 && css['overflow'] == 'hidden') {
        content = ClipRRect(
          borderRadius: BorderRadius.circular(borderRad),
          child: content,
        );
      }
    }
    if (opacity != null && opacity >= 0 && opacity < 1) {
      content = Opacity(opacity: opacity, child: content);
    }
    if (maxW != null && maxW > 40) {
      final viewportW = MediaQuery.sizeOf(context).width;
      final targetMaxW = (viewportW >= 600 && maxW > 420)
          ? math.max(maxW, 820.0)
          : maxW;
      content = Align(
        alignment: maxW <= 420 ? AlignmentDirectional.centerStart : Alignment.center,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: targetMaxW),
          child: content,
        ),
      );
    }
    if (tag == 'a') {
      final uri = _resolveElementHref(el);
      if (uri != null) {
        content = MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            onTap: () => _openLink(context, uri),
            child: content,
          ),
        );
      }
    }
    if (margin != EdgeInsets.zero) {
      content = Padding(padding: margin, child: content);
    }
    return content;
  }

  double _defaultMargin(String tag) => switch (tag) {
    'h1' || 'h2' || 'h3' || 'p' => 8.0,
    'div' || 'section' || 'article' || 'li' || 'tr' => 4.0,
    _ => 0.0,
  };

  MainAxisAlignment _parseMainAxis(String? v) => switch (v?.toLowerCase()) {
    'center' => MainAxisAlignment.center,
    'flex-end' || 'end' => MainAxisAlignment.end,
    'space-between' => MainAxisAlignment.spaceBetween,
    'space-around' => MainAxisAlignment.spaceAround,
    'space-evenly' => MainAxisAlignment.spaceEvenly,
    _ => MainAxisAlignment.start,
  };

  CrossAxisAlignment _parseCrossAxis(String? v) => switch (v?.toLowerCase()) {
    'center' => CrossAxisAlignment.center,
    'flex-end' || 'end' => CrossAxisAlignment.end,
    'stretch' => CrossAxisAlignment.stretch,
    _ => CrossAxisAlignment.center,
  };
}

class _CssStyle {
  const _CssStyle({
    this.color,
    this.fontSize = 15,
    this.fontWeight = FontWeight.w400,
    this.italic = false,
    this.textAlign,
  });

  final Color? color;
  final double fontSize;
  final FontWeight fontWeight;
  final bool italic;
  final TextAlign? textAlign;

  _CssStyle copyWith({Color? color}) => _CssStyle(
    color: color ?? this.color,
    fontSize: fontSize,
    fontWeight: fontWeight,
    italic: italic,
    textAlign: textAlign,
  );

  _CssStyle merge(
    Map<String, String> css, {
    required String tag,
    required TgPalette palette,
  }) {
    var fs = _parsePx(css['font-size']) ?? fontSize;
    var fw = _parseWeight(css['font-weight']) ?? fontWeight;
    var it = italic || tag == 'em' || tag == 'i' || css['font-style'] == 'italic';
    if (tag == 'h1') {
      fs = math.max(fs, 22);
      fw = FontWeight.w700;
    } else if (tag == 'h2') {
      fs = math.max(fs, 19);
      fw = FontWeight.w700;
    } else if (tag == 'h3' || tag == 'strong' || tag == 'b' || tag == 'th') {
      fw = FontWeight.w700;
    } else if (tag == 'small') {
      fs = math.min(fs, 12.5);
    }
    final align = switch (css['text-align']?.toLowerCase()) {
      'center' => TextAlign.center,
      'right' || 'end' => TextAlign.right,
      'left' || 'start' => TextAlign.left,
      _ => textAlign,
    };
    return _CssStyle(
      color: _parseColor(css['color']) ?? color ?? palette.primaryText,
      fontSize: fs.clamp(10.0, 32.0),
      fontWeight: fw,
      italic: it,
      textAlign: align,
    );
  }

  TextStyle toTextStyle() => Tg.text(
    fontSize,
    color: color ?? const Color(0xff1a1d21),
    weight: fontWeight,
  ).copyWith(fontStyle: italic ? FontStyle.italic : FontStyle.normal);
}

double? _parsePx(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  final m = RegExp(r'(-?\d+(?:\.\d+)?)\s*(px|rem|em)?').firstMatch(raw.trim());
  if (m == null) return null;
  final v = double.tryParse(m.group(1)!);
  if (v == null) return null;
  final unit = m.group(2);
  if (unit == 'rem' || unit == 'em') return v * 15.0;
  return v;
}

FontWeight? _parseWeight(String? raw) {
  if (raw == null) return null;
  final lower = raw.trim().toLowerCase();
  if (lower == 'bold' || lower == 'bolder') return FontWeight.w700;
  if (lower == 'normal') return FontWeight.w400;
  final n = int.tryParse(lower);
  if (n == null) return null;
  if (n >= 700) return FontWeight.w700;
  if (n >= 600) return FontWeight.w600;
  if (n >= 500) return FontWeight.w500;
  return FontWeight.w400;
}

EdgeInsets _parseEdges(String? raw, {double defaultBottom = 0}) {
  if (raw == null || raw.trim().isEmpty) {
    return defaultBottom > 0
        ? EdgeInsets.only(bottom: defaultBottom)
        : EdgeInsets.zero;
  }
  final vals = raw
      .trim()
      .split(RegExp(r'\s+'))
      .map((p) => _parsePx(p) ?? 0.0)
      .toList();
  return switch (vals.length) {
    1 => EdgeInsets.all(vals[0].clamp(0, 48)),
    2 => EdgeInsets.symmetric(
      vertical: vals[0].clamp(0, 48),
      horizontal: vals[1].clamp(0, 48),
    ),
    3 => EdgeInsets.fromLTRB(
      vals[1].clamp(0, 48),
      vals[0].clamp(0, 48),
      vals[1].clamp(0, 48),
      vals[2].clamp(0, 48),
    ),
    >= 4 => EdgeInsets.fromLTRB(
      vals[3].clamp(0, 48),
      vals[0].clamp(0, 48),
      vals[1].clamp(0, 48),
      vals[2].clamp(0, 48),
    ),
    _ => EdgeInsets.zero,
  };
}

Color? _parseColor(String? raw) {
  if (raw == null) return null;
  final s = raw.trim().toLowerCase();
  if (s.isEmpty || s == 'transparent' || s == 'none' || s.contains('gradient')) {
    return null;
  }
  final hex = RegExp(r'#([0-9a-f]{3,8})\b').firstMatch(s);
  if (hex != null) {
    var h = hex.group(1)!;
    if (h.length == 3) {
      h = '${h[0]}${h[0]}${h[1]}${h[1]}${h[2]}${h[2]}';
    }
    if (h.length == 6) {
      final v = int.tryParse('ff$h', radix: 16);
      return v == null ? null : Color(v);
    }
    if (h.length == 8) {
      // CSS #RRGGBBAA -> Flutter 0xAARRGGBB
      final rrggbb = h.substring(0, 6);
      final aa = h.substring(6, 8);
      final v = int.tryParse('$aa$rrggbb', radix: 16);
      return v == null ? null : Color(v);
    }
  }
  final rgb = RegExp(
    r'rgba?\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)(?:\s*,\s*([\d.]+))?\s*\)',
  ).firstMatch(s);
  if (rgb != null) {
    final r = int.parse(rgb.group(1)!).clamp(0, 255);
    final g = int.parse(rgb.group(2)!).clamp(0, 255);
    final b = int.parse(rgb.group(3)!).clamp(0, 255);
    final a = ((double.tryParse(rgb.group(4) ?? '1') ?? 1.0) * 255)
        .round()
        .clamp(0, 255);
    return Color.fromARGB(a, r, g, b);
  }
  return const {
    'white': Color(0xffffffff),
    'black': Color(0xff000000),
    'red': Color(0xffe53935),
    'blue': Color(0xff1e88e5),
    'green': Color(0xff43a047),
    'orange': Color(0xfffb8c00),
    'gray': Color(0xff757575),
    'grey': Color(0xff757575),
  }[s];
}

LinearGradient? _parseLinearGradient(String raw) {
  if (!raw.toLowerCase().contains('linear-gradient')) return null;
  final colors = <Color>[];
  for (final m in RegExp(r'#[0-9a-fA-F]{3,8}|rgba?\([^)]+\)').allMatches(raw)) {
    final c = _parseColor(m.group(0));
    if (c != null) colors.add(c);
  }
  if (colors.length < 2) return null;
  return LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: colors,
  );
}

Color? _parseBorderColor(String? raw) {
  if (raw == null || raw.isEmpty) return null;
  for (final m in RegExp(r'#[0-9a-fA-F]{3,8}|rgba?\([^)]+\)').allMatches(raw)) {
    final c = _parseColor(m.group(0));
    if (c != null) return c;
  }
  return null;
}


/// 支持交互展开与收起的 HTML details 与 summary 折叠块。
class _HtmlDetailsBlock extends StatefulWidget {
  const _HtmlDetailsBlock({
    required this.initiallyOpen,
    required this.arrowColor,
    required this.summary,
    required this.body,
  });

  final bool initiallyOpen;
  final Color arrowColor;
  final Widget summary;
  final Widget body;

  @override
  State<_HtmlDetailsBlock> createState() => _HtmlDetailsBlockState();
}

class _HtmlDetailsBlockState extends State<_HtmlDetailsBlock> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        MouseRegion(
          cursor: SystemMouseCursors.click,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  SizedBox(
                    width: 18,
                    child: Text(
                      _open ? '▼' : '▶',
                      style: Tg.text(11, color: widget.arrowColor),
                    ),
                  ),
                  Expanded(child: widget.summary),
                ],
              ),
            ),
          ),
        ),
        AnimatedCrossFade(
          duration: const Duration(milliseconds: 160),
          crossFadeState: _open
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          firstChild: const SizedBox.shrink(),
          secondChild: Padding(
            padding: const EdgeInsets.only(left: 18, top: 4, bottom: 4),
            child: widget.body,
          ),
        ),
      ],
    );
  }
}
