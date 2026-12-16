import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/controls/detail_row.dart';
import '../../../ui/controls/row_interaction.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/painting/text_layout.dart';
import '../../../ui/platform.dart';
import '../../../ui/theme/theme.dart';
import '../../home/models.dart';
import '../bubbles/bubble_markdown.dart';
import '../bubbles/chat_markdown.dart';
import '../message.dart';
import 'chat_board_page.dart';

export 'chat_board_page.dart';

/// 看板独立更新，支持同时保存并切换多个群/机器人看板，不刷新消息历史。
class ChatBoard extends ValueNotifier<Map<String, dynamic>?> {
  ChatBoard(this.client, this.peer, int generation) : super(null) {
    _subscription = client.updates.listen((event) {
      if (event['generation'] == generation &&
          (event['@type'] == 'updateChatBoard' ||
              event['reason'] == 'connectionClosed')) {
        _timer?.cancel();
        _timer = Timer(const Duration(milliseconds: 250), refresh);
      }
    });
  }

  final CoreClient client;
  final Peer peer;
  late final StreamSubscription<Map<String, dynamic>> _subscription;
  Timer? _timer;
  bool _closed = false;
  int _revision = 0;

  List<Map<String, dynamic>> _boards = const [];
  int _activeIndex = 0;

  List<Map<String, dynamic>> get boards => _boards;
  int get activeIndex => _activeIndex;

  void selectBoard(int index) {
    if (_boards.isEmpty) return;
    final safe = index.clamp(0, _boards.length - 1);
    _activeIndex = safe;
    value = _boards[safe];
    notifyListeners();
  }

  void nextBoard() {
    if (_boards.length <= 1) return;
    selectBoard((_activeIndex + 1) % _boards.length);
  }

  Future<void> refresh() async {
    if (_closed) return;
    final revision = ++_revision;
    try {
      final result = await client.request('getChatBoard', {
        'chatId': peer.id,
        'chatType': peer.type,
      });
      if (!_closed && revision == _revision) {
        final rawList = (result['boards'] as List?)
            ?.whereType<Map<String, dynamic>>()
            .toList(growable: false);
        final single = result['board'] as Map<String, dynamic>?;
        final nextBoards = rawList != null && rawList.isNotEmpty
            ? rawList
            : (single != null ? [single] : const <Map<String, dynamic>>[]);
        final changed =
            nextBoards.length != _boards.length ||
            !_sameBoardList(nextBoards, _boards);
        if (changed) {
          _boards = nextBoards;
          _activeIndex = _boards.isEmpty
              ? 0
              : _activeIndex.clamp(0, _boards.length - 1);
          value = _boards.isEmpty ? null : _boards[_activeIndex];
          notifyListeners();
        }
      }
    } on ClientError {
      // 刷新失败时保留先前的看板。
    }
  }

  static bool _sameBoardList(
    List<Map<String, dynamic>> a,
    List<Map<String, dynamic>> b,
  ) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i]['content'] != b[i]['content'] ||
          a[i]['botName'] != b[i]['botName'] ||
          a[i]['contentType'] != b[i]['contentType']) {
        return false;
      }
    }
    return true;
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    unawaited(_subscription.cancel());
    super.dispose();
  }
}

/// 聊天顶栏和群资料共用同一个阅读入口。
Future<void> openChatBoard(
  BuildContext context,
  Strings strings,
  Map<String, dynamic> board,
) {
  final title = strings('chatBoard');
  final kind = board['contentType'];
  return openChatDocument(
    context,
    strings,
    title,
    kind == 1 || kind == 2 || kind == 3
        ? board['content'] as String
        : strings('chatBoardRichUnsupported'),
    author: board['botName'] as String? ?? '',
    format: switch (kind) {
      2 => ChatDocumentFormat.markdown,
      3 => ChatDocumentFormat.html,
      _ => looksLikeChatMarkdown((board['content'] as String?) ?? '')
          ? ChatDocumentFormat.markdown
          : ChatDocumentFormat.text,
    },
  );
}

