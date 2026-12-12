import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/avatar.dart';
import '../../../ui/controls/menu.dart';
import '../../../ui/desktop/desktop_chat_metrics.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/page_route.dart';
import '../../../ui/platform.dart';
import '../../../ui/theme/theme.dart';
import '../bubbles/bubble.dart';
import '../bubbles/bubble_markdown.dart';
import '../bubbles/chat_html.dart';
import '../bubbles/chat_markdown.dart';
import '../bubbles/desktop_bubble_tail.dart';
import '../bubbles/inline_action.dart';
import '../message.dart';
import '../wallpaper/desktop_wallpaper.dart';
import '../wallpaper/wallpaper.dart';
import 'chat_board_tabs.dart';

/// 直接打开 Telegram 话题分区样式的群看板子界面。
Future<void> openChatBoardsPage(
  BuildContext context,
  Strings strings,
  List<Map<String, dynamic>> boards, {
  String groupTitle = '',
  int? initialBoardIndex,
  ValueChanged<int>? onSelectBoard,
}) => pushTgPage<void>(
  context,
  (pageContext) => ChatBoardsPage(
    strings: strings,
    boards: boards,
    groupTitle: groupTitle,
    initialBoardIndex: initialBoardIndex,
    onSelectBoard: onSelectBoard,
    onBack: () => Navigator.pop(pageContext),
  ),
);

/// 群看板子界面：顶部按 Telegram 话题分区横条分开展示各机器人看板，正文使用真实群消息气泡渲染。
class ChatBoardsPage extends StatefulWidget {
  const ChatBoardsPage({
    required this.strings,
    required this.boards,
    required this.onBack,
    this.groupTitle = '',
    this.initialBoardIndex,
    this.onSelectBoard,
    super.key,
  });

  final Strings strings;
  final List<Map<String, dynamic>> boards;
  final String groupTitle;
  final int? initialBoardIndex;
  final ValueChanged<int>? onSelectBoard;
  final VoidCallback onBack;

  @override
  State<ChatBoardsPage> createState() => _ChatBoardsPageState();
}

class _ChatBoardsPageState extends State<ChatBoardsPage> {
  final _wallpaperUpdates = ValueNotifier<int>(0);
  DesktopBubbleTail? _tail;

  /// `null` 表示「全部」分区；非空表示单个看板索引。
  late int? _selectedIndex = widget.initialBoardIndex != null &&
          widget.initialBoardIndex! >= 0 &&
          widget.initialBoardIndex! < widget.boards.length
      ? widget.initialBoardIndex
      : null;

  @override
  void dispose() {
    _wallpaperUpdates.dispose();
    _tail?.dispose();
    super.dispose();
  }

  String _boardName(Map<String, dynamic> board, int index) {
    final name = (board['botName'] as String?)?.trim() ?? '';
    return name.isNotEmpty
        ? name
        : '${widget.strings('chatBoard')} #${index + 1}';
  }

  String _boardBotId(Map<String, dynamic> board, int index) {
    final id = (board['botId'] as String?)?.trim() ?? '';
    return id.isNotEmpty ? id : 'board_$index';
  }

  ChatMessage _toGroupMessage(Map<String, dynamic> board, int index) {
    final raw = (board['content'] as String?) ?? '';
    final kind = board['contentType'];
    final tsRaw = (board['lastUpdateTimestamp'] as num?)?.toInt() ?? 0;
    final ms = tsRaw <= 0
        ? DateTime.now().millisecondsSinceEpoch
        : (tsRaw < 1000000000000 ? tsRaw * 1000 : tsRaw);
    final sentAt = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    final name = _boardName(board, index);
    final botId = _boardBotId(board, index);
    final isMarkdown = kind == 2;
    final isHtml = kind == 3;
    final isText = kind == 1;
    final htmlPlain = isHtml
        ? readChatHtml(raw)
            .map((n) => n.textContent.trim())
            .where((line) => line.isNotEmpty)
            .join('\n')
        : '';
    final text = isText
        ? raw
        : isMarkdown
        ? raw
        : isHtml
        ? (htmlPlain.isNotEmpty
              ? htmlPlain
              : widget.strings('chatBoardWebPreview'))
        : widget.strings('chatBoardRichUnsupported');
    return (
      id: 'board_${botId}_$index',
      sequence: index + 1,
      sentAt: sentAt,
      day: sentAt.year * 10000 + sentAt.month * 100 + sentAt.day,
      time: '${two(sentAt.hour)}:${two(sentAt.minute)}',
      text: text,
      markdown: isMarkdown ? raw : null,
      html: isHtml ? raw : null,
      media: null,
      buttons: '',
      a2ui: null,
      sender: name,
      senderTags: '',
      senderId: botId,
      senderAvatar: (board['botAvatar'] as String?) ?? '',
      quoteId: '',
      quoteText: '',
      edited: false,
      outgoing: false,
      recalled: false,
      supported: true,
    );
  }

