part of 'history.dart';

/// 构建单条聊天历史行（日期分隔、翻页按钮、语音/普通气泡与手势菜单）。
extension _MessageHistoryItem on _MessageHistoryState {
  Widget _buildHistoryRow(
    BuildContext context,
    int index, {
    required MessageController model,
    required Strings strings,
    required bool group,
    required bool desktop,
    required HistoryRows rows,
    required DateTime now,
    required DesktopShortCalendar? calendar,
    required WallpaperGradient? surface,
    required Color? desktopDateBackground,
    required String Function(Strings, DateTime, DateTime) dateLabel,
  }) {
                          if (index == rows.length) {
                            if (model.error == null) {
                              return const SizedBox(height: 12);
                            }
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
                            return MessageBubble(
                              key: key,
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
                                      final gallery = media.kind ==
                                              ChatAttachmentKind.image
                                          ? [
                                              for (final item
                                                  in model.messages.reversed)
                                                if (!item.recalled &&
                                                    item.media?.kind ==
                                                        ChatAttachmentKind
                                                            .image &&
                                                    item.media?.uri != null)
                                                  (
                                                    media: item.media!,
                                                    sender: item.sender,
                                                    sentAt: item.sentAt,
                                                  ),
                                            ]
                                          : null;
                                      final start = gallery == null
                                          ? 0
                                          : gallery.indexWhere(
                                              (g) => g.media.uri == media.uri,
                                            );
                                      await openChatMedia(
                                        context,
                                        strings,
                                        media,
                                        origin: origin,
                                        details: (
                                          sender: message.sender,
                                          sentAt: message.sentAt,
                                        ),
                                        gallery: gallery,
                                        initialIndex: start < 0 ? 0 : start,
                                      );
                                    },
                              data: message,
                              selectionMode: widget.selectedIds.isNotEmpty,
                              selected: widget.selectedIds.contains(message.id),
                              onToggleSelect:
                                  message.recalled ||
                                      widget.onToggleSelect == null
                                  ? null
                                  : () => widget.onToggleSelect!(message),
                              onQuoteTap:
                                  message.recalled ||
                                      message.quoteId.isEmpty ||
                                      widget.onQuoteJump == null
                                  ? null
                                  : () => widget.onQuoteJump!(message.quoteId),
                              highlightPulse:
                                  widget.highlightedMessage?.value?.id ==
                                      message.id
                                  ? widget.highlightedMessage!.value!.pulse
                                  : 0,
                              onQuickReply:
                                  message.recalled ||
                                      widget.selectedIds.isNotEmpty ||
                                      widget.onReply == null
                                  ? null
                                  : () => widget.onReply!(message),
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
                                      onSelect: widget.onToggleSelect,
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
                          }
                          Widget withPortraitAvatar(Widget child, {Key? key}) {
                            final joinBelow = rows.joinsNeighbor(
                              row,
                              -1,
                              group: group,
                              desktop: desktop,
                            );
                            if (desktop || !group || message.outgoing || joinBelow) {
                              return child;
                            }
                            return Stack(
                              key: key,
                              children: [
                                child,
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
                          final built = withPortraitAvatar(bubble(key: row.key));
                          if (_freshMessageIds.contains(message.id)) {
                            return _MessageEntryMotion(
                              key: ValueKey('entry_${message.id}'),
                              onDone: () => _freshMessageIds.remove(message.id),
                              child: built,
                            );
                          }
                          return built;
  }
}


/// 复刻 Telegram 新发送/收到消息时的柔和上滑淡入动效（200ms EASE_OUT_QUINT，滚动旧历史零开销）。
class _MessageEntryMotion extends StatelessWidget {
  const _MessageEntryMotion({
    required this.child,
    required this.onDone,
    super.key,
  });

  final Widget child;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final duration = TgMotion.of(context, TgMotion.messageEntry);
    if (duration == Duration.zero) {
      onDone();
      return child;
    }
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0, end: 1),
      duration: duration,
      curve: TgMotion.easeOutQuint,
      onEnd: onDone,
      child: child,
      builder: (_, t, child) => Opacity(
        opacity: t,
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - t)),
          child: child,
        ),
      ),
    );
  }
}
