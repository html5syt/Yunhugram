import 'dart:math' as math;
import 'package:flutter/foundation.dart' show ValueListenable, defaultTargetPlatform;
import 'package:flutter/widgets.dart';
import '../../../l10n/calendar.dart';
import '../../../l10n/desktop_calendar.dart';
import '../../../l10n/strings.dart';
import '../../../ui/avatar.dart';
import '../../../ui/button.dart';
import '../../../ui/glass/glass_sampling.dart';
import '../../../ui/load_state.dart';
import '../../../ui/service_label.dart';
import '../../../ui/motion.dart';
import '../../../ui/theme/theme.dart';
import '../bubbles/bubble.dart';
import '../attachment_kind.dart';
import '../media/page.dart';
import '../video/viewer.dart';
import '../voice/voice_playback.dart';
import '../../../ui/dialogs.dart';
import '../controller.dart';
import '../bubbles/desktop_bubble_tail.dart';
import '../info/group_roles.dart';
import 'history_date_visibility.dart';
import 'history_sliver.dart';
import 'history_top_layer.dart';
import '../message.dart';
import '../message_actions.dart';
import '../message_menu.dart';
import 'page_down_button.dart';

import 'history_rows.dart';
import '../wallpaper/wallpaper.dart';
import '../wallpaper/wallpaper_gradient.dart';

part 'history_item.dart';

/// 消息和加载提示变化时才更新列表。输入文字和发送进度不会更新列表。
class MessageHistory extends StatefulWidget {
  const MessageHistory({
    required this.model,
    required this.strings,
    required this.group,
    this.input,
    this.topObstruction = 0,
    this.desktop = false,
    this.selfId = '',
    this.jumpToMessageIndex,
    this.highlightedMessage,
    this.selectedIds = const {},
    this.onToggleSelect,
    this.onQuoteJump,
    this.onReply,
    this.onEdit,
    super.key,
  });
  final MessageController model;
  final Strings strings;
  final bool group;
  final Widget? input;
  final double topObstruction;
  final bool desktop;
  final String selfId;
  final ValueListenable<int?>? jumpToMessageIndex;
  final ValueListenable<({String id, int pulse})?>? highlightedMessage;
  final Set<String> selectedIds;
  final ValueChanged<ChatMessage>? onToggleSelect;
  final ValueChanged<String>? onQuoteJump;
  final ValueChanged<ChatMessage>? onReply;
  final ValueChanged<ChatMessage>? onEdit;

  @override
  State<MessageHistory> createState() => _MessageHistoryState();
}