  Future<void> _openFullscreen(Map<String, dynamic> board, int index) {
    final kind = board['contentType'];
    final raw = (board['content'] as String?) ?? '';
    final msg = _toGroupMessage(board, index);
    final stamp =
        '${msg.sentAt.year}-${msg.sentAt.month.toString().padLeft(2, '0')}-${msg.sentAt.day.toString().padLeft(2, '0')} ${msg.time}';
    return openChatDocument(
      context,
      widget.strings,
      widget.strings('chatBoard'),
      kind == 1 || kind == 2 || kind == 3
          ? raw
          : widget.strings('chatBoardRichUnsupported'),
      author: _boardName(board, index),
      subtitle: stamp,
      format: switch (kind) {
        2 => ChatDocumentFormat.markdown,
        3 => ChatDocumentFormat.html,
        _ => ChatDocumentFormat.text,
      },
    );
  }

  Future<void> _showBoardMenu(
    Offset globalPosition,
    Map<String, dynamic> board,
    int index,
  ) async {
    final s = widget.strings;
    final raw = ((board['content'] as String?) ?? '').trim();
    final action = await showTgMenu(
      context,
      [
        TgMenuItem(
          'fullScreenView',
          s('fullScreenView'),
          'msg_viewchats',
          glyph: TgMenuGlyph.fullscreen,
        ),
        if (raw.isNotEmpty) TgMenuItem('copy', s('copy'), 'menu_copy_s'),
      ],
      label: s('more'),
      position: globalPosition,
    );
    if (action == null || !mounted) return;
    if (action == 'fullScreenView') {
      await _openFullscreen(board, index);
    } else if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: raw));
      if (mounted) await noticeTg(context, s, s('copied'));
    }
  }

  void _selectTab(int? index) {
    setState(() => _selectedIndex = index);
    if (index != null) widget.onSelectBoard?.call(index);
  }

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final s = widget.strings;
    final desktop = tgIsDesktopLayout(context);
    if (desktop) _tail ??= DesktopBubbleTail();
    final headerBg = desktop ? p.desktopHeader.surface : p.bar.surface;
    final title = widget.groupTitle.isNotEmpty
        ? widget.groupTitle
        : s('chatBoard');
    final subtitle = s('boardCount').replaceFirst(
      '{count}',
      '${widget.boards.length}',
    );
    final visibleIndices = _selectedIndex == null
        ? [for (var i = 0; i < widget.boards.length; i++) i]
        : [_selectedIndex!];

    final content = visibleIndices.isEmpty
        ? Center(
            child: Text(
              s('noBoardsInTab'),
              style: Tg.text(15, color: p.secondaryText),
            ),
          )
        : ListView.builder(
            padding: EdgeInsets.symmetric(vertical: desktop ? 14 : 12),
            itemCount: visibleIndices.length,
            itemBuilder: (context, pos) {
              final i = visibleIndices[pos];
              final board = widget.boards[i];
              final msg = _toGroupMessage(board, i);
              final needsExpand =
                  (msg.markdown != null &&
                      isLongMarkdownDocument(msg.markdown!)) ||
                  msg.html != null;
              final actions = needsExpand
                  ? [
                      [
                        (
                          label: s('fullScreenView'),
                          kind: InlineActionKind.markdown,
                          value: '',
                        ),
                      ],
                    ]
                  : const <List<InlineAction>>[];
              final bubble = MessageBubble(
                data: msg,
                strings: s,
                group: true,
                desktop: desktop,
                tail: desktop ? _tail : null,
                actions: actions,
                onAction: actions.isEmpty
                    ? null
                    : (_) => _openFullscreen(board, i),
                onContextMenu: (pos) => _showBoardMenu(pos, board, i),
              );
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: desktop
                    ? Stack(
                        alignment: Alignment.bottomLeft,
                        children: [
                          bubble,
                          Positioned(
                            left: TgDesktopChatMetrics.avatarLeft,
                            bottom: TgDesktopChatMetrics.messageBottom,
                            child: TgAvatar(
                              id: msg.senderId,
                              name: msg.sender,
                              url: msg.senderAvatar,
                              size: TgDesktopChatMetrics.avatarSize,
                            ),
                          ),
                        ],
                      )
                    : bubble,
              );
            },
          );

    final body = desktop
        ? DesktopChatWallpaper(updates: _wallpaperUpdates, child: content)
        : ChatWallpaper(updates: _wallpaperUpdates, child: content);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): widget.onBack,
      },
      child: Focus(
        autofocus: true,
        child: ColoredBox(
          color: headerBg,
          child: SafeArea(
            bottom: false,
            child: Column(
              children: [
                ChatBoardHeader(
                  title: title,
                  subtitle: subtitle,
                  backLabel: s('back'),
                  desktop: desktop,
                  onBack: widget.onBack,
                ),
                ChatBoardTopicStrip(
                  strings: s,
                  boards: widget.boards,
                  selectedIndex: _selectedIndex,
                  desktop: desktop,
                  boardName: _boardName,
                  boardBotId: _boardBotId,
                  onSelect: _selectTab,
                ),
                Expanded(child: body),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

