import 'package:flutter/widgets.dart';

import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/progress.dart';
import '../../ui/theme/theme.dart';
import 'chat_search_controller.dart';

/// 参照 Telegram Desktop `HistoryView::ComposeSearch` 的聊天内搜索结果列表：
/// 滚动接近底部时自动调用 [onLoadMore] 拉取服务端更早页，点击任一条即定位到对应历史消息。
class ChatSearchResultsList extends StatelessWidget {
  const ChatSearchResultsList({
    required this.results,
    required this.activeIndex,
    required this.query,
    required this.desktop,
    required this.loadingMore,
    required this.hasMore,
    required this.onSelect,
    required this.onLoadMore,
    super.key,
  });

  final List<ChatSearchHit> results;
  final int activeIndex;
  final String query;
  final bool desktop;
  final bool loadingMore;
  final bool hasMore;
  final ValueChanged<int> onSelect;
  final VoidCallback onLoadMore;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final bg = desktop
        ? palette.desktopHeader.surface
        : palette.bar.surface.withValues(alpha: 0.98);
    final ink = palette.primaryText;
    final muted = palette.secondaryText;
    final accent = palette.accentText;
    final qLower = query.trim().toLowerCase();

    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 276),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: bg,
          border: Border(
            bottom: BorderSide(color: palette.divider, width: 0.5),
          ),
        ),
        child: NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (hasMore &&
                !loadingMore &&
                n.metrics.extentAfter < 140) {
              onLoadMore();
            }
            return false;
          },
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: results.length + (loadingMore ? 1 : 0),
            itemBuilder: (context, index) {
              if (index >= results.length) {
                return const SizedBox(
                  height: 36,
                  child: Center(child: TgProgress(size: 16)),
                );
              }
              final hit = results[index];
              final selected = index == activeIndex;
              final titleStyle = desktop
                  ? tgDesktopText(13, ink, semibold: true)
                  : Tg.text(14, color: ink, weight: FontWeight.w600);
              final timeStyle = desktop
                  ? tgDesktopText(11.5, muted)
                  : Tg.text(12, color: muted);
              final bodyStyle = desktop
                  ? tgDesktopText(12.5, muted)
                  : Tg.text(13, color: muted);

              return DecoratedBox(
                decoration: BoxDecoration(
                  color: selected
                      ? accent.withValues(alpha: 0.10)
                      : const Color(0x00000000),
                ),
                child: TgButton(
                  label: hit.senderName.isNotEmpty ? hit.senderName : hit.content,
                  radius: 0,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  onPressed: () => onSelect(index),
                  child: Row(
                    children: [
                      TgAvatar(
                        id: hit.senderName.isNotEmpty ? hit.senderName : hit.id,
                        name: hit.senderName.isNotEmpty ? hit.senderName : '#',
                        url: hit.avatarUrl,
                        size: 36,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    hit.senderName.isNotEmpty
                                        ? hit.senderName
                                        : hit.id,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: titleStyle,
                                  ),
                                ),
                                if (hit.timeText.isNotEmpty) ...[
                                  const SizedBox(width: 8),
                                  Text(hit.timeText, style: timeStyle),
                                ],
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text.rich(
                              _highlightSnippet(
                                hit.content.replaceAll('\n', ' ').trim(),
                                qLower,
                                bodyStyle,
                                accent,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  TextSpan _highlightSnippet(
    String text,
    String qLower,
    TextStyle base,
    Color accent,
  ) {
    if (text.isEmpty || qLower.isEmpty) return TextSpan(text: text, style: base);
    final lower = text.toLowerCase();
    final idx = lower.indexOf(qLower);
    if (idx < 0) return TextSpan(text: text, style: base);
    final start = idx > 18 ? idx - 18 : 0;
    final prefix = start > 0 ? '…' : '';
    final slice = text.substring(start);
    final matchStart = idx - start;
    final matchEnd = (matchStart + qLower.length).clamp(0, slice.length);
    return TextSpan(
      style: base,
      children: [
        if (prefix.isNotEmpty) TextSpan(text: prefix),
        if (matchStart > 0) TextSpan(text: slice.substring(0, matchStart)),
        TextSpan(
          text: slice.substring(matchStart, matchEnd),
          style: base.copyWith(color: accent, fontWeight: FontWeight.w600),
        ),
        if (matchEnd < slice.length) TextSpan(text: slice.substring(matchEnd)),
      ],
    );
  }
}