/// 展示该群的全部看板列表，点按任一条目可展开完整阅读或设为当前置顶显示。
Future<void> showChatBoardsSheet(
  BuildContext context,
  Strings strings,
  List<Map<String, dynamic>> boards, {
  ValueChanged<int>? onSelect,
}) {
  if (boards.length <= 1 && boards.isNotEmpty) {
    return openChatBoard(context, strings, boards.first);
  }
  return showTgPanel<void>(
    context,
    (panel) {
      final palette = TgTheme.of(panel);
      return SizedBox(
        height: math.min(360.0, 90.0 + boards.length * 64.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${strings('allBoards')} (${boards.length})',
              style: Tg.text(
                18,
                color: palette.panel.ink,
                weight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.builder(
                itemCount: boards.length,
                itemBuilder: (_, i) {
                  final b = boards[i];
                  final bot = (b['botName'] as String?) ?? '';
                  final raw = (b['content'] as String?) ?? '';
                  final bKind = b['contentType'];
                  final firstLine = raw
                      .split('\n')
                      .map((e) => e.trim())
                      .firstWhere((e) => e.isNotEmpty, orElse: () => '');
                  final isMd = bKind == 2 ||
                      (bKind == 1 && looksLikeChatMarkdown(raw));
                  final line = isMd
                      ? buildInlineMarkdownSpan(
                          firstLine,
                          const TextStyle(),
                          linkColor: const Color(0xff000000),
                          codeBackground: const Color(0x00000000),
                        ).toPlainText()
                      : firstLine;
                  return TgDetailRow(
                    title: bot.isNotEmpty
                        ? bot
                        : '${strings('chatBoard')} #${i + 1}',
                    subtitle: line.isEmpty
                        ? strings('chatBoardRichUnsupported')
                        : line,
                    divider: i + 1 < boards.length,
                    onTap: () {
                      Navigator.pop(panel);
                      onSelect?.call(i);
                      openChatBoard(context, strings, b);
                    },
                  );
                },
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TgTextButton(
                strings('cancel'),
                onPressed: () => Navigator.pop(panel),
              ),
            ),
          ],
        ),
      );
    },
    label: strings('allBoards'),
  );
}

/// 按 Telegram 置顶消息条绘制分段竖线和双行文字；竖屏采用圆角浮条与玻璃顶栏协调。
class ChatBoardBar extends StatefulWidget {
  const ChatBoardBar({
    required this.strings,
    required this.board,
    this.boards = const [],
    this.activeIndex = 0,
    this.groupTitle = '',
    this.onCycle,
    this.onSelectBoard,
    this.onOpenBoards,
    super.key,
  });
  static const height = 48.0;
  final Strings strings;
  final Map<String, dynamic> board;
  final List<Map<String, dynamic>> boards;
  final int activeIndex;
  final String groupTitle;
  final VoidCallback? onCycle;
  final ValueChanged<int>? onSelectBoard;
  final void Function(int? initialIndex)? onOpenBoards;

  @override
  State<ChatBoardBar> createState() => _ChatBoardBarState();
}

class _ChatBoardBarState extends State<ChatBoardBar> {
  final _highlight = ValueNotifier(false);
  final _title = TgTextLayout(), _summary = TgTextLayout();

  @override
  void dispose() {
    _highlight.dispose();
    _title.dispose();
    _summary.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final s = widget.strings;
    final desktop = tgIsDesktopLayout(context);
    final content = widget.board['content'] as String;
    final kind = widget.board['contentType'];
    final botName = (widget.board['botName'] as String?) ?? '';
    final total = math.max(1, widget.boards.length);
    final title = total > 1
        ? '${s('chatBoard')} ${widget.activeIndex + 1}/$total${botName.isNotEmpty ? '  $botName' : ''}'
        : (botName.isNotEmpty ? '${s('chatBoard')}  $botName' : s('chatBoard'));
    final firstLine = content
        .split(RegExp(r'\r?\n'))
        .map((e) => e.trim())
        .firstWhere((e) => e.isNotEmpty, orElse: () => '');
    final isMarkdown = kind == 2 || (kind == 1 && looksLikeChatMarkdown(content));
    final preview = kind == 1 || kind == 2
        ? String.fromCharCodes(firstLine.runes.take(256))
        : s(kind == 3 ? 'chatBoardWebPreview' : 'chatBoardRichUnsupported');
    final env = (
      direction: Directionality.of(context),
      scale: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
    );
    final all = widget.boards.isNotEmpty ? widget.boards : [widget.board];
    final body = TgRowInteraction(
      label: title,
      value: preview,
      highlight: _highlight,
      onTap: () {
        if (total > 1 && widget.onCycle != null) {
          widget.onCycle!();
        } else if (widget.onOpenBoards != null) {
          widget.onOpenBoards!(widget.activeIndex);
        } else {
          openChatBoardsPage(
            context,
            s,
            all,
            groupTitle: widget.groupTitle,
            initialBoardIndex: widget.activeIndex,
            onSelectBoard: widget.onSelectBoard,
          );
        }
      },
      child: Stack(
        alignment: AlignmentDirectional.centerEnd,
        children: [
          CustomPaint(
            size: const Size(double.infinity, ChatBoardBar.height),
            painter: _BoardPainter(
              title,
              preview,
              isMarkdown,
              p,
              env,
              _title,
              _summary,
              _highlight,
              desktop,
              total,
              widget.activeIndex,
            ),
          ),
          PositionedDirectional(
            end: 6,
            child: SizedBox(
              width: 38,
              height: ChatBoardBar.height,
              child: TgButton(
                label: s('allBoards'),
                radius: 18,
                padding: EdgeInsets.zero,
                onPressed: () {
                  if (widget.onOpenBoards != null) {
                    widget.onOpenBoards!(null);
                  } else {
                    openChatBoardsPage(
                      context,
                      s,
                      all,
                      groupTitle: widget.groupTitle,
                      onSelectBoard: widget.onSelectBoard,
                    );
                  }
                },
                child: Center(
                  child: TgIcon('msg_pinnedlist', color: p.secondaryText),
                ),
              ),
            ),
          ),
        ],
      ),
    );
    if (desktop) return body;
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [
            BoxShadow(
              color: Color(0x18000000),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: ClipRRect(borderRadius: BorderRadius.circular(14), child: body),
      ),
    );
  }
}

