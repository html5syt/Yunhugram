import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/widgets.dart';
import '../../../l10n/calendar.dart';
import '../../../l10n/desktop_calendar.dart';
import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/glass/glass_sampling.dart';
import '../../../ui/load_state.dart';
import '../../../ui/service_label.dart';
import '../../../ui/theme/theme.dart';
import '../bubbles/bubble.dart';
import '../bubbles/swipe_reply.dart';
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
import '../wallpaper/wallpaper.dart';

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
  final ValueChanged<ChatMessage>? onReply;
  final ValueChanged<ChatMessage>? onEdit;

  @override
  State<MessageHistory> createState() => _MessageHistoryState();
}

class _MessageHistoryState extends State<MessageHistory>
    with SingleTickerProviderStateMixin {
  DesktopShortCalendar? _calendar;
  DesktopBubbleTail? _tail;
  final _scroll = ScrollController();
  final _showPageDown = ValueNotifier(false);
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
    if (_showPageDown.value != away) _showPageDown.value = away;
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
    if (delta > 0 &&
        event.metrics.extentAfter < 180 &&
        model.hasMore &&
        !model.loading &&
        model.error == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            identical(widget.model, model) &&
            model.hasMore &&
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
    _scroll.dispose();
    _showPageDown.dispose();
    _tail?.dispose();
    _dateVisibility.dispose();
    _floatingDate.dispose();
    super.dispose();
  }

  Widget _sampleContent(Widget sliver) =>
      widget.desktop ? sliver : TgGlassSliverSource(sliver: sliver);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      final model = widget.model;
      final strings = widget.strings;
      final group = widget.group;
      final messages = model.messages;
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
                        (context, index) {
                          if (index == rows.length) {
                            return TgTextButton(
                              strings('older'),
                              onPressed: () => model.load(older: true),
                            );
                          }
                          final row = rows[index];
                          if (row.isDate) {
                            return TgServiceLabel(
                              dateLabel(strings, row.date, now),
                              desktopBackground: desktopDateBackground,
                              heading: true,
                              surface: surface,
                              key: row.key,
                            );
                          }
                          final message = rows.messageAt(row);
                          final tagged = message.senderTags.isNotEmpty;
                          final role =
                              group && !message.outgoing && !message.recalled
                              ? model.groupRoles?.title(
                                      message.senderId,
                                      tagged,
                                    ) ??
                                    (tagged ? 'groupMember' : null)
                              : null;
                          Widget bubble({
                            VoicePlaybackState? voiceState,
                            Key? key,
                          }) {
                            final media = message.media;
                            final uri = media?.uri;
                            final actions = messageActions(
                              message,
                              strings,
                              playing: voiceState?.playing == true,
                            );
                            final cell = MessageBubble(
                              key: widget.onReply == null ? key : null,
                              actions: actions,
                              voicePlayback: voiceState,
                              onVoiceSeek:
                                  !message.recalled &&
                                      media?.kind == ChatAttachmentKind.audio &&
                                      uri != null
                                  ? (fraction) => model.voice.seek(
                                      message.id,
                                      uri,
                                      fraction,
                                      fallbackSeconds: media!.seconds,
                                    )
                                  : null,
                              onAction: actions.isEmpty
                                  ? null
                                  : (action) => activateMessageAction(
                                      context,
                                      strings,
                                      model,
                                      message,
                                      action,
                                    ),
                              onMedia: message.recalled || uri == null
                                  ? null
                                  : (origin) async {
                                      if (media!.kind ==
                                          ChatAttachmentKind.audio) {
                                        try {
                                          await model.voice.toggle(
                                            message.id,
                                            uri,
                                            fallbackSeconds: media.seconds,
                                          );
                                        } on Exception {
                                          if (context.mounted) {
                                            await noticeTg(
                                              context,
                                              strings,
                                              strings('voicePlayFailed'),
                                            );
                                          }
                                        }
                                        return;
                                      }
                                      if (media.kind ==
                                          ChatAttachmentKind.video) {
                                        await openChatVideo(
                                          context,
                                          strings,
                                          media,
                                        );
                                        return;
                                      }
                                      await openChatMedia(
                                        context,
                                        strings,
                                        media,
                                        origin: origin,
                                        details: (
                                          sender: message.sender,
                                          sentAt: message.sentAt,
                                        ),
                                      );
                                    },
                              data: message,
                              onContextMenu:
                                  message.recalled ||
                                      widget.onReply == null ||
                                      widget.onEdit == null
                                  ? null
                                  : (pos) => showMessageContextMenu(
                                      context: context,
                                      globalPosition: pos,
                                      strings: strings,
                                      model: model,
                                      message: message,
                                      onReply: widget.onReply!,
                                      onEdit: widget.onEdit!,
                                      canRecall:
                                          group &&
                                          widget.selfId.isNotEmpty &&
                                          model.groupRoles?.title(
                                                widget.selfId,
                                                false,
                                              ) !=
                                              null,
                                    ),
                              senderRole: role == null ? '' : strings(role),
                              onRole: role == null
                                  ? null
                                  : () => showGroupTags(
                                      context,
                                      strings,
                                      message.sender,
                                      chatMessageTags(message),
                                    ),
                              strings: strings,
                              group: group,
                              desktop: desktop,
                              desktopTime: calendar?.time(message.sentAt),
                              tail: desktop ? _tail : null,
                              joinAbove: rows.joinsNeighbor(
                                row,
                                1,
                                group: group,
                                desktop: desktop,
                              ),
                              joinBelow: rows.joinsNeighbor(
                                row,
                                -1,
                                group: group,
                                desktop: desktop,
                              ),
                            );
                            if (widget.onReply == null || message.recalled) {
                              return cell;
                            }
                            return SwipeToReply(
                              key: key,
                              enabled: true,
                              desktop: desktop,
                              onReply: () => widget.onReply!(message),
                              child: cell,
                            );
                          }

                          if (message.media?.kind == ChatAttachmentKind.audio &&
                              !message.recalled) {
                            return ValueListenableBuilder<VoicePlaybackState>(
                              key: row.key,
                              valueListenable: model.voice,
                              builder: (_, state, _) => bubble(
                                voiceState: state.id == message.id
                                    ? state
                                    : null,
                              ),
                            );
                          }
                          return bubble(key: row.key);
                        },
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
              child: ValueListenableBuilder<bool>(
                valueListenable: _showPageDown,
                builder: (_, visible, _) => ChatPageDownButton(
                  visible: visible && messages.isNotEmpty,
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
