import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../../core/deep_link.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/bar.dart';
import '../../ui/button.dart';
import '../../ui/controls/menu.dart';
import '../../ui/desktop/desktop_box.dart';
import '../../ui/platform.dart';
import '../../ui/progress.dart';
import '../../ui/service_label.dart';
import '../../ui/theme/preferences.dart';
import '../../ui/theme/theme.dart';
import '../../ui/toast.dart';
import 'bubbles/bubble.dart';
import 'bubbles/bubble_tooltip.dart';
import 'bubbles/chat_markdown.dart';
import 'bubbles/desktop_bubble_tail.dart';
import 'controller.dart';
import 'message.dart';
import 'wallpaper/wallpaper.dart';

typedef _EditVersionItem = ({
  ChatMessage message,
  String versionLabel,
  DateTime timestamp,
});

/// 打开聊天式编辑历史独立页面，以真实气泡展示该消息当前与全部历史版本，并支持按时间切换正序/倒序。
Future<void> openEditHistoryPage({
  required BuildContext context,
  required Strings strings,
  required MessageController model,
  required ChatMessage message,
}) => pushTgAdaptivePage<void>(
  context,
  desktopWidth: 620,
  desktopHeight: 680,
  label: strings('editHistory'),
  (_) => _EditHistoryChatPage(model: model, message: message, strings: strings),
);

class _EditHistoryChatPage extends StatefulWidget {
  const _EditHistoryChatPage({
    required this.model,
    required this.message,
    required this.strings,
  });

  final MessageController model;
  final ChatMessage message;
  final Strings strings;

  @override
  State<_EditHistoryChatPage> createState() => _EditHistoryChatPageState();
}