class _BoardPainter extends CustomPainter {
  _BoardPainter(
    this.title,
    this.preview,
    this.isMarkdown,
    this.p,
    this.env,
    this.heading,
    this.summary,
    this.highlight,
    this._desktop,
    this.total,
    this.activeIndex,
  ) : super(repaint: highlight);
  final String title, preview;
  final bool isMarkdown;
  final TgPalette p;
  final CellEnvironment env;
  final TgTextLayout heading, summary;
  final ValueNotifier<bool> highlight;
  final bool _desktop;
  final int total, activeIndex;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final bg = _desktop
        ? p.desktopHeader.surface
        : p.surface.withValues(alpha: 0.94);
    canvas.drawRect(rect, _paint..color = bg);
    if (highlight.value) {
      canvas.drawRect(rect, _paint..color = p.rowHighlight);
    }
    canvas.save();
    canvas.clipRect(rect);
    final rtl = env.direction == TextDirection.rtl;
    final barX = rtl ? size.width - 16 : 13.0;
    final segments = math.min(total, 4);
    const totalH = 32.0;
    const gap = 2.5;
    final segH = (totalH - gap * (segments - 1)) / segments;
    final lit = segments <= 1 ? 0 : activeIndex % segments;
    for (var i = 0; i < segments; i++) {
      final top = 8.0 + i * (segH + gap);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(barX, top, 3, segH),
          const Radius.circular(1.5),
        ),
        _paint
          ..color = i == lit
              ? p.accentText
              : p.accentText.withValues(alpha: 0.28),
      );
    }
    final textWidth = math.max(0.0, size.width - 67);
    heading.layout(
      title,
      Tg.text(14, color: p.accentText, weight: FontWeight.w700),
      env,
      textWidth,
    );
    final summaryStyle = Tg.text(14, color: p.secondaryText);
    if (isMarkdown && preview.isNotEmpty) {
      summary.layoutRich(
        'board_md:$preview',
        buildInlineMarkdownSpan(
          preview,
          summaryStyle,
          linkColor: p.accentText,
          codeBackground: p.secondaryText.withValues(alpha: 0.12),
          maxRunes: 256,
        ),
        summaryStyle,
        env,
        textWidth,
      );
    } else {
      summary.layout(preview, summaryStyle, env, textWidth);
    }
    heading.paint(
      canvas,
      Offset(
        rtl ? size.width - 23 - heading.width : 23,
        16 - heading.height / 2,
      ),
    );
    summary.paint(
      canvas,
      Offset(
        rtl ? size.width - 23 - summary.width : 23,
        34 - summary.height / 2,
      ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_BoardPainter old) =>
      _desktop != old._desktop ||
      title != old.title ||
      preview != old.preview ||
      isMarkdown != old.isMarkdown ||
      total != old.total ||
      activeIndex != old.activeIndex ||
      p != old.p ||
      env != old.env;
}
