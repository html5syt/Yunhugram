part of 'page.dart';

/// 聊天内搜索匹配跳转、引用定位高亮与消息多选批量操作。
extension _MessagePageSelection on _MessagePageState {
  void _toggleChatSearch() {
    _update(() {
      _chatSearching = !_chatSearching;
      if (!_chatSearching) {
        _chatSearchInput.clear();
        _searchMatches = const [];
        _activeMatch = 0;
        _jumpToIndex.value = null;
      }
    });
    if (_chatSearching) _chatSearchFocus.requestFocus();
  }

  void _updateChatSearch() {
    if (!_chatSearching) return;
    final hits = findChatMessageMatches(_model.messages, _chatSearchInput.text);
    _update(() {
      _searchMatches = hits;
      _activeMatch = 0;
    });
    if (hits.isEmpty) {
      _jumpToIndex.value = null;
    } else {
      _focusMessageIndex(hits.first);
    }
  }

  void _stepSearchMatch(int delta) {
    if (_searchMatches.isEmpty) return;
    final next = (_activeMatch + delta) % _searchMatches.length;
    _update(() => _activeMatch = next);
    _focusMessageIndex(_searchMatches[next]);
  }

  void _focusMessageIndex(int index) {
    if (index < 0 || index >= _model.messages.length) return;
    _jumpToIndex.value = index;
    _highlighted.value = (
      id: _model.messages[index].id,
      pulse: ++_pulseCounter,
    );
  }

  void _jumpToQuote(String quoteId) {
    final idx = _model.messages.indexWhere((m) => m.id == quoteId);
    if (idx >= 0) _focusMessageIndex(idx);
  }

  void _toggleSelect(ChatMessage message) {
    _update(() {
      if (!_selectedIds.remove(message.id)) {
        _selectedIds.add(message.id);
      }
    });
  }

  void _clearSelection() {
    if (_selectedIds.isNotEmpty) _update(() => _selectedIds.clear());
  }

  List<ChatMessage> _selectedMessages() => [
    for (final m in _model.messages.reversed)
      if (_selectedIds.contains(m.id) && !m.recalled) m,
  ];

  bool _canRecallAll(List<ChatMessage> items) {
    if (items.isEmpty) return false;
    final isGroupAdmin =
        widget.peer.type == 2 &&
        (widget.selfId?.isNotEmpty ?? false) &&
        _model.groupRoles?.title(widget.selfId!, false) != null;
    return isGroupAdmin || items.every((m) => m.outgoing);
  }

  Future<void> _copySelected() async {
    final texts = [
      for (final m in _selectedMessages())
        if ((m.markdown ?? m.text).trim().isNotEmpty)
          (m.markdown ?? m.text).trim(),
    ];
    if (texts.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: texts.join('\n\n')));
    _clearSelection();
  }

  Future<void> _forwardSelected() async {
    final items = _selectedMessages();
    if (items.isEmpty) return;
    if (await showForwardBatchSheet(
          context: context,
          strings: widget.strings,
          model: _model,
          messages: items,
        ) &&
        mounted) {
      _clearSelection();
    }
  }

  Future<void> _recallSelected() async {
    final items = _selectedMessages();
    if (items.isEmpty) return;
    if (!await confirmTg(
          context,
          widget.strings,
          widget.strings('recall'),
          widget.strings('recallBatchConfirm').replaceFirst(
            '{count}',
            '${items.length}',
          ),
          action: 'recall',
        ) ||
        !mounted) {
      return;
    }
    try {
      await _model.recallBatch(items);
      if (mounted) _clearSelection();
    } on ClientError catch (e) {
      if (mounted) await noticeTg(context, widget.strings, e.message);
    }
  }

  Future<void> _deleteSelected() async {
    final items = _selectedMessages();
    if (items.isEmpty) return;
    if (!await confirmTg(
          context,
          widget.strings,
          widget.strings('delete'),
          widget.strings('deleteBatchConfirm').replaceFirst(
            '{count}',
            '${items.length}',
          ),
          action: 'delete',
        ) ||
        !mounted) {
      return;
    }
    try {
      for (final m in items) {
        await _model.deleteForMe(m);
      }
      if (mounted) _clearSelection();
    } on ClientError catch (e) {
      if (mounted) await noticeTg(context, widget.strings, e.message);
    }
  }

  Widget _selectionBar({required bool desktop}) {
    final items = _selectedMessages();
    return ChatSelectionBar(
      count: items.length,
      strings: widget.strings,
      desktop: desktop,
      canCopy: items.any((m) => (m.markdown ?? m.text).trim().isNotEmpty),
      canRecall: _canRecallAll(items),
      onCancel: _clearSelection,
      onCopy: _copySelected,
      onForward: _forwardSelected,
      onRecall: _recallSelected,
      onDelete: _deleteSelected,
    );
  }

  Widget _searchBar({required bool desktop}) => ChatSearchBar(
    visible: _chatSearching,
    controller: _chatSearchInput,
    focusNode: _chatSearchFocus,
    strings: widget.strings,
    desktop: desktop,
    matchCount: _searchMatches.length,
    activeMatch: _activeMatch,
    onPrev: () => _stepSearchMatch(1),
    onNext: () => _stepSearchMatch(-1),
    onClose: _toggleChatSearch,
  );

}
