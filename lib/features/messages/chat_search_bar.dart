import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../../ui/controls/editable_text.dart';

import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/progress.dart';
import '../../ui/theme/theme.dart';
import 'chat_search_controller.dart';
import 'chat_search_results.dart';
import 'message.dart';

/// 复刻 Telegram 聊天内搜索条：平滑展开于顶栏下方，支持关键词筛选与上下跳转。
class ChatSearchBar extends StatelessWidget {
  const ChatSearchBar({
    required this.visible,
    required this.controller,
    required this.focusNode,
    required this.strings,
    required this.desktop,
    required this.matchCount,
    required this.activeMatch,
    required this.onPrev,
    required this.onNext,
    required this.onClose,
    this.loading = false,
    this.loadingMore = false,
    this.hasMore = false,
    this.results = const [],
    this.showResultsList = false,
    this.onToggleResultsList,
    this.onSelectHit,
    this.onLoadMore,
    this.onSubmit,
    super.key,
  });

  static const double height = 46;

  final bool visible, desktop, loading, loadingMore, hasMore, showResultsList;
  final TextEditingController controller;
  final FocusNode focusNode;
  final Strings strings;
  final int matchCount, activeMatch;
  final List<ChatSearchHit> results;
  final VoidCallback onPrev, onNext, onClose;
  final VoidCallback? onToggleResultsList, onLoadMore, onSubmit;
  final ValueChanged<int>? onSelectHit;

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) => SizeTransition(
        alignment: Alignment.topCenter,
        sizeFactor: animation,
        child: FadeTransition(opacity: animation, child: child),
      ),
      child: !visible
          ? const SizedBox.shrink(key: ValueKey('chat_search_hidden'))
          : _SearchBarContent(
              key: const ValueKey('chat_search_visible'),
              controller: controller,
              focusNode: focusNode,
              strings: strings,
              desktop: desktop,
              matchCount: matchCount,
              activeMatch: activeMatch,
              loading: loading,
              loadingMore: loadingMore,
              hasMore: hasMore,
              results: results,
              showResultsList: showResultsList,
              onPrev: onPrev,
              onNext: onNext,
              onClose: onClose,
              onToggleResultsList: onToggleResultsList,
              onSelectHit: onSelectHit,
              onLoadMore: onLoadMore,
              onSubmit: onSubmit,
            ),
    );
  }
}

/// 在当前已加载消息中按不区分大小写的关键词匹配，返回从新到旧的消息索引列表。
List<int> findChatMessageMatches(List<ChatMessage> messages, String rawQuery) {
  final q = rawQuery.trim().toLowerCase();
  if (q.isEmpty) return const [];
  final hits = <int>[];
  for (var i = 0; i < messages.length; i++) {
    final m = messages[i];
    if (m.recalled) continue;
    final haystack = [
      m.text,
      if (m.markdown != null) m.markdown!,
      if (m.media != null && m.media!.name.isNotEmpty) m.media!.name,
      m.sender,
    ].join('\n').toLowerCase();
    if (haystack.contains(q)) hits.add(i);
  }
  return hits;
}

