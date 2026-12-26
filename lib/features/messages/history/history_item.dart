part of 'history.dart';

/// 组装单条聊天历史行（日期分隔、翻页按钮、语音/普通气泡与手势菜单）。
extension _MessageHistoryItem on MessageHistoryState {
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
                          Widget wrapUnread(Widget child) {
                            if (_unreadBannerMsgId != message.id) return child;
                            final p = TgTheme.of(context);
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 8),
                                  child: ColoredBox(
                                    color: p.surface.withValues(alpha: 0.88),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 5),
                                      child: Text(
                                        strings('unreadMessages'),
                                        textAlign: TextAlign.center,
                                        style: Tg.text(
                                          13,
                                          color: p.accentText,
                                          weight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                child,
                              ],
                            );
                          }
                          if (!message.recalled && message.call != null) {
                            final call = message.call!;
                            final callBubble = KeyedSubtree(
                              key: _keyForMessage(message.id),
                              child: CallMessageBubble(
                                key: row.key,
                                message: message,
                                call: call,
                                strings: strings,
                                desktop: desktop,
                                group: group,
                                surface: surface,
                                onJoin: () => widget.onJoinCall?.call(call),
                              ),
                            );
                            if (!desktop && group && !message.outgoing) {
                              return wrapUnread(
                                Stack(
                                  key: row.key,
                                  clipBehavior: Clip.none,
                                  children: [
                                    ConstrainedBox(
                                      constraints: const BoxConstraints(minHeight: 42),
                                      child: Align(
                                        alignment: AlignmentDirectional.bottomStart,
                                        child: callBubble,
                                      ),
                                    ),
                                    PositionedDirectional(
                                      start: 6,
                                      bottom: 4,
                                      child: GestureDetector(
                                        onTap: widget.onTapAvatar == null
                                            ? null
                                            : () => widget.onTapAvatar!(message),
                                        child: TgAvatar(
                                          id: message.senderId,
                                          name: message.sender,
                                          url: message.senderAvatar,
                                          size: 36,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            }
                            return wrapUnread(callBubble);
                          }
                          final roleBadge =
                              group && !message.outgoing && !message.recalled
                              ? resolveBubbleRole(
                                  strings: strings,
                                  roles: model.groupRoles,
                                  message: message,
                                )
                              : null;
                          final messageTags = chatMessageTags(message);
                          final roleTooltip = roleBadge == null
                              ? ''
                              : buildGroupRoleTooltip(
                                  strings: strings,
                                  badge: roleBadge,
                                  tags: messageTags,
                                );
                          final exactTime = formatExactTimestamp(message.sentAt);
                          final timeTooltip =
                              message.edited && !message.recalled
                              ? '$exactTime\n${strings('editedTapToView')}'
                              : exactTime;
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
                              onMedia:
                                  (message.recalled &&
                                          !TgPreferences.readOf(
                                            context,
                                          ).antiRecall) ||
                                      (uri == null &&
                                          message.a2ui == null &&
                                          message.html == null)
                                  ? null
                                  : (origin) async {
                                      if (uri == null && message.a2ui != null) {
                                        await openA2ui(
                                          context,
                                          strings,
                                          model,
                                          message,
                                        );
                                        return;
                                      }
                                      if (uri == null && message.html != null) {
                                        await openChatDocument(
                                          context,
                                          strings,
                                          strings('fullScreenViewHtml'),
                                          message.html!,
                                          author: message.sender,
                                          format: ChatDocumentFormat.html,
                                        );
                                        return;
                                      }
                                      if (message.sticker != null &&
                                          message.sticker!.packId > 0) {
                                        await showStickerPackSheet(
                                          context,
                                          client: model.client,
                                          strings: strings,
                                          packId: message.sticker!.packId,
                                          selfId: widget.selfId,
                                          onPickSticker: (pick) => unawaited(
                                            model.sendSticker(
                                              image: pick.key,
                                              expressionId: pick.expressionId,
                                              stickerItemId: pick.itemId,
                                              stickerPackId: pick.packId,
                                            ),
                                          ),
                                        );
                                        return;
                                      }
                                      if (media!.kind ==
                                          ChatAttachmentKind.audio) {
                                        if (uri == null) {
                                          if (context.mounted) {
                                            showTgToast(context, strings('voicePlayFailed'), error: true);
                                          }
                                          return;
                                        }
                                        try {
                                          await model.voice.toggle(
                                            message.id,
                                            uri,
                                            fallbackSeconds: media.seconds,
                                          );
                                        } on Exception {
                                          if (context.mounted) {
                                            showTgToast(context, strings('voicePlayFailed'), error: true);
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
                                          details: (
                                            sender: message.sender,
                                            sentAt: message.sentAt,
                                          ),
                                        );
                                        return;
                                      }
                                      if (media.kind ==
                                          ChatAttachmentKind.file) {
                                        await ChatFileDownloads.instance
                                            .activate(media);
                                        return;
                                      }
                                      final keepRecalled =
                                          TgPreferences.readOf(
                                            context,
                                          ).antiRecall;
                                      final galleryEntries = media.kind ==
                                              ChatAttachmentKind.image
                                          ? [
                                              for (final item
                                                  in model.messages.reversed)
                                                if ((!item.recalled ||
                                                        keepRecalled) &&
                                                    item.media?.kind ==
                                                        ChatAttachmentKind
                                                            .image &&
                                                    item.media?.uri != null)
                                                  (
                                                    id: item.id,
                                                    item: (
                                                      media: item.media!,
                                                      sender: item.sender,
                                                      sentAt: item.sentAt,
                                                    ),
                                                  ),
                                            ]
                                          : null;
                                      final gallery = galleryEntries == null
                                          ? null
                                          : [
                                              for (final g in galleryEntries)
                                                g.item,
                                            ];
                                      var start = galleryEntries == null
                                          ? 0
                                          : galleryEntries.indexWhere(
                                              (g) => g.id == message.id,
                                            );
                                      if (start < 0 && gallery != null) {
                                        start = gallery.indexWhere(
                                          (g) => g.media.uri == media.uri,
                                        );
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
                                  : () {
                                      if (_marqueeSuppressTap) return;
                                      widget.onToggleSelect!(message);
                                    },
                              quoteImageOverride: message.quoteImage ??
                                  _resolveQuotedImage(message),
                              onQuoteTap:
                                  (message.recalled &&
                                          !TgPreferences.readOf(
                                            context,
                                          ).antiRecall) ||
                                      (message.quoteId.isEmpty &&
                                          message.quoteText.isEmpty) ||
                                      widget.onQuoteJump == null
                                  ? null
                                  : () => widget.onQuoteJump!(message),
                              onOpenLink:
                                  message.recalled &&
                                      !TgPreferences.readOf(context).antiRecall
                                  ? null
                                  : (href) async {
                                      final link = parseChatLinkHref(href);
                                      if (link == null) return;
                                      await openChatLink(
                                        context,
                                        strings,
                                        link,
                                      );
                                    },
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
                                  : (pos) {
                                      if (!desktop &&
                                          widget.selectedIds.isNotEmpty &&
                                          widget.onSelectRange != null) {
                                        _setRangeLineTarget(message.id);
                                        return;
                                      }
                                      showMessageContextMenu(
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
                                      );
                                    },
                              senderRole: roleBadge?.text ?? '',
                              senderRoleKind:
                                  roleBadge?.kind ?? GroupRoleKind.none,
                              senderRoleColor: roleBadge?.customColor,
                              roleTooltip: roleTooltip,
                              timeTooltip: timeTooltip,
                              onHoverTip: desktop
                                  ? (tip) => _hoverTooltip.update(context, tip)
                                  : null,
                              onTapEdited:
                                  message.edited && !message.recalled
                                  ? () {
                                      _hoverTooltip.hide();
                                      showEditHistorySheet(
                                        context: context,
                                        strings: strings,
                                        model: model,
                                        message: message,
                                      );
                                    }
                                  : null,
                              onRole: roleBadge == null
                                  ? null
                                  : () {
                                      _hoverTooltip.hide();
                                      showGroupTags(
                                        context,
                                        strings,
                                        message.sender,
                                        messageTags,
                                        tagItems: chatMessageTagItems(message),
                                        roleLabel:
                                            roleBadge.kind ==
                                                    GroupRoleKind.owner ||
                                                roleBadge.kind ==
                                                    GroupRoleKind.admin
                                            ? roleBadge.text
                                            : null,
                                      );
                                    },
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
                              clipBehavior: Clip.none,
                              children: [
                                ConstrainedBox(
                                  constraints: const BoxConstraints(minHeight: 42),
                                  child: Align(
                                    alignment: AlignmentDirectional.bottomStart,
                                    child: child,
                                  ),
                                ),
                                PositionedDirectional(
                                  start: 6,
                                  bottom: 4,
                                  child: GestureDetector(
                                    onTap: widget.onTapAvatar == null
                                        ? null
                                        : () => widget.onTapAvatar!(message),
                                    child: TgAvatar(
                                      id: message.senderId,
                                      name: message.sender,
                                      url: message.senderAvatar,
                                      size: 36,
                                    ),
                                  ),
                                ),
                              ],
                            );
                          }

                          Widget withRangeLine(Widget child) {
                            final rangeTarget = _resolveRangeLineTargetId(
                              model.messages,
                            );
                            if (rangeTarget != message.id ||
                                widget.onSelectRange == null) {
                              return child;
                            }
                            return Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                child,
                                _SelectRangeLine(
                                  label: strings('selectUpToHere'),
                                  onTap: () {
                                    _setRangeLineTarget(null);
                                    widget.onSelectRange!(message);
                                  },
                                ),
                              ],
                            );
                          }

                          Widget withCollapseGap(Widget child) {
                            final gap = _topCollapseGaps[message.id];
                            if (gap == null) return child;
                            return Column(
                              key: row.key,
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                AnimatedBuilder(
                                  animation: gap.animation,
                                  builder: (_, _) => SizedBox(height: gap.height),
                                ),
                                child,
                              ],
                            );
                          }

                          if (message.media?.kind == ChatAttachmentKind.audio &&
                              (!message.recalled ||
                                  TgPreferences.readOf(context).antiRecall)) {
                            final voiceRow = withRangeLine(
                              KeyedSubtree(
                                key: _keyForMessage(message.id),
                                child: ValueListenableBuilder<VoicePlaybackState>(
                                  valueListenable: model.voice,
                                  builder: (_, state, _) => withPortraitAvatar(
                                    bubble(
                                      voiceState: state.id == message.id
                                          ? state
                                          : null,
                                    ),
                                  ),
                                ),
                              ),
                            );
                            return wrapUnread(
                              _topCollapseGaps.containsKey(message.id)
                                  ? withCollapseGap(voiceRow)
                                  : KeyedSubtree(key: row.key, child: voiceRow),
                            );
                          }
                          final hideRecalledBody =
                              message.recalled &&
                              !TgPreferences.readOf(context).antiRecall;
                          final isInlineRich =
                              !hideRecalledBody &&
                              message.media == null &&
                              (message.a2ui != null || message.html != null);
                          final Widget bubbleWidget = isInlineRich
                              ? InlineRichMessageBubble(
                                  message: message,
                                  model: model,
                                  strings: strings,
                                  group: group,
                                  desktop: desktop,
                                  desktopTime: calendar?.time(message.sentAt),
                                  tail: desktop ? _tail : null,
                                  senderRole: roleBadge?.text ?? '',
                                  senderRoleKind:
                                      roleBadge?.kind ?? GroupRoleKind.none,
                                  senderRoleColor: roleBadge?.customColor,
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
                                  onQuoteTap:
                                      (message.recalled &&
                                              !TgPreferences.readOf(
                                                context,
                                              ).antiRecall) ||
                                          (message.quoteId.isEmpty &&
                                              message.quoteText.isEmpty) ||
                                          widget.onQuoteJump == null
                                      ? null
                                      : () => widget.onQuoteJump!(message),
                                  selectionMode: widget.selectedIds.isNotEmpty,
                                  selected: widget.selectedIds.contains(
                                    message.id,
                                  ),
                                  onToggleSelect:
                                      message.recalled ||
                                          widget.onToggleSelect == null
                                      ? null
                                      : () {
                                          if (_marqueeSuppressTap) return;
                                          widget.onToggleSelect!(message);
                                        },
                                  onContextMenu:
                                      message.recalled ||
                                          widget.onReply == null ||
                                          widget.onEdit == null
                                      ? null
                                      : (pos) {
                                          if (!desktop &&
                                              widget.selectedIds.isNotEmpty &&
                                              widget.onSelectRange != null) {
                                            _setRangeLineTarget(message.id);
                                            return;
                                          }
                                          showMessageContextMenu(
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
                                          );
                                        },
                                  onTapEdited:
                                      message.edited && !message.recalled
                                      ? () {
                                          _hoverTooltip.hide();
                                          showEditHistorySheet(
                                            context: context,
                                            strings: strings,
                                            model: model,
                                            message: message,
                                          );
                                        }
                                      : null,
                                  onRole: roleBadge == null
                                      ? null
                                      : () {
                                          _hoverTooltip.hide();
                                          showGroupTags(
                                            context,
                                            strings,
                                            message.sender,
                                            messageTags,
                                            tagItems: chatMessageTagItems(
                                              message,
                                            ),
                                            roleLabel:
                                                roleBadge.kind ==
                                                        GroupRoleKind.owner ||
                                                    roleBadge.kind ==
                                                        GroupRoleKind.admin
                                                ? roleBadge.text
                                                : null,
                                          );
                                        },
                                )
                              : bubble();
                          final rowInner = withRangeLine(
                            KeyedSubtree(
                              key: _keyForMessage(message.id),
                              child: withPortraitAvatar(bubbleWidget),
                            ),
                          );
                          final built = _topCollapseGaps.containsKey(message.id)
                              ? withCollapseGap(rowInner)
                              : KeyedSubtree(key: row.key, child: rowInner);
                          if (_freshMessageIds.contains(message.id)) {
                            return _MessageEntryMotion(
                              key: ValueKey('entry_${message.id}'),
                              onDone: () => _freshMessageIds.remove(message.id),
                              child: built,
                            );
                          }
                          return wrapUnread(built);
  }

  Uri? _resolveQuotedImage(ChatMessage message) {
    if (message.quoteId.isEmpty) return null;
    for (final item in widget.model.messages) {
      if (item.id == message.quoteId) {
        final media = item.media;
        if (media != null && media.kind == ChatAttachmentKind.image) {
          return media.uri;
        }
        return null;
      }
    }
    return null;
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

/// 多选状态下以全宽横线与居中胶囊展示「选择到这里」，点击一次即可连选区间内的全部消息。
class _SelectRangeLine extends StatelessWidget {
  const _SelectRangeLine({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final dark = palette.brightness == Brightness.dark;
    final accent = palette.accentText;
    final lineColor = accent.withValues(alpha: dark ? 0.55 : 0.48);
    return GestureDetector(
      key: const ValueKey('select_up_to_here_line'),
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        child: Row(
          children: [
            Expanded(
              child: ColoredBox(
                color: lineColor,
                child: const SizedBox(height: 1.5),
              ),
            ),
            const SizedBox(width: 10),
            DecoratedBox(
              decoration: BoxDecoration(
                color: accent.withValues(alpha: dark ? 0.22 : 0.14),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: accent.withValues(alpha: dark ? 0.45 : 0.36),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 4,
                ),
                child: Text(
                  label,
                  style: Tg.text(
                    12.5,
                    color: accent,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ColoredBox(
                color: lineColor,
                child: const SizedBox(height: 1.5),
              ),
            ),
          ],
        ),
      ),
    );
  }

}
