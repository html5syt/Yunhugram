import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import '../../l10n/calendar.dart';
import '../../l10n/desktop_calendar.dart';
import '../../l10n/strings.dart';
import '../../ui/list_cell.dart';
import '../../ui/load_state.dart';
import '../../ui/painting/desktop_dialog_style.dart';
import '../../ui/theme.dart';
import 'controller.dart';
import 'models.dart';
import 'navigation.dart';

/// 列表和底边渐隐共用底色；桌面会话使用桌面版配色。
Color chatsSurface(TgPalette palette) => _desktop
    ? DesktopDialogPalette.resolve(palette.brightness).background
    : palette.surface;

bool get _desktop => switch (defaultTargetPlatform) {
  TargetPlatform.linux ||
  TargetPlatform.macOS ||
  TargetPlatform.windows => true,
  _ => false,
};

/// 按滚动位置创建所需的对话行。`PageStorageKey` 用于恢复滚动位置。
class ChatsView extends StatefulWidget {
  const ChatsView({
    required this.controller,
    required this.strings,
    required this.onOpen,
    this.bottomPadding = HomeNavigation.clearance,
    this.selected,
    this.onDelete,
    super.key,
  });
  final HomeController controller;
  final Strings strings;
  final ValueChanged<Peer> onOpen;
  final ValueChanged<Conversation>? onDelete;
  final String? selected;
  final double bottomPadding;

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
        controller.conversations,
        controller.chatLoading,
        controller.chatError,
      ]),
      builder: (context, _) {
        final rows = controller.conversations.value;
        final platform = defaultTargetPlatform;
        final android = platform == TargetPlatform.android;
        final calendar = _desktop && rows.isNotEmpty
            ? _calendar ??= DesktopShortCalendar(
                platform,
                WidgetsBinding.instance.platformDispatcher.locale,
              )
            : null;
        final use24h = android && MediaQuery.alwaysUse24HourFormatOf(context);
        final now = DateTime.now();
        return LoadState(
          palette: palette,
          strings: strings,
          loading: controller.chatLoading.value,
          error: controller.chatError.value,
          emptyLabel: 'emptyChats',
          isEmpty: rows.isEmpty,
          onRetry: () => controller.refresh(force: true),
          child: ListView.builder(
            key: const PageStorageKey('chats'),
            padding: EdgeInsets.only(bottom: widget.bottomPadding),
            itemExtent: TgListCell.extent(context),
            findChildIndexCallback: controller.conversationIndex,
            itemCount: rows.length,
            itemBuilder: (context, i) {
              final c = rows[i];
              return TgListCell(
                key: ValueKey(c.peer.key),
                id: c.peer.key,
                title: c.peer.title,
                subtitle: c.preview,
                avatar: c.peer.avatar,
                time: android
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
                unread: c.unread,
                muted: c.muted,
                mentioned: c.mentioned,
                desktopKind: switch (c.peer.type) {
                  2 => DesktopDialogKind.group,
                  3 => DesktopDialogKind.bot,
                  _ => DesktopDialogKind.person,
                },
                selected: widget.selected == c.peer.key,
                onTap: () => widget.onOpen(c.peer),
                onLongPress: widget.onDelete == null
                    ? null
                    : () => widget.onDelete!(c),
              );
            },
          ),
        );
      },
    );
    return ColoredBox(color: chatsSurface(palette), child: list);
  }
}
