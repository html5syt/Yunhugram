import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import '../../l10n/calendar.dart';
import '../../l10n/desktop_calendar.dart';
import '../../l10n/strings.dart';
import '../../ui/controls/list_cell.dart';
import '../../ui/load_state.dart';
import '../../ui/painting/desktop_dialog_style.dart';
import '../../ui/platform.dart';
import '../../ui/theme/theme.dart';
import 'controller.dart';
import 'draft_store.dart';
import 'folders/store.dart';
import 'models.dart';
import 'conversation_cell.dart';
import 'navigation.dart';

/// 列表和底边渐隐共用底色；横屏桌面界面使用桌面版配色，竖屏移动界面使用移动版配色。
Color chatsSurface(BuildContext context, TgPalette palette) =>
    tgIsDesktopLayout(context)
    ? DesktopDialogPalette.resolve(
        palette.brightness,
        amoled: palette.isAmoledNight,
      ).background
    : palette.surface;

/// 按滚动位置创建所需的对话行。`PageStorageKey` 用于恢复滚动位置。
class ChatsView extends StatefulWidget {
  const ChatsView({
    required this.controller,
    required this.strings,
    required this.onOpen,
    required this.slice,
    required this.folderId,
    this.topPadding = 0,
    this.bottomPadding = HomeNavigation.clearance,
    this.selected,
    this.onDelete,
    this.onMenu,
    super.key,
  });
  final HomeController controller;
  final Strings strings;
  final ValueChanged<Peer> onOpen;
  final ValueChanged<Conversation>? onDelete;
  final void Function(
    BuildContext anchor,
    Conversation conversation,
    Offset? position,
  )?
  onMenu;
  final String? selected;
  final double bottomPadding, topPadding;
  final FolderRows slice;
  final String folderId;

  @override
  State<ChatsView> createState() => _ChatsViewState();
}

class _ChatsViewState extends State<ChatsView> with WidgetsBindingObserver {
  DesktopShortCalendar? _calendar;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeLocales(List<Locale>? locales) => _refreshFormats();

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshFormats();
  }

  // 返回窗口时重新读取地区设置，不在滚动时反复读取。
  void _refreshFormats() {
    if (_calendar != null) setState(() => _calendar = null);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  // 尚未对照 iOS 及其他移动平台的会话日期规则。
  String _otherPlatformTime(DateTime d, DateTime now) {
    if (d.millisecondsSinceEpoch <= 0) return '';
    if (d.year == now.year && d.month == now.month && d.day == now.day) {
      return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
    }
    return '${d.month}/${d.day}';
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final strings = widget.strings;
    final palette = TgTheme.of(context);
    final list = AnimatedBuilder(
      animation: Listenable.merge([
        controller.chatLoading,
        controller.chatError,
        ChatDraftStore.instance,
      ]),
      builder: (context, _) {
        final rows = widget.slice.rows;
        final desktop = tgIsDesktopLayout(context);
        final mobile = !desktop;
        final calendar = desktop && rows.isNotEmpty
            ? _calendar ??= DesktopShortCalendar(
                defaultTargetPlatform,
                WidgetsBinding.instance.platformDispatcher.locale,
              )
            : null;
        final use24h = mobile && MediaQuery.alwaysUse24HourFormatOf(context);
        final now = DateTime.now();
        return LoadState(
          palette: palette,
          strings: strings,
          loading: controller.chatLoading.value,
          error: rows.isEmpty ? controller.chatError.value : null,
          emptyLabel: 'emptyChats',
          isEmpty: rows.isEmpty,
          onRetry: () => controller.refresh(force: true),
          child: ListView.builder(
            key: widget.folderId.isEmpty
                ? const PageStorageKey('chats')
                : PageStorageKey(('chats', widget.folderId)),
            padding: EdgeInsets.only(
              top: widget.topPadding,
              bottom: widget.bottomPadding,
            ),
            itemExtent: TgListCell.extent(context),
            findChildIndexCallback: widget.slice.indexOf,
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final c = rows[i];
              final draftText = ChatDraftStore.instance
                  .draftOf(c.peer.id)
                  .replaceAll(RegExp(r'\s+'), ' ')
                  .trim();
              return homeConversationCell(
                c,
                draftPrefix: draftText.isNotEmpty
                    ? '${strings('draftPrefix')}: '
                    : '',
                draftPreview: draftText.isNotEmpty ? draftText : null,
                time: mobile
                    ? androidDialogDateLabel(
                        strings,
                        c.sentAt,
                        now,
                        use24h: use24h,
                      )
                    : calendar != null
                    ? desktopDialogDateLabel(
                        strings,
                        c.sentAt,
                        now,
                        shortTime: calendar.time,
                        shortDate: calendar.date,
                      )
                    : _otherPlatformTime(c.sentAt, now),
                selected: widget.selected == c.peer.key,
                pinned: controller.isPinned(c.peer.key),
                onTap: () => widget.onOpen(c.peer),
                onLongPress: widget.onMenu == null && widget.onDelete != null
                    ? () => widget.onDelete!(c)
                    : null,
                onContextMenu: widget.onMenu == null
                    ? null
                    : (anchor, pos) => widget.onMenu!(anchor, c, pos),
              );
            },
          ),
        );
      },
    );
    return ColoredBox(color: chatsSurface(context, palette), child: list);
  }
}
