import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:markdown/markdown.dart' as md;
import '../../../core/deep_link.dart';
import '../../../ui/controls/selectable_area.dart';

import '../../../l10n/strings.dart';
import '../../../ui/bar.dart';
import '../../../ui/desktop/desktop_box.dart';
import '../../../ui/platform.dart';
import '../../../ui/theme/theme.dart';
import '../../profile/subpage.dart';
import 'bubble_markdown.dart';
import 'chat_html.dart';
import 'chat_html_view.dart';
import '../../../ui/toast.dart';
import '../attachment_kind.dart';
import '../media/page.dart';
import '../media/photo.dart';

List<md.Node> _parse(String source) => md.Document(
  extensionSet: md.ExtensionSet.gitHubFlavored,
  encodeHtml: false,
).parseLines(const LineSplitter().convert(normalizeMarkdownLinks(source)));

/// 每页消息只把新增长文交给后台处理，不在滚动时解析。
Map<String, String> chatMarkdownPreviews(Map<String, String> sources) => {
  for (final entry in sources.entries) entry.key: _preview(entry.value),
};

String _preview(String source) {
  const inputLimit = 4096, outputLimit = 200;
  final excerpt = String.fromCharCodes(source.runes.take(inputLimit));
  final plain = _parse(excerpt)
      .take(3)
      .map((n) => n.textContent.trim())
      .where((line) => line.isNotEmpty)
      .join('\n');
  final clipped = String.fromCharCodes(plain.runes.take(outputLimit));
  return plain.length > clipped.length || source != excerpt
      ? '$clipped…'
      : clipped;
}

enum ChatDocumentFormat { text, markdown, html }

/// 可复用的全屏文档阅读容器（支持纯文本、Markdown 与 HTML 渲染，用于全屏查看与群看板单看板视图）。
class ChatDocumentView extends StatefulWidget {
  const ChatDocumentView({
    required this.strings,
    required this.source,
    this.format = ChatDocumentFormat.text,
    this.author = '',
    this.subtitle = '',
    this.centerOnDesktop = false,
    super.key,
  });

  final Strings strings;
  final String source, author, subtitle;
  final ChatDocumentFormat format;
  final bool centerOnDesktop;

  @override
  State<ChatDocumentView> createState() => _ChatDocumentViewState();
}

class _ChatDocumentViewState extends State<ChatDocumentView> {
  late Future<List<md.Node>> _parsed = _startParse();

  Future<List<md.Node>> _startParse() => switch (widget.format) {
    ChatDocumentFormat.markdown => compute(_parse, widget.source),
    ChatDocumentFormat.html => compute(readChatHtml, widget.source),
    ChatDocumentFormat.text => Future.value(<md.Node>[md.Text(widget.source)]),
  };

  @override
  void didUpdateWidget(ChatDocumentView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.source != widget.source || oldWidget.format != widget.format) {
      _parsed = _startParse();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.format == ChatDocumentFormat.html) {
      return ChatHtmlRichView(
        source: widget.source,
        strings: widget.strings,
        author: widget.author,
        subtitle: widget.subtitle,
      );
    }
    return FutureBuilder<List<md.Node>>(
    future: _parsed,
    builder: (context, state) {
      final palette = TgTheme.of(context);
      final desktop = tgIsDesktopLayout(context);
      final blocks = state.data;
      if (blocks == null && state.connectionState != ConnectionState.done) {
        return ColoredBox(
          color: palette.surface,
          child: Center(
            child: Text(
              widget.strings('loading'),
              style: Tg.text(15, color: palette.secondaryText),
            ),
          ),
        );
      }
      final rows = blocks == null || blocks.isEmpty
          ? [md.Text(widget.strings('chatBoardRichUnsupported'))]
          : blocks;
      final hasHeader = widget.author.isNotEmpty || widget.subtitle.isNotEmpty;
      final list = ListView.builder(
        padding: EdgeInsets.symmetric(
          horizontal: desktop ? 28 : 20,
          vertical: 18,
        ),
        itemCount: rows.length + (hasHeader ? 1 : 0),
        itemBuilder: (context, index) {
          if (hasHeader && index == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.author.isNotEmpty)
                    Text(
                      widget.author,
                      style: Tg.text(
                        15,
                        color: palette.accentText,
                        weight: FontWeight.w600,
                      ),
                    ),
                  if (widget.subtitle.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      widget.subtitle,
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
            );
          }
          final block = rows[index - (hasHeader ? 1 : 0)];
          return _DocumentBlock(block: block, strings: widget.strings);
        },
      );
      return ColoredBox(
        color: palette.surface,
        child: TgSelectableArea(
          strings: widget.strings,
          child: !desktop || !widget.centerOnDesktop
              ? list
              : Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: list,
                  ),
                ),
        ),
      );
    },
  );
  }
}