class _EditHistoryChatPageState extends State<_EditHistoryChatPage> {
  final _scroll = ScrollController();
  final _wallpaperTick = ValueNotifier<int>(0);
  final _hoverTooltip = BubbleHoverTooltipController();
  DesktopBubbleTail? _tail;
  List<({String text, int contentType, DateTime editedAt})>? _records;
  String? _error;
  bool _newestFirst = true;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_hoverTooltip.hide);
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final desktop = tgIsDesktopLayout(context);
    if (desktop) {
      (_tail ??= DesktopBubbleTail()).resolve(
        createLocalImageConfiguration(context),
      );
    }
  }

  @override
  void dispose() {
    _scroll.removeListener(_hoverTooltip.hide);
    _scroll.dispose();
    _wallpaperTick.dispose();
    _hoverTooltip.dispose();
    _tail?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final items = await widget.model.loadEditHistory(widget.message);
      if (mounted) setState(() => _records = items);
    } on ClientError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  List<_EditVersionItem> _buildVersions(Strings s) {
    final original = widget.message;
    final raw = [...?_records];
    raw.sort((a, b) => a.editedAt.compareTo(b.editedAt));

    final chronological = <_EditVersionItem>[];
    var seq = 1;
    for (var i = 0; i < raw.length; i++) {
      final rec = raw[i];
      final isMd = rec.contentType == 3;
      final preview = isMd
          ? (chatMarkdownPreviews({'v': rec.text})['v'] ?? rec.text)
          : rec.text;
      final dt = rec.editedAt.millisecondsSinceEpoch > 0
          ? rec.editedAt
          : original.sentAt;
      String p2(int n) => n < 10 ? '0$n' : '$n';
      final msg = (
        id: '${original.id}_edit_$i',
        sequence: seq++,
        sentAt: dt,
        day: dt.year * 10000 + dt.month * 100 + dt.day,
        time: '${p2(dt.hour)}:${p2(dt.minute)}',
        text: preview,
        markdown: isMd ? rec.text : null,
        html: null,
        media: null,
        buttons: '',
        a2ui: null,
        sender: original.sender,
        senderTags: original.senderTags,
        senderId: original.senderId,
        senderAvatar: original.senderAvatar,
        quoteId: '',
        quoteText: '',
      quoteImage: null,
        edited: false,
        outgoing: original.outgoing,
        recalled: false,
        supported: true,
        pending: false,
        uploadId: null,
        call: null,
        sticker: null,
      );
      final label = i == 0
          ? s('editHistoryInitial')
          : s('editHistoryRevision').replaceFirst('{index}', '${i + 1}');
      chronological.add((message: msg, versionLabel: label, timestamp: dt));
    }

    final currentText = original.markdown ?? original.text;
    final duplicateLast =
        chronological.isNotEmpty &&
        (chronological.last.message.markdown ??
                chronological.last.message.text) ==
            currentText;
    if (duplicateLast) {
      final last = chronological.removeLast();
      chronological.add((
        message: original,
        versionLabel: s('editHistoryCurrent'),
        timestamp: last.timestamp.isAfter(original.sentAt)
            ? last.timestamp
            : original.sentAt,
      ));
    } else {
      final latestTs = chronological.isNotEmpty &&
              chronological.last.timestamp.isAfter(original.sentAt)
          ? chronological.last.timestamp
          : original.sentAt;
      chronological.add((
        message: original,
        versionLabel: s('editHistoryCurrent'),
        timestamp: latestTs,
      ));
    }

    return _newestFirst ? chronological.reversed.toList() : chronological;
  }

  Future<void> _copyMessage(ChatMessage msg) async {
    final text = msg.markdown ?? msg.text;
    if (text.trim().isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) showTgToast(context, widget.strings('copied'));
  }

  Future<void> _showBubbleMenu(
    BuildContext anchorContext,
    Offset globalPos,
    ChatMessage msg,
  ) async {
    final s = widget.strings;
    final choice = await showTgMenu(
      anchorContext,
      [TgMenuItem('copy', s('copy'), 'menu_copy_s')],
      label: s('editHistory'),
      position: globalPos,
    );
    if (choice == 'copy' && mounted) {
      await _copyMessage(msg);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final p = TgTheme.of(context);
    final desktop = tgIsDesktopLayout(context);
    final group = widget.model.peer.type == 2;
    final versions = _records == null ? null : _buildVersions(s);
    final countText = versions == null
        ? ''
        : s('editHistoryVersionCount').replaceFirst('{count}', '${versions.length}');
    final subtitle = [
      if (widget.message.sender.trim().isNotEmpty) widget.message.sender.trim(),
      if (countText.isNotEmpty) countText,
    ].join('  ');

    final sortLabel = s(_newestFirst ? 'sortNewestFirst' : 'sortOldestFirst');
    final sortButton = DecoratedBox(
      decoration: BoxDecoration(
        color: p.accentText.withValues(
          alpha: p.brightness == Brightness.dark ? 0.18 : 0.11,
        ),
        borderRadius: BorderRadius.circular(16),
      ),
      child: TgButton(
        key: const ValueKey('edit_history_sort_toggle'),
        label: sortLabel,
        radius: 16,
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
        onPressed: () {
          _hoverTooltip.hide();
          setState(() => _newestFirst = !_newestFirst);
          if (_scroll.hasClients) {
            _scroll.jumpTo(0);
          }
        },
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            TgIcon(
              'msg_contacts_time',
              size: 14,
              color: p.accentText,
            ),
            const SizedBox(width: 4),
            Text(
              sortLabel,
              style: Tg.text(
                12.5,
                color: p.accentText,
                weight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );

    final header = ColoredBox(
      color: p.bar.surface,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: Tg.barHeight,
          child: Row(
            children: [
              const SizedBox(width: 4),
              TgBarButton(
                'ic_ab_back',
                label: s('back'),
                onTap: () => Navigator.maybePop(context),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s('editHistory'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Tg.text(
                        17,
                        color: p.bar.title,
                        weight: FontWeight.w600,
                      ),
                    ),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Tg.text(12, color: p.secondaryText),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              sortButton,
              const SizedBox(width: 12),
            ],
          ),
        ),
      ),
    );

    final body = ChatWallpaper(
      updates: _wallpaperTick,
      child: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  _error!,
                  style: Tg.text(14, color: p.errorText),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : versions == null
          ? const Center(child: TgProgress())
          : versions.isEmpty
          ? Center(
              child: Text(
                s('editHistoryEmpty'),
                style: Tg.text(14, color: p.secondaryText),
              ),
            )
          : Builder(
              builder: (listContext) {
                final surface = ChatWallpaper.gradientOf(listContext);
                final desktopDateBg = desktop ? p.desktopDateBackground : null;
                return ListView.builder(
                  controller: _scroll,
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  itemCount: versions.length,
                  itemBuilder: (itemContext, index) {
                    final item = versions[index];
                    final exactTime = formatExactTimestamp(item.timestamp);
                    final msg = item.message;
                    final alignLeft =
                        desktop && TgPreferences.of(itemContext).alignMessagesLeftWide;
                    final alignRight = msg.outgoing && !alignLeft;
                    final avatarSize = desktop ? 33.0 : 36.0;
                    final avatar = TgAvatar(
                      id: msg.senderId.isNotEmpty ? msg.senderId : msg.sender,
                      name: msg.sender,
                      url: msg.senderAvatar,
                      size: avatarSize,
                    );
                    final bubble = MessageBubble(
                      key: ValueKey('edit_ver_${msg.id}_$_newestFirst'),
                      data: msg,
                      strings: s,
                      // 左侧展示头像时统一开启头像占位，避免私聊与左对齐自发消息气泡盖住头像。
                      group: group || !alignRight,
                      desktop: desktop,
                      forceAlignLeft: alignLeft,
                      tail: desktop ? _tail : null,
                      timeTooltip: exactTime,
                      onHoverTip: desktop
                          ? (tip) => _hoverTooltip.update(itemContext, tip)
                          : null,
                      onOpenLink: (href) {
                        final uri = Uri.tryParse(href);
                        if (uri != null) {
                          openChatLink(itemContext, s, uri);
                        }
                      },
                      onContextMenu: (pos) =>
                          _showBubbleMenu(itemContext, pos, msg),
                    );
                    final wrapped = alignRight
                        ? Stack(
                            children: [
                              Padding(
                                padding: EdgeInsetsDirectional.only(
                                  end: desktop ? 42 : 44,
                                ),
                                child: bubble,
                              ),
                              PositionedDirectional(
                                end: desktop ? 14 : 6,
                                bottom: desktop ? 6 : 4,
                                child: avatar,
                              ),
                            ],
                          )
                        : Stack(
                            children: [
                              bubble,
                              PositionedDirectional(
                                start: desktop ? 14 : 6,
                                bottom: desktop ? 6 : 4,
                                child: avatar,
                              ),
                            ],
                          );
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TgServiceLabel(
                          '${item.versionLabel}  $exactTime',
                          desktopBackground: desktopDateBg,
                          surface: surface,
                        ),
                        wrapped,
                        const SizedBox(height: 6),
                      ],
                    );
                  },
                );
              },
            ),
    );

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.maybePop(context),
      },
      child: Focus(
        autofocus: true,
        child: ColoredBox(
          color: p.surface,
          child: Column(
            children: [
              header,
              ColoredBox(
                color: p.divider,
                child: const SizedBox(height: 0.5, width: double.infinity),
              ),
              Expanded(child: body),
            ],
          ),
        ),
      ),
    );
  }
}