class _SearchBarContent extends StatelessWidget {
  const _SearchBarContent({
    required this.controller,
    required this.focusNode,
    required this.strings,
    required this.desktop,
    required this.matchCount,
    required this.activeMatch,
    required this.loading,
    required this.loadingMore,
    required this.hasMore,
    required this.results,
    required this.showResultsList,
    required this.onPrev,
    required this.onNext,
    required this.onClose,
    this.onToggleResultsList,
    this.onSelectHit,
    this.onLoadMore,
    this.onSubmit,
    super.key,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final Strings strings;
  final bool desktop, loading, loadingMore, hasMore, showResultsList;
  final int matchCount, activeMatch;
  final List<ChatSearchHit> results;
  final VoidCallback onPrev, onNext, onClose;
  final VoidCallback? onToggleResultsList, onLoadMore, onSubmit;
  final ValueChanged<int>? onSelectHit;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final bg = desktop
        ? palette.desktopHeader.surface
        : palette.bar.surface.withValues(alpha: 0.96);
    final ink = palette.primaryText;
    final muted = palette.secondaryText;
    final style = desktop ? tgDesktopText(13, ink) : Tg.text(15, color: ink);
    final counter = controller.text.trim().isEmpty
        ? ''
        : loading && matchCount == 0
        ? ''
        : matchCount == 0
        ? strings('noResults')
        : '${activeMatch + 1} / $matchCount${hasMore ? '+' : ''}';

    final bar = DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        borderRadius: desktop ? null : BorderRadius.circular(18),
        border: desktop
            ? Border(bottom: BorderSide(color: palette.divider, width: 0.5))
            : Border.all(
                color: palette.divider.withValues(alpha: 0.6),
                width: 0.5,
              ),
        boxShadow: desktop
            ? null
            : const [
                BoxShadow(
                  color: Color(0x18000000),
                  blurRadius: 10,
                  offset: Offset(0, 2),
                ),
              ],
      ),
      child: SizedBox(
          height: ChatSearchBar.height,
          child: Row(
            children: [
              const SizedBox(width: 14),
              TgIcon('msg_search', size: 20, color: muted),
              const SizedBox(width: 10),
              Expanded(
                child: Stack(
                  alignment: AlignmentDirectional.centerStart,
                  children: [
                    if (controller.text.isEmpty)
                      IgnorePointer(
                        child: Text(
                          strings('chatSearch'),
                          style: style.copyWith(color: muted),
                        ),
                      ),
                    TgEditableText(
                      controller: controller,
                      focusNode: focusNode,
                      style: style,
                      cursorColor: palette.accentText,
                      backgroundCursorColor: bg,
                      selectionColor: palette.desktopSearch.selection,
                      textInputAction: TextInputAction.search,
                      selectAllOnFocus: false,
                      onTapOutside: (_) {},
                      onSubmitted: (_) => (onSubmit ?? onNext)(),
                    ),
                  ],
                ),
              ),
              if (loading)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8),
                  child: TgProgress(size: 15),
                ),
              if (counter.isNotEmpty)
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: results.isNotEmpty ? onToggleResultsList : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    child: Text(
                      counter,
                      style: desktop
                          ? tgDesktopText(12, muted)
                          : Tg.text(13, color: muted),
                    ),
                  ),
                ),
              _StepButton(
                label: strings('prevMatch'),
                up: true,
                enabled: matchCount > 0,
                color: muted,
                onTap: onPrev,
              ),
              _StepButton(
                label: strings('nextMatch'),
                up: false,
                enabled: matchCount > 0,
                color: muted,
                onTap: onNext,
              ),
              SizedBox(
                width: 38,
                height: ChatSearchBar.height,
                child: TgButton(
                  label: strings('cancel'),
                  padding: EdgeInsets.zero,
                  onPressed: onClose,
                  child: Center(
                    child: TgIcon('miniplayer_close', size: 18, color: muted),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        bar,
        if (showResultsList && results.isNotEmpty && onSelectHit != null)
          ChatSearchResultsList(
            results: results,
            activeIndex: activeMatch,
            query: controller.text,
            desktop: desktop,
            loadingMore: loadingMore,
            hasMore: hasMore,
            onSelect: onSelectHit!,
            onLoadMore: onLoadMore ?? () {},
          ),
      ],
    );
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): onClose,
        const SingleActivator(LogicalKeyboardKey.enter): onSubmit ?? onNext,
        const SingleActivator(LogicalKeyboardKey.enter, shift: true): onPrev,
      },
      child: desktop
          ? content
          : Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 2),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: content,
              ),
            ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.label,
    required this.up,
    required this.enabled,
    required this.color,
    required this.onTap,
  });

  final String label;
  final bool up, enabled;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 34,
    height: ChatSearchBar.height,
    child: TgButton(
      label: label,
      padding: EdgeInsets.zero,
      onPressed: enabled ? onTap : null,
      child: Center(
        child: CustomPaint(
          size: const Size.square(14),
          painter: _ChevronStepPainter(
            enabled ? color : color.withValues(alpha: 0.35),
            up: up,
          ),
        ),
      ),
    ),
  );
}

class _ChevronStepPainter extends CustomPainter {
  const _ChevronStepPainter(this.color, {required this.up});
  final Color color;
  final bool up;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..isAntiAlias = true
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final path = up
        ? (Path()
            ..moveTo(2, 9.5)
            ..lineTo(7, 4.5)
            ..lineTo(12, 9.5))
        : (Path()
            ..moveTo(2, 4.5)
            ..lineTo(7, 9.5)
            ..lineTo(12, 4.5));
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_ChevronStepPainter old) =>
      old.color != color || old.up != up;
}