/// 以全屏阅读页（桌面端为居中阅读弹窗）展示任意文本、Markdown 或 HTML 内容，支持复制、链接跳转与键盘返回。
Future<void> openChatDocument(
  BuildContext context,
  Strings strings,
  String title,
  String source, {
  ChatDocumentFormat format = ChatDocumentFormat.text,
  String author = '',
  String subtitle = '',
}) async {
  await pushTgAdaptivePage<void>(
    context,
    desktopWidth: 680,
    desktopHeight: 680,
    label: title,
    (pageContext) => CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.pop(pageContext),
      },
      child: Focus(
        autofocus: true,
        child: ProfileSubpage(
          title: title,
          strings: strings,
          actions: [
            if (source.trim().isNotEmpty)
              TgBarButton(
                'menu_copy_s',
                label: strings('copy'),
                onTap: () async {
                  await Clipboard.setData(ClipboardData(text: source));
                  if (pageContext.mounted) {
                    showTgToast(pageContext, strings('copied'));
                  }
                },
              ),
          ],
          body: ChatDocumentView(
            strings: strings,
            source: source,
            format: format,
            author: author,
            subtitle: subtitle,
            centerOnDesktop: true,
          ),
        ),
      ),
    ),
  );
}


class _DocumentBlock extends StatefulWidget {
  const _DocumentBlock({required this.block, required this.strings});
  final md.Node block;
  final Strings strings;

  @override
  State<_DocumentBlock> createState() => _DocumentBlockState();
}

class _DocumentBlockState extends State<_DocumentBlock> {
  final _links = <Uri, TapGestureRecognizer>{};