class _MessageHistoryState extends State<MessageHistory>
    with SingleTickerProviderStateMixin {
  final _knownMessageIds = <String>{};
  final _freshMessageIds = <String>{};
  bool _historyPrimed = false;
  DesktopShortCalendar? _calendar;
  DesktopBubbleTail? _tail;
  final _scroll = ScrollController();
  final _showPageDown = ValueNotifier(false);
  final _pendingUnread = ValueNotifier(0);
  int? _lastTopSeq;

  bool _warmedOlder = false;

  @override
  void initState() {
    super.initState();
    widget.jumpToMessageIndex?.addListener(_onJumpRequest);
    widget.model.addListener(_onModelChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeWarmOlder());
  }

  void _onModelChanged() {
    _trackIncomingUnread();
    WidgetsBinding.instance.addPostFrameCallback((_) => _maybeWarmOlder());
  }

  /// 首屏加载满一页后静默预取一页历史消息，避免用户刚开始上滑就撞到边界。
  void _maybeWarmOlder() {
    if (!mounted || _warmedOlder || !_scroll.hasClients) return;
    final model = widget.model;
    if (model.messages.length < 20 ||
        !model.hasMore ||
        model.loading ||
        model.error != null) {
      return;
    }
    final pos = _scroll.position;
    final threshold = math.max(1800.0, pos.viewportDimension * 2.5);
    if (pos.extentAfter < threshold) {
      _warmedOlder = true;
      model.load(older: true);
    }
  }

  void _trackIncomingUnread() {
    final top = widget.model.messages.firstOrNull?.sequence;
    final prev = _lastTopSeq;
    _lastTopSeq = top;
    if (top == null || prev == null || top <= prev) return;
    if (!_showPageDown.value) return;
    var added = 0;
    for (final m in widget.model.messages) {
      if (m.sequence <= prev) break;
      if (!m.outgoing) added++;
    }
    if (added > 0) _pendingUnread.value += added;
  }

  void _onJumpRequest() {
    final msgIndex = widget.jumpToMessageIndex?.value;
    if (msgIndex == null || !_scroll.hasClients) return;
    final total = widget.model.messages.length;
    if (total == 0) return;
    final ratio = (msgIndex / total).clamp(0.0, 1.0);
    final target = _scroll.position.maxScrollExtent * ratio;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(target);
    } else {
      _scroll.animateTo(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }
  final _floatingDate = HistoryFloatingDate();
  late final _dateVisibility = HistoryDateVisibility(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dateVisibility.disableAnimations = MediaQuery.disableAnimationsOf(context);
    _resolveTail();
  }

  @override
  void didUpdateWidget(MessageHistory oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.desktop != oldWidget.desktop) _resolveTail();
    if (widget.jumpToMessageIndex != oldWidget.jumpToMessageIndex) {
      oldWidget.jumpToMessageIndex?.removeListener(_onJumpRequest);
      widget.jumpToMessageIndex?.addListener(_onJumpRequest);
    }
    if (widget.model != oldWidget.model) {
      oldWidget.model.removeListener(_onModelChanged);
      widget.model.addListener(_onModelChanged);
      _warmedOlder = false;
      _lastTopSeq = widget.model.messages.firstOrNull?.sequence;
      _pendingUnread.value = 0;
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeWarmOlder());
    }
  }

  void _resolveTail() {
    if (widget.desktop) {
      (_tail ??= DesktopBubbleTail()).resolve(
        createLocalImageConfiguration(context),
      );
    }
  }

  bool _onScroll(ScrollNotification event) {
    if (event.depth != 0) return false;
    final away = event.metrics.pixels > 160;
    if (_showPageDown.value != away) {
      _showPageDown.value = away;
      if (!away && _pendingUnread.value != 0) _pendingUnread.value = 0;
    }
    final delta = event is ScrollUpdateNotification
        ? event.scrollDelta ?? 0.0
        : 0.0;
    if (widget.desktop) {
      if (delta != 0) _dateVisibility.scrollDesktop(delta, _floatingDate);
    } else if (delta != 0) {
      _dateVisibility.scrollAndroid();
    } else if (event is ScrollEndNotification) {
      _dateVisibility.stopAndroid();
    }
    if (delta == 0) return false;

    final model = widget.model;
    final prefetchDistance = math.max(
      2000.0,
      event.metrics.viewportDimension * 3.0,
    );
    if (delta > 0 &&
        event.metrics.extentAfter < prefetchDistance &&
        model.hasMore &&
        !model.loading &&
        model.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            identical(widget.model, model) &&
            model.hasMore &&
            !model.loading &&
            model.error == null) {
          model.load(older: true);
        }
      });
    }
    return false;
  }

  void _scrollToBottom() {
    if (!_scroll.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(0);
    } else {
      _scroll.animateTo(
        0,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void dispose() {
    widget.jumpToMessageIndex?.removeListener(_onJumpRequest);
    widget.model.removeListener(_onModelChanged);
    _scroll.dispose();
    _showPageDown.dispose();
    _pendingUnread.dispose();
    _tail?.dispose();
    _dateVisibility.dispose();
    _floatingDate.dispose();
    super.dispose();
  }

  Widget _sampleContent(Widget sliver) =>
      widget.desktop ? sliver : TgGlassSliverSource(sliver: sliver);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.highlightedMessage == null
        ? widget.model
        : Listenable.merge([widget.model, widget.highlightedMessage!]),
    builder: (context, _) {
      final model = widget.model;
      final strings = widget.strings;
      final group = widget.group;
      final messages = model.messages;
      if (!_historyPrimed) {
        if (messages.isNotEmpty) {
          _historyPrimed = true;
          for (final m in messages) {
            _knownMessageIds.add(m.id);
          }
        }
      } else {
        for (final m in messages.take(6)) {
          if (_knownMessageIds.add(m.id)) {
            _freshMessageIds.add(m.id);
          }
        }
      }
      final rows = model.historyRows;
      final now = DateTime.now();
      final desktop = widget.desktop;
      final calendar = desktop
          ? _calendar ??= DesktopShortCalendar(
              defaultTargetPlatform,
              WidgetsBinding.instance.platformDispatcher.locale,
            )
          : null;
      final surface = desktop ? null : ChatWallpaper.gradientOf(context);
      final desktopDateBackground = desktop
          ? TgTheme.of(context).desktopDateBackground
          : null;
      final dateLabel = desktop ? desktopChatDateLabel : chatDateLabel;
      return LoadState(
        strings: strings,
        loading: model.loading,
        error: messages.isEmpty ? null : model.error,
        emptyLabel: 'emptyMessages',
        isEmpty: false,
        onRetry: model.retry,
        child: Stack(
          fit: StackFit.expand,
          children: [
            NotificationListener<ScrollNotification>(
              onNotification: _onScroll,
              child: HistoryTopLayer(
                date: messages.isEmpty ? null : _floatingDate,
                opacity: _dateVisibility.opacity,
                desktopDateBackground: desktopDateBackground,
                surface: surface,
                topObstruction: widget.topObstruction,
                child: CustomScrollView(
                  controller: _scroll,
                  reverse: true,
              semanticChildCount: rows.length + (model.hasMore ? 1 : 0),
              slivers: [
                // 倒序列表把首段固定在底边，历史消息可以从它后方滚过。
                if (widget.input case final input?)
                  PinnedHeaderSliver(child: input),
                if (messages.isEmpty)
                  _sampleContent(
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: LoadState(
                        strings: strings,
                        loading: model.loading,
                        error: model.error,
                        emptyLabel: 'emptyMessages',
                        isEmpty: true,
                        onRetry: model.retry,
                        child: const SizedBox.shrink(),
                      ),
                    ),
                  )
                else
                  _sampleContent(
                    HistorySliver(
                      rows: rows,
                      group: group,
                      strings: strings,
                      now: now,
                      desktop: desktop,
                      floatingDate: _floatingDate,
                      surface: surface,
                      topObstruction: widget.topObstruction,
                      delegate: SliverChildBuilderDelegate(
                        (context, index) => _buildHistoryRow(
                          context,
                          index,
                          model: model,
                          strings: strings,
                          group: group,
                          desktop: desktop,
                          rows: rows,
                          now: now,
                          calendar: calendar,
                          surface: surface,
                          desktopDateBackground: desktopDateBackground,
                          dateLabel: dateLabel,
                        ),
                        // 日期和渐变气泡按位置取色，只缓存固定配色的气泡。
                        addRepaintBoundaries: false,
                        findChildIndexCallback: rows.indexOf,
                        childCount: rows.length + (model.hasMore ? 1 : 0),
                      ),
                    ),
                  ),
                // 留白跟随历史滚动，不裁掉顶栏背后的消息。
                if (widget.topObstruction > 0 && messages.isNotEmpty)
                  SliverToBoxAdapter(
                    child: SizedBox(height: widget.topObstruction + 4),
                  ),
              ],
            ),
          ),
        ),
            PositionedDirectional(
              end: 12,
              bottom: widget.input != null ? 72 : 14,
              child: ListenableBuilder(
                listenable: Listenable.merge([_showPageDown, _pendingUnread]),
                builder: (_, _) => ChatPageDownButton(
                  visible: _showPageDown.value && messages.isNotEmpty,
                  unreadCount: _pendingUnread.value,
                  label: strings('scrollToBottom'),
                  desktop: desktop,
                  onPressed: _scrollToBottom,
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}
