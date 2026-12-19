part of 'page.dart';

/// 聊天内搜索匹配跳转、引用定位高亮与消息多选批量操作。
extension _MessagePageSelection on _MessagePageState {
  void _toggleChatSearch() {
    _update(() {
      _chatSearching = !_chatSearching;
      if (!_chatSearching) {
        _chatSearchInput.clear();
        _chatSearch.clear();
        _jumpToIndex.value = null;
      }
    });
    if (_chatSearching) _chatSearchFocus.requestFocus();
  }

  void _updateChatSearch() {
    if (!_chatSearching) return;
    final raw = _chatSearchInput.text;
    if (raw.trim().isEmpty) {
      _chatSearch.clear();
      _jumpToIndex.value = null;
      return;
    }
    _chatSearch.setQuery(
      raw,
      onFocusHit: (hit) => unawaited(_jumpToSearchHit(hit)),
    );
  }

  void _submitChatSearch() {
    if (!_chatSearching) return;
    final raw = _chatSearchInput.text.trim();
    if (raw.isEmpty) return;
    if (raw == _chatSearch.query && _chatSearch.results.isNotEmpty) {
      unawaited(_stepSearchMatch(1));
      return;
    }
    _chatSearch.setQuery(
      raw,
      immediate: true,
      onFocusHit: (hit) => unawaited(_jumpToSearchHit(hit)),
    );
  }

  Future<void> _stepSearchMatch(int delta) async {
    final hit = await _chatSearch.step(delta);
    if (hit != null && mounted) {
      await _jumpToSearchHit(hit);
    }
  }

  Future<void> _selectSearchHit(int index) async {
    final hit = _chatSearch.selectIndex(index);
    if (hit != null && mounted) {
      await _jumpToSearchHit(hit);
    }
  }

  /// 定位到服务端搜索命中的历史消息：本地已有则直接滚动高亮，否则调用按序号拉取上下文接口瞬时跳转。
  Future<void> _jumpToSearchHit(ChatSearchHit hit) async {
    if (!mounted) return;
    var idx = _model.messages.indexWhere((m) => m.id == hit.id);
    if (idx < 0 && hit.sequence > 0) {
      idx = await _model.loadAround(hit.id, hit.sequence);
    }
    var pages = 0;
    while (idx < 0 && _model.hasMore && pages < 6 && mounted) {
      pages++;
      await _model.load(older: true);
      if (!mounted) return;
      idx = _model.messages.indexWhere((m) => m.id == hit.id);
    }
    if (idx >= 0 && mounted) {
      _focusMessageIndex(idx);
    }
  }

  void _focusMessageIndex(int index) {
    if (index < 0 || index >= _model.messages.length) return;
    final pulse = ++_pulseCounter;
    _jumpToIndex.value = (index: index, pulse: pulse);
    _highlighted.value = (
      id: _model.messages[index].id,
      pulse: pulse,
    );
  }