  @override
  void didUpdateWidget(covariant _DocumentBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.block != widget.block) _disposeLinks();
  }

  void _disposeLinks() {
    for (final link in _links.values) {
      link.dispose();
    }
    _links.clear();
  }

  @override
  void dispose() {
    _disposeLinks();
    super.dispose();
  }

  TapGestureRecognizer? _link(String? value) {
    final uri = parseChatLinkHref(value);
    if (uri == null) {
      return null;
    }
    return _links.putIfAbsent(
      uri,
      () => TapGestureRecognizer()
        ..onTap = () => openChatLink(context, widget.strings, uri),
    );
  }

  static final _inlineHtmlImgPattern = RegExp(
    r"""<img\b[^>]*?\bsrc\s*=\s*(?:"([^"]+)"|'([^']+)'|([^\s>]+))[^>]*>""",
    caseSensitive: false,
  );
  static final _inlineHtmlAltPattern = RegExp(
    r"""\balt\s*=\s*(?:"([^"]*)"|'([^']*)')""",
    caseSensitive: false,
  );

  Uri? _resolveImageUri(String? raw) {
    if (raw == null) return null;
    final cleaned = raw.trim().replaceAll('&amp;', '&');
    if (cleaned.isEmpty) return null;
    return parseChatLinkHref(cleaned) ?? ChatAttachmentKind.image.resolve(cleaned);
  }

  InlineSpan _buildImageSpan(
    String? rawSrc,
    String alt,
    TgPalette p,
    TapGestureRecognizer? tap,
  ) {
    final uri = _resolveImageUri(rawSrc);
    if (uri == null) {
      return TextSpan(text: alt.isNotEmpty ? alt : '[图片]', recognizer: tap);
    }
    return WidgetSpan(
      alignment: PlaceholderAlignment.middle,
      child: _MarkdownInlineImage(
        uri: uri,
        alt: alt,
        strings: widget.strings,
        palette: p,
      ),
    );
  }

  InlineSpan _textWithInlineImages(
    String text,
    TgPalette p,
    TapGestureRecognizer? tap,
  ) {
    if (!text.contains('<img') && !text.contains('<IMG')) {
      return TextSpan(text: text, recognizer: tap);
    }
    final matches = _inlineHtmlImgPattern.allMatches(text).toList(growable: false);
    if (matches.isEmpty) {
      return TextSpan(text: text, recognizer: tap);
    }
    final parts = <InlineSpan>[];
    var cursor = 0;
    for (final m in matches) {
      if (m.start > cursor) {
        parts.add(TextSpan(text: text.substring(cursor, m.start), recognizer: tap));
      }
      final src = m.group(1) ?? m.group(2) ?? m.group(3);
      final altMatch = _inlineHtmlAltPattern.firstMatch(m.group(0) ?? '');
      final alt = altMatch?.group(1) ?? altMatch?.group(2) ?? '';
      parts.add(_buildImageSpan(src, alt, p, tap));
      cursor = m.end;
    }
    if (cursor < text.length) {
      parts.add(TextSpan(text: text.substring(cursor), recognizer: tap));
    }
    return TextSpan(children: parts);
  }

  InlineSpan _span(
    md.Node node,
    TgPalette p, [
    TapGestureRecognizer? tap,
    int depth = 0,
  ]) {
    if (node is! md.Element || depth >= 32) {
      return _textWithInlineImages(node.textContent, p, tap);
    }
    final children = node.children ?? const [];
    final level = node.tag.length == 2 && node.tag.startsWith('h')
        ? int.tryParse(node.tag.substring(1))
        : null;
    if (node.tag == 'p' && depth > 0) {
      return TextSpan(
        children: [
          for (final child in children) _span(child, p, tap, depth + 1),
          const TextSpan(text: '\n'),
        ],
      );
    }
    if (node.tag == 'br') return const TextSpan(text: '\n');
    if (node.tag == 'img') {
      return _buildImageSpan(
        node.attributes['src'],
        node.attributes['alt'] ?? '',
        p,
        tap,
      );
    }
    if (node.tag == 'hr') {
      return TextSpan(
        text: '────────',
        style: TextStyle(color: p.secondaryText),
      );
    }
    if (node.tag == 'tr') {
      return TextSpan(
        children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0) TextSpan(text: '  |  ', style: TextStyle(color: p.secondaryText)),
            _span(children[i], p, tap, depth + 1),
          ],
          const TextSpan(text: '\n'),
        ],
      );
    }
    final link = node.tag == 'a' ? _link(node.attributes['href']) : tap;
    final style = switch (node.tag) {
      'strong' || 'th' => const TextStyle(fontWeight: FontWeight.w700),
      'em' => const TextStyle(fontStyle: FontStyle.italic),
      'del' => const TextStyle(decoration: TextDecoration.lineThrough),
      'code' || 'pre' => TextStyle(
        fontFamily: 'monospace',
        backgroundColor: p.groupedSurface,
      ),
      'a' when link != null => TextStyle(
        color: p.accentText,
        decoration: TextDecoration.underline,
      ),
      _ when level != null => TextStyle(
        fontSize: level == 1 ? 24 : 20,
        fontWeight: FontWeight.w700,
      ),
      _ => null,
    };
    final list = node.tag == 'ol' || node.tag == 'ul';
    final start = int.tryParse(node.attributes['start'] ?? '') ?? 1;
    final separate = list || node.tag == 'blockquote';
    final listIndent = depth > 0 ? '  ' * (depth ~/ 2) : '';
    final bullet = depth >= 2 ? '◦ ' : '• ';
    final spans = <InlineSpan>[
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0 && separate) const TextSpan(text: '\n'),
        if (list) TextSpan(text: '$listIndent${node.tag == 'ol' ? '${start + i}. ' : bullet}'),
        _span(children[i], p, link, depth + 1),
      ],
    ];
    if (node.tag == 'a' && link != null) {
      final hasVisual = spans.any((s) => s is WidgetSpan) ||
          TextSpan(children: spans).toPlainText().trim().isNotEmpty;
      if (!hasVisual) {
        final fallback =
            (node.attributes['title'] ?? node.attributes['href'] ?? '').trim();
        if (fallback.isNotEmpty) {
          spans.add(TextSpan(text: fallback, recognizer: link));
        }
      }
    }
    return TextSpan(style: style, children: spans);
  }

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final quote =
        widget.block is md.Element &&
        (widget.block as md.Element).tag == 'blockquote';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: quote
              ? BorderDirectional(
                  start: BorderSide(color: p.accentText, width: 3),
                )
              : null,
        ),
        child: Padding(
          padding: EdgeInsetsDirectional.only(start: quote ? 10 : 0),
          child: Text.rich(
            TextSpan(
              style: Tg.text(16, color: p.primaryText),
              children: [_span(widget.block, p)],
            ),
          ),
        ),
      ),
    );
  }
}

/// Markdown 文档内嵌图片展示组件，支持点击全屏查看与加载失败占位。
class _MarkdownInlineImage extends StatelessWidget {
  const _MarkdownInlineImage({
    required this.uri,
    required this.alt,
    required this.strings,
    required this.palette,
  });

  final Uri uri;
  final String alt;
  final Strings strings;
  final TgPalette palette;

  @override
  Widget build(BuildContext context) {
    final media = (
      kind: ChatAttachmentKind.image,
      seconds: 0,
      bytes: 0,
      uri: uri,
      aspect: null,
      name: alt,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: () => openChatMedia(context, strings, media),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560, maxHeight: 420),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image(
                image: ChatPhoto(uri),
                fit: BoxFit.contain,
                frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
                  if (wasSynchronouslyLoaded || frame != null) return child;
                  return Container(
                    width: 220,
                    height: 140,
                    color: palette.groupedSurface,
                    alignment: Alignment.center,
                    child: Text(
                      strings('loading'),
                      style: Tg.text(13, color: palette.secondaryText),
                    ),
                  );
                },
                errorBuilder: (_, _, _) => Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: palette.groupedSurface,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: palette.divider, width: 0.75),
                  ),
                  child: Text(
                    alt.isNotEmpty && alt.toLowerCase() != 'image'
                        ? '[图片：$alt]'
                        : '[图片加载失败]',
                    style: Tg.text(13, color: palette.secondaryText),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
