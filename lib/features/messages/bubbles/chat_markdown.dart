import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:url_launcher/url_launcher.dart';

import '../../../l10n/strings.dart';
import '../../../ui/bar.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/desktop/desktop_box.dart';
import '../../../ui/platform.dart';
import '../../../ui/theme/theme.dart';
import '../../profile/subpage.dart';
import 'bubble_markdown.dart';
import 'chat_html.dart';
import 'chat_html_view.dart';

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
        child: !desktop || !widget.centerOnDesktop
            ? list
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: list,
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
                    await noticeTg(pageContext, strings, strings('copied'));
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
        ..onTap = () async {
          if (!await confirmTg(
                context,
                widget.strings,
                widget.strings('openChatLink'),
                uri.toString(),
                action: 'openChatLink',
              ) ||
              !mounted) {
            return;
          }
          if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
              mounted) {
            await noticeTg(
              context,
              widget.strings,
              widget.strings('openChatLinkFailed'),
            );
          }
        },
    );
  }

  TextSpan _span(
    md.Node node,
    TgPalette p, [
    TapGestureRecognizer? tap,
    int depth = 0,
  ]) {
    if (node is! md.Element || depth >= 32) {
      return TextSpan(text: node.textContent, recognizer: tap);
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
    if (node.tag == 'img') return TextSpan(text: node.attributes['alt'] ?? '', recognizer: tap);
    if (node.tag == 'hr') {
      return TextSpan(
        text: '────────',
        style: TextStyle(color: p.secondaryText),
      );
    }
    final link = node.tag == 'a' ? _link(node.attributes['href']) : tap;
    final style = switch (node.tag) {
      'strong' => const TextStyle(fontWeight: FontWeight.w700),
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
    final spans = <InlineSpan>[
      for (var i = 0; i < children.length; i++) ...[
        if (i > 0 && separate) const TextSpan(text: '\n'),
        if (list) TextSpan(text: node.tag == 'ol' ? '${start + i}. ' : '• '),
        _span(children[i], p, link, depth + 1),
      ],
    ];
    if (node.tag == 'a' && link != null) {
      final hasText = TextSpan(children: spans).toPlainText().trim().isNotEmpty;
      if (!hasText) {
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
