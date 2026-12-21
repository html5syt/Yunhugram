part of 'page.dart';

/// 聊天附件选取、表情面板停靠与移动端/桌面端输入区拼装。
extension _MessagePageComposer on _MessagePageState {
  Future<void> _handlePaste() async {
    final imagePath = await readClipboardImage();
    if (!mounted) return;
    if (imagePath != null) {
      final pasted = await showPasteImageDialog(
        context,
        imagePath,
        widget.strings,
      );
      if (pasted.confirmed && mounted) {
        try {
          if (await _model.sendAttachments([
                (kind: ChatAttachmentKind.image, path: imagePath, duration: null),
              ]) &&
              mounted) {
            if (pasted.caption.isNotEmpty) {
              await _model.send(pasted.caption);
            }
            if (mounted) widget.onSent?.call();
          }
        } on ClientError catch (e) {
          if (mounted) showTgToast(context, e.message, error: true);
        }
      }
      return;
    }
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text;
    if (!mounted || text == null || text.isEmpty) return;
    final value = _input.value;
    final sel = value.selection;
    final start = sel.isValid ? sel.start : value.text.length;
    final end = sel.isValid ? sel.end : value.text.length;
    final next = value.text.replaceRange(start, end, text);
    _input.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: start + text.length),
    );
  }

  Widget _withImagePaste(Widget child) => Actions(
    actions: {
      PasteTextIntent: CallbackAction<PasteTextIntent>(
        onInvoke: (_) {
          _handlePaste();
          return null;
        },
      ),
    },
    child: child,
  );

  Future<void> _attach(BuildContext anchor) async {
    if (_choosingAttachment || _model.sending.value) return;
    _choosingAttachment = true;
    final generation = widget.generation;
    final peer = widget.peer;
    final s = widget.strings;
    try {
      final selection = await pickChatAttachments(
        anchor,
        context,
        s,
        peer.title,
      );
      if (!mounted ||
          selection.items.isEmpty ||
          widget.generation != generation ||
          widget.peer.key != peer.key) {
        return;
      }
      if (await _model.sendAttachments(selection.items) && mounted) {
        if (selection.caption.isNotEmpty) {
          await _model.send(selection.caption);
        }
        if (mounted) widget.onSent?.call();
      }
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    } on PlatformException {
      if (mounted) showTgToast(context, s('attachmentOpenFailed'), error: true);
    } on FileSystemException {
      if (mounted) showTgToast(context, s('attachmentOpenFailed'), error: true);
    } finally {
      _choosingAttachment = false;
    }
  }

  Widget _history({
    Widget? input,
    double topObstruction = 0,
    bool desktop = false,
  }) => MessageHistory(
    key: _historyKey,
    model: _model,
    strings: widget.strings,
    group: widget.peer.type == 2,
    topObstruction: topObstruction,
    input: input,
    desktop: desktop,
    selfId: widget.selfId ?? '',
    selfName: widget.selfName,
    selfAvatar: widget.selfAvatar,
    onTapAvatar: _openSenderProfile,
    jumpToMessageIndex: _jumpToIndex,
    highlightedMessage: _highlighted,
    selectedIds: _selectedIds,
    onToggleSelect: _toggleSelect,
    onSelectRange: _selectRangeTo,
    onMarqueeSelect: _applyMarqueeSelection,
    onQuoteJump: _jumpToQuote,
    onReply: _startReply,
    onEdit: _startEdit,
    onJoinCall: (call) =>
        unawaited(_joinLiveRoom(roomId: call.roomId, title: call.title)),
    initialUnreadCount: widget.initialUnreadCount,
    onReachedBottom: widget.onReachedBottom,
  );

  void _closeEmoji() {
    if (!_emojiOpen) return;
    _emojiPanel.currentState?.closeSearch();
    _update(() => _emojiOpen = false);
  }

  void _inputFocusChanged() {
    if (_inputFocus.hasFocus) _closeEmoji();
  }

  void _toggleEmoji() {
    if (_emojiOpen) {
      _closeEmoji();
      _inputFocus.requestFocus();
    } else {
      _inputFocus.unfocus();
      _update(() => _emojiOpen = true);
    }
  }

  Future<void> _sendSticker(StickerPick pick) async {
    final parentId = _replyTo?.id;
    try {
      final ok = await _model.sendSticker(
        image: pick.key,
        expressionId: pick.expressionId,
        stickerItemId: pick.itemId,
        stickerPackId: pick.packId,
        parentId: parentId,
      );
      if (ok && mounted) {
        if (_replyTo != null) _cancelBanner();
        widget.onSent?.call();
      }
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    }
  }

  Future<void> _openDesktopEmoji(BuildContext anchor) async {
    if (_desktopEmojiOpen) return;
    _desktopEmojiOpen = true;
    try {
      await showDesktopEmoji(
        anchor,
        widget.strings,
        (value) {
          if (mounted) editChatEmoji(_input, value);
        },
        client: widget.client,
        selfId: widget.selfId,
        onPickSticker: _sendSticker,
      );
    } finally {
      _desktopEmojiOpen = false;
    }
  }

  Widget _emojiButton(BuildContext context, {bool desktop = false}) {
    final palette = TgTheme.of(context);
    return ChatEmojiToggle(
      open: !desktop && _emojiOpen,
      color: desktop
          ? palette.desktopComposer.hint
          : palette.chat.composer.hint,
      label: widget.strings(
        !desktop && _emojiOpen ? 'emojiKeyboard' : 'emojiPicker',
      ),
      onTap: desktop ? () => _openDesktopEmoji(context) : _toggleEmoji,
    );
  }

  Widget _dock(BuildContext context, Widget child) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final size = MediaQuery.sizeOf(context);
    final landscape = size.width > size.height;
    if (inset > 100 && !_emojiOpen) _keyboardHeight = inset;
    final minDesired = landscape ? 240.0 : 320.0;
    final measured = _keyboardHeight ?? minDesired;
    final desired = measured < minDesired ? minDesired : measured;
    return LayoutBuilder(
      builder: (context, constraints) => ChatEmojiDock(
        open: _emojiOpen,
        height: desired.clamp(
          0.0,
          constraints.maxHeight * (landscape ? .68 : .58),
        ),
        searching: _emojiSearching,
        maxHeight: constraints.maxHeight,
        onClose: () {
          if (_emojiPanel.currentState?.closeSearch() != true) _closeEmoji();
        },
        panel: ChatEmojiPanel(
          key: _emojiPanel,
          strings: widget.strings,
          client: widget.client,
          selfId: widget.selfId,
          onPickSticker: _sendSticker,
          onSearchModeChanged: (active) =>
              _update(() => _emojiSearching = active),
          onEdit: (value) => editChatEmoji(_input, value),
        ),
        child: child,
      ),
    );
  }

  Widget _androidHistory(BuildContext context, double topObstruction) => _dock(
    context,
    _history(
      topObstruction: topObstruction,
      input: ChatInputEdge(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _slashCommandBar(desktop: false),
            _mentionBar(desktop: false),
            ComposerContextBanner(
              strings: widget.strings,
              desktop: false,
              replyTo: _replyTo,
              editing: _editing,
              onCancel: _cancelBanner,
            ),
            KeyedSubtree(
              key: _composerKey,
              child: _withImagePaste(
                TgComposer(
          controller: _input,
          sending: _model.sending,
          hint: _hint,
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [?_commandButton(), _emojiButton(context)],
          ),
          focusNode: _inputFocus,
          sendLabel: widget.strings('send'),
          onSend: _send,
          idleAction: _voiceButton(),
          alternateActive: _recording,
          alternateContent: ChatVoiceStrip(
            recording: _recording,
            strings: widget.strings,
          ),
          onAttach: _attach,
          attachLabel: widget.strings('attach'),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _desktopHistory(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => CallbackShortcuts(
      bindings: {
        if (_replyTo != null || _editing != null)
          const SingleActivator(LogicalKeyboardKey.escape): _cancelBanner,
      },
      child: Column(
      children: [
        Expanded(child: _history(desktop: true)),
        _slashCommandBar(desktop: true),
        _mentionBar(desktop: true),
        ComposerContextBanner(
          strings: widget.strings,
          desktop: true,
          replyTo: _replyTo,
          editing: _editing,
          onCancel: _cancelBanner,
        ),
        KeyedSubtree(
          key: _composerKey,
          child: _withImagePaste(
            TgComposer.desktop(
          availableHeight: constraints.maxHeight,
          controller: _input,
          sending: _model.sending,
          hint: _hint,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ?_desktopCommandButton(context),
              Builder(
                builder: (anchor) => _emojiButton(anchor, desktop: true),
              ),
            ],
          ),
          focusNode: _inputFocus,
          sendLabel: widget.strings('send'),
          onSend: _send,
          idleAction: _voiceButton(),
          alternateActive: _recording,
          alternateContent: ChatVoiceStrip(
            recording: _recording,
            strings: widget.strings,
          ),
          onAttach: _attach,
          attachLabel: widget.strings('attach'),
            ),
          ),
        ),
      ],
    ),
    ),
  );

}
