import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../l10n/calendar.dart';
import '../../../l10n/strings.dart';
import '../../../ui/avatar.dart';
import '../../../ui/button.dart';
import '../../../ui/controls/menu.dart';
import '../history/history_rows.dart';
import '../history/history_sliver.dart';
import '../history/history_top_layer.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/motion.dart';
import '../../../ui/page_route.dart';
import '../../../ui/platform.dart';
import '../../../ui/service_label.dart';
import '../../../ui/theme/theme.dart';
import '../bubbles/bubble.dart';
import '../bubbles/chat_html.dart';
import '../bubbles/chat_markdown.dart';
import '../a2ui/document.dart';
import '../bubbles/desktop_bubble_tail.dart';
import '../bubbles/inline_action.dart';
import '../message.dart';
import '../wallpaper/desktop_wallpaper.dart';
import '../wallpaper/wallpaper.dart';
import 'chat_board_tabs.dart';

/// 打开群看板子界面（竖屏/移动端推入完整页；桌面端推荐内嵌在聊天右栏中展示）。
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

/// 群看板子界面：
/// - 左侧图标按钮可在「顶部话题横条」与「左侧话题边栏」之间切换；
/// - 「全部」选项卡使用与群聊完全一致的消息气泡样式（含日期标签与桌面头像，无底部全屏按钮）；
/// - 选中单个看板选项卡时，原地切换为全屏文档阅读容器（无需新开页面）。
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
  final _floatingDate = HistoryFloatingDate();
  DesktopBubbleTail? _tail;
  bool _sidebarLayout = false;

  void _ensureTail(BuildContext context, bool desktop) {
    if (!desktop) return;
    final tail = _tail ??= DesktopBubbleTail();
    tail.resolve(createLocalImageConfiguration(context));
  }

  /// `null` 表示「全部」选项卡；非空表示单个看板索引。
  late int? _selectedIndex = widget.initialBoardIndex != null &&
          widget.initialBoardIndex! >= 0 &&
          widget.initialBoardIndex! < widget.boards.length
      ? widget.initialBoardIndex
      : null;

  @override
  void dispose() {
    _wallpaperUpdates.dispose();
    _floatingDate.dispose();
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

  DateTime _boardDate(Map<String, dynamic> board) {
    final tsRaw = (board['lastUpdateTimestamp'] as num?)?.toInt() ?? 0;
    final ms = tsRaw <= 0
        ? DateTime.now().millisecondsSinceEpoch
        : (tsRaw < 1000000000000 ? tsRaw * 1000 : tsRaw);
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }

  ChatDocumentFormat _boardFormat(Map<String, dynamic> board) {
    final kind = board['contentType'];
    final raw = (board['content'] as String?) ?? '';
    return switch (kind) {
      2 => ChatDocumentFormat.markdown,
      3 => ChatDocumentFormat.html,
      _ => looksLikeChatMarkdown(raw)
          ? ChatDocumentFormat.markdown
          : ChatDocumentFormat.text,
    };
  }

  ChatMessage _toGroupMessage(Map<String, dynamic> board, int index) {
    final raw = (board['content'] as String?) ?? '';
    final kind = board['contentType'];
    final sentAt = _boardDate(board);
    String two(int v) => v.toString().padLeft(2, '0');
    final name = _boardName(board, index);
    final botId = _boardBotId(board, index);
    final isA2ui = A2uiDocument.read(raw).isNotEmpty;
    final isHtml = !isA2ui && kind == 3;
    final isMarkdown =
        !isA2ui && !isHtml && (kind == 2 || (kind == 1 && looksLikeChatMarkdown(raw)));
    final isText = !isA2ui && !isHtml && !isMarkdown && kind == 1;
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
        : isA2ui
        ? name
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
      a2ui: isA2ui ? (raw, name) : null,
      quoteId: '',
      quoteText: '',
      senderId: botId,
      sender: name,
      senderAvatar: (board['botAvatar'] as String?) ?? '',
      senderTags: '',
      edited: false,
      outgoing: false,
      recalled: false,
      supported: true,
    );
  }

  String _formatFullTimestamp(DateTime date) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${date.year}-${two(date.month)}-${two(date.day)} '
        '${two(date.hour)}:${two(date.minute)}';
  }

  Future<void> _showBoardBubbleMenu(
    BuildContext context,
    Offset pos,
    Map<String, dynamic> board,
    int index,
  ) async {
    final s = widget.strings;
    final raw = (board['content'] as String?) ?? '';
    final action = await showTgMenu(
      context,
      [
        TgMenuItem(
          'fullScreenView',
          s('fullScreenView'),
          'msg_openprofile',
          glyph: TgMenuGlyph.fullscreen,
        ),
        if (raw.trim().isNotEmpty) TgMenuItem('copy', s('copy'), 'menu_copy_s'),
      ],
      label: s('more'),
      position: pos,
    );
    if (!context.mounted || action == null) return;
    if (action == 'fullScreenView') {
      setState(() => _selectedIndex = index);
      widget.onSelectBoard?.call(index);
    } else if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: raw));
      if (context.mounted) await noticeTg(context, s, s('copied'));
    }
  }

  Widget _buildAllMessagesView(BuildContext context, bool desktop) {
    final palette = TgTheme.of(context);
    final now = DateTime.now();
    final surface = desktop ? null : ChatWallpaper.gradientOf(context);
    final desktopDateBg = desktop ? palette.desktopDateBackground : null;
    final dateLabel = desktop ? desktopChatDateLabel : chatDateLabel;

    // 与真实群聊历史一致：倒序数组 + HistoryRows + HistorySliver（桌面端自动粘底头像与浮动日期）。
    final indexed = [
      for (var i = 0; i < widget.boards.length; i++)
        (index: i, board: widget.boards[i], message: _toGroupMessage(widget.boards[i], i)),
    ];
    final byId = {for (final item in indexed) item.message.id: item};
    final ordered = [for (var i = indexed.length - 1; i >= 0; i--) indexed[i].message];
    final rows = HistoryRows(ordered);

    final scroll = HistoryTopLayer(
      date: ordered.isEmpty ? null : _floatingDate,
      opacity: const AlwaysStoppedAnimation<double>(1.0),
      desktopDateBackground: desktopDateBg,
      surface: surface,
      topObstruction: 0,
      child: CustomScrollView(
        reverse: true,
        slivers: [
          const SliverToBoxAdapter(child: SizedBox(height: 12)),
          HistorySliver(
            rows: rows,
            group: true,
            strings: widget.strings,
            now: now,
            desktop: desktop,
            floatingDate: _floatingDate,
            surface: surface,
            topObstruction: 0,
            delegate: SliverChildBuilderDelegate(
              (context, rowIdx) {
                final row = rows[rowIdx];
                if (row.isDate) {
                  return TgServiceLabel(
                    dateLabel(widget.strings, row.date, now),
                    desktopBackground: desktopDateBg,
                    heading: true,
                    surface: surface,
                    key: row.key,
                  );
                }
                final message = rows.messageAt(row);
                final meta = byId[message.id]!;
                final joinAbove = rows.joinsNeighbor(
                  row,
                  1,
                  group: true,
                  desktop: desktop,
                );
                final joinBelow = rows.joinsNeighbor(
                  row,
                  -1,
                  group: true,
                  desktop: desktop,
                );
                final bubble = MessageBubble(
                  key: ValueKey('board_bubble_${meta.index}'),
                  data: message,
                  strings: widget.strings,
                  group: true,
                  desktop: desktop,
                  desktopTime: desktop ? message.time : null,
                  tail: desktop ? _tail : null,
                  joinAbove: joinAbove,
                  joinBelow: joinBelow,
                  actions: [
                    [
                      (
                        label: widget.strings('fullScreenView'),
                        kind: InlineActionKind.card,
                        value: '${meta.index}',
                      ),
                    ],
                  ],
                  onAction: (_) async {
                    setState(() => _selectedIndex = meta.index);
                    widget.onSelectBoard?.call(meta.index);
                  },
                  onMedia: message.a2ui == null
                      ? null
                      : (_) {
                          setState(() => _selectedIndex = meta.index);
                          widget.onSelectBoard?.call(meta.index);
                        },
                  onContextMenu: (pos) => _showBoardBubbleMenu(
                    context,
                    pos,
                    meta.board,
                    meta.index,
                  ),
                );
                if (desktop || joinBelow) return bubble;
                return Stack(
                  key: row.key,
                  children: [
                    bubble,
                    PositionedDirectional(
                      start: 6,
                      bottom: 4,
                      child: TgAvatar(
                        id: message.senderId,
                        name: message.sender,
                        url: message.senderAvatar,
                        size: 36,
                      ),
                    ),
                  ],
                );
              },
              addRepaintBoundaries: false,
              findChildIndexCallback: rows.indexOf,
              childCount: rows.length,
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 10)),
        ],
      ),
    );

    return desktop
        ? DesktopChatWallpaper(
            key: const ValueKey('board_view_all'),
            updates: _wallpaperUpdates,
            child: scroll,
          )
        : ChatWallpaper(
            key: const ValueKey('board_view_all'),
            updates: _wallpaperUpdates,
            child: scroll,
          );
  }

  Widget _buildSingleBoardDocument(BuildContext context, int index) {
    final board = widget.boards[index];
    final raw = (board['content'] as String?) ?? '';
    return ChatDocumentView(
      key: ValueKey('board_view_$index'),
      strings: widget.strings,
      source: raw,
      format: _boardFormat(board),
      author: _boardName(board, index),
      subtitle: _formatFullTimestamp(_boardDate(board)),
      centerOnDesktop: false,
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final desktop = tgIsDesktopLayout(context);
    _ensureTail(context, desktop);
    final title = widget.groupTitle.trim().isNotEmpty
        ? widget.groupTitle.trim()
        : widget.strings('chatBoard');
    final subtitle = widget.strings('chatBoardCount').replaceFirst(
      '{count}',
      '${widget.boards.length}',
    );
    final selected = _selectedIndex;
    final activeRaw = selected != null && selected < widget.boards.length
        ? ((widget.boards[selected]['content'] as String?) ?? '')
        : '';

    final content = AnimatedSwitcher(
      duration: TgMotion.of(context, TgMotion.desktopPage),
      switchInCurve: TgMotion.desktopEaseOut,
      switchOutCurve: TgMotion.easeIn,
      child: selected == null || selected >= widget.boards.length
          ? _buildAllMessagesView(context, desktop)
          : _buildSingleBoardDocument(context, selected),
    );

    return ColoredBox(
      color: palette.surface,
      child: SafeArea(
        bottom: false,
        child: CallbackShortcuts(
          bindings: {
            const SingleActivator(LogicalKeyboardKey.escape): widget.onBack,
          },
          child: Focus(
            autofocus: true,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ChatBoardHeader(
                  title: title,
                  subtitle: subtitle,
                  backLabel: widget.strings('back'),
                  desktop: desktop,
                  onBack: widget.onBack,
                  trailing: activeRaw.trim().isEmpty
                      ? null
                      : SizedBox.square(
                          dimension: 40,
                          child: TgButton(
                            label: widget.strings('copy'),
                            radius: 20,
                            padding: EdgeInsets.zero,
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(text: activeRaw),
                              );
                              if (context.mounted) {
                                await noticeTg(
                                  context,
                                  widget.strings,
                                  widget.strings('copied'),
                                );
                              }
                            },
                            child: Center(
                              child: TgIcon(
                                'menu_copy_s',
                                size: 20,
                                color: palette.secondaryText,
                              ),
                            ),
                          ),
                        ),
                ),
                if (!_sidebarLayout)
                  ChatBoardTopicStrip(
                    strings: widget.strings,
                    boards: widget.boards,
                    selectedIndex: selected,
                    desktop: desktop,
                    boardName: _boardName,
                    boardBotId: _boardBotId,
                    onToggleLayout: () =>
                        setState(() => _sidebarLayout = !_sidebarLayout),
                    onSelect: (index) {
                      setState(() => _selectedIndex = index);
                      if (index != null) widget.onSelectBoard?.call(index);
                    },
                  ),
                Expanded(
                  child: _sidebarLayout
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ChatBoardTopicSidebar(
                              strings: widget.strings,
                              boards: widget.boards,
                              selectedIndex: selected,
                              desktop: desktop,
                              boardName: _boardName,
                              boardBotId: _boardBotId,
                              onToggleLayout: () => setState(
                                () => _sidebarLayout = !_sidebarLayout,
                              ),
                              onSelect: (index) {
                                setState(() => _selectedIndex = index);
                                if (index != null) {
                                  widget.onSelectBoard?.call(index);
                                }
                              },
                            ),
                            Expanded(child: content),
                          ],
                        )
                      : content,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