  int _findQuotedIndex(ChatMessage source) {
    final list = _model.messages;
    if (source.quoteId.isNotEmpty) {
      final exact = list.indexWhere((m) => m.id == source.quoteId);
      if (exact >= 0) return exact;
    }
    final raw = source.quoteText.trim();
    if (raw.isEmpty) return -1;
    String senderHint = '';
    String snippet = raw;
    for (final sep in const [': ', '：']) {
      final i = raw.indexOf(sep);
      if (i > 0 && i < 40) {
        senderHint = raw.substring(0, i).trim();
        snippet = raw.substring(i + sep.length).trim();
        break;
      }
    }
    final normSnippet = snippet
        .replaceAll('…', '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim()
        .toLowerCase();
    if (normSnippet.isEmpty) return -1;
    final probe = normSnippet.length > 36
        ? normSnippet.substring(0, 36)
        : normSnippet;
    for (var i = 0; i < list.length; i++) {
      final m = list[i];
      if (m.id == source.id || m.sequence >= source.sequence) continue;
      if (senderHint.isNotEmpty &&
          m.sender.isNotEmpty &&
          m.sender.trim() != senderHint) {
        continue;
      }
      final body = (m.markdown ?? m.text)
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim()
          .toLowerCase();
      if (body.isNotEmpty && (body.contains(probe) || normSnippet.contains(body))) {
        return i;
      }
    }
    return -1;
  }

  Future<void> _jumpToQuote(ChatMessage source) async {
    var idx = _findQuotedIndex(source);
    var pages = 0;
    while (idx < 0 && _model.hasMore && pages < 6 && mounted) {
      pages++;
      await _model.load(older: true);
      if (!mounted) return;
      idx = _findQuotedIndex(source);
    }
    if (idx >= 0 && mounted) {
      _focusMessageIndex(idx);
    }
  }

  void _toggleSelect(ChatMessage message) {
    _update(() {
      if (!_selectedIds.remove(message.id)) {
        _selectedIds.add(message.id);
        _selectionAnchorId = message.id;
      } else if (_selectedIds.isEmpty) {
        _selectionAnchorId = null;
      } else if (_selectionAnchorId == message.id) {
        _selectionAnchorId = _selectedIds.last;
      }
    });
  }

  /// 从上一个锚点消息连续选中到目标消息，并跳过已撤回消息。
  void _selectRangeTo(ChatMessage target) {
    final list = _model.messages;
    final targetIdx = list.indexWhere((m) => m.id == target.id);
    if (targetIdx < 0) return;
    var lo = targetIdx;
    var hi = targetIdx;
    if (_selectedIds.contains(target.id) && _selectedIds.length >= 2) {
      for (var i = 0; i < list.length; i++) {
        if (!list[i].recalled && _selectedIds.contains(list[i].id)) {
          if (i < lo) lo = i;
          if (i > hi) hi = i;
        }
      }
    } else {
      final anchorId =
          _selectionAnchorId ?? (_selectedIds.isNotEmpty ? _selectedIds.first : null);
      final anchorIdx =
          anchorId == null ? -1 : list.indexWhere((m) => m.id == anchorId);
      if (anchorIdx >= 0) {
        lo = anchorIdx < targetIdx ? anchorIdx : targetIdx;
        hi = anchorIdx < targetIdx ? targetIdx : anchorIdx;
      }
    }
    _update(() {
      for (var i = lo; i <= hi; i++) {
        final m = list[i];
        if (!m.recalled) _selectedIds.add(m.id);
      }
      _selectionAnchorId = target.id;
    });
  }

  /// 应用桌面端鼠标拖拽框选得到的消息编号集合。
  void _applyMarqueeSelection(Set<String> ids, {bool additive = false}) {
    _update(() {
      if (!additive) _selectedIds.clear();
      _selectedIds.addAll(ids);
      if (_selectedIds.isNotEmpty) {
        _selectionAnchorId = _selectedIds.last;
      } else {
        _selectionAnchorId = null;
      }
    });
  }

  void _clearSelection() {
    if (_selectedIds.isNotEmpty) {
      _update(() {
        _selectedIds.clear();
        _selectionAnchorId = null;
      });
    }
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
      if (mounted) showTgToast(context, e.message, error: true);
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
      if (mounted) showTgToast(context, e.message, error: true);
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

  Widget _searchBar({required bool desktop}) => ListenableBuilder(
    listenable: _chatSearch,
    builder: (_, _) => ChatSearchBar(
      visible: _chatSearching,
      controller: _chatSearchInput,
      focusNode: _chatSearchFocus,
      strings: widget.strings,
      desktop: desktop,
      matchCount: _chatSearch.results.length,
      activeMatch: _chatSearch.activeIndex,
      loading: _chatSearch.loading,
      loadingMore: _chatSearch.loadingMore,
      hasMore: _chatSearch.hasMore,
      results: _chatSearch.results,
      showResultsList: _chatSearch.listExpanded,
      onToggleResultsList: () =>
          _chatSearch.setListExpanded(!_chatSearch.listExpanded),
      onSelectHit: (index) => unawaited(_selectSearchHit(index)),
      onLoadMore: () => unawaited(_chatSearch.loadMore()),
      onSubmit: _submitChatSearch,
      onPrev: () => unawaited(_stepSearchMatch(1)),
      onNext: () => unawaited(_stepSearchMatch(-1)),
      onClose: _toggleChatSearch,
    ),
  );

}
