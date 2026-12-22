import 'package:flutter/services.dart' show Clipboard, ClipboardData, HardwareKeyboard, KeyDownEvent, KeyRepeatEvent, LogicalKeyboardKey, PlatformException;
import 'dart:async';
import 'dart:io';

import '../../ui/platform.dart';
import 'package:flutter/widgets.dart';
import '../../app/controller.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/composer/composer.dart';
import '../../ui/composer/markdown_controller.dart';
import '../../ui/controls/menu.dart';
import '../../ui/desktop/desktop_box.dart';
import '../../ui/desktop/desktop_drop.dart';
import '../../ui/theme/preferences.dart';
import '../../ui/theme/theme.dart';
import '../../ui/theme/window_chrome.dart';
import '../home/draft_store.dart';
import '../home/models.dart';
import '../live/group_call_bar.dart';
import '../live/live_active_bars.dart';
import '../live/live_session_manager.dart';
import '../live/live_call_page.dart';
import '../live/live_invite_dialog.dart';
import '../live/live_models.dart';
import 'attachment.dart';
import 'attachment_kind.dart';
import 'package:intl/intl.dart';

import 'chat_search_bar.dart';
import 'chat_search_controller.dart';
import 'clipboard_image.dart';
import 'chat_shells.dart';
import 'desktop_info_sidebar.dart';
import 'forward_sheet.dart';
import 'selection_bar.dart';
import 'composer_banner.dart';
import 'mention_bar.dart';

import 'message.dart';
import 'message_menu.dart';
import 'bots/bot_command.dart';
import 'bots/bot_command_runner.dart';
import 'bots/slash_command_bar.dart';
import 'bots/bot_menu_button.dart';
import 'info/chat_board.dart';
import 'info/chat_info.dart';
import 'info/chat_settings.dart';
import 'info/sender_profile_modal.dart';
import 'info/chat_members.dart';
import 'info/group_bots_page.dart';
import 'info/group_invite_sheet.dart';
import 'info/group_tags_page.dart';
import 'controller.dart';
import 'emoji/data.dart';
import 'emoji/desktop_popup.dart';
import 'emoji/dock.dart';
import 'emoji/panel.dart';
import 'emoji/sticker_grid.dart';
import 'history/history.dart';
import 'input_edge.dart';
import 'voice/voice_button.dart';
import 'voice/voice_recording.dart';
import '../../ui/toast.dart';
import '../../ui/dialogs.dart';

part 'page_composer.dart';
part 'page_selection.dart';
part 'page_header_actions.dart';

/// 移动端完整页面、桌面右侧详情共用同一聊天实现。
class MessagePage extends StatefulWidget {
  const MessagePage({
    required this.client,
    required this.peer,
    required this.generation,
    required this.strings,
    this.selfId,
    this.selfName = '',
    this.selfAvatar = '',
    this.onOpenPeer,
    this.onBack,
    this.onSent,
    this.onRegisterBackHandler,
    this.initialUnreadCount = 0,
    this.onReachedBottom,
    super.key,
  });
  final CoreClient client;
  final Peer peer;
  final int generation;
  final String? selfId;
  final String selfName;
  final String selfAvatar;
  final ValueChanged<Peer>? onOpenPeer;
  final Strings strings;
  final VoidCallback? onBack, onSent, onReachedBottom;
  final ValueChanged<bool Function()?>? onRegisterBackHandler;
  final int initialUnreadCount;

  /// 竖屏移动端界面启用透明系统栏延伸，横屏桌面端界面采用独立顶底栏。
  static bool usesWindowInsetsOf(BuildContext context) =>
      !tgIsDesktopLayout(context);

  @override
  State<MessagePage> createState() => _MessagePageState();
}

class _MessagePageState extends State<MessagePage> {
  late final _model = MessageController(
    widget.client,
    widget.peer,
    widget.generation,
    antiRecall: () => mounted && TgPreferences.readOf(context).antiRecall,
  );
  final _input = MarkdownTextEditingController();
  final _inputFocus = FocusNode();
  final _recording = ChatVoiceRecording();
  final _emojiPanel = GlobalKey<ChatEmojiPanelState>();
  final _historyKey = GlobalKey<MessageHistoryState>();
  final _composerKey = GlobalKey();
  bool _emojiOpen = false, _desktopEmojiOpen = false, _emojiSearching = false;
  double? _keyboardHeight;
  ChatBoard? _board;
  List<ChatBotCommand>? _commands;
  ChatBotCommand? _selectedCommand;
  ChatMessage? _replyTo, _editing;
  final _mentions = <String, String>{};
  final _chatSearchInput = TextEditingController();
  final _chatSearchFocus = FocusNode();
  final _jumpToIndex = ValueNotifier<({int index, int pulse})?>(null);
  String? _selectionAnchorId;
  final _highlighted = ValueNotifier<({String id, int pulse})?>(null);
  int _pulseCounter = 0;
  final _selectedIds = <String>{};
  bool _chatSearching = false, _desktopInfoOpen = false, _showingBoards = false;
  int? _boardsInitialIndex;
  late final _chatSearch = ChatSearchController(
    client: widget.client,
    peer: widget.peer,
    localMessages: () => _model.messages,
  );
  bool _commandMenuOpen = false, _commandLoadFailed = false, _applyingRemoteDraft = false;
  Future<void>? _commandLoad;
  StreamSubscription<List<String>>? _dropSub;
  StreamSubscription<Map<String, dynamic>>? _liveSub;
  List<LiveRoomInfo> _liveRooms = const [];
  Timer? _liveRoomsTimer;
  bool _loadingLiveRooms = false;
  bool get _botChat => widget.peer.type == 3 || widget.peer.type == 2;
  void _update(VoidCallback fn) => setState(fn);

  bool _onHistoryKeyEvent(KeyEvent event) {
    if (!mounted || !TickerMode.valuesOf(context).enabled) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return false;
    final history = _historyKey.currentState;
    if (history == null) return false;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.pageUp) {
      history.pageUp();
      return true;
    }
    if (key == LogicalKeyboardKey.pageDown) {
      history.pageDown();
      return true;
    }
    final ctrl = HardwareKeyboard.instance.isControlPressed ||
        HardwareKeyboard.instance.isMetaPressed;
    final editingInput = _inputFocus.hasFocus && _input.text.isNotEmpty;
    final editingSearch =
        _chatSearchFocus.hasFocus && _chatSearchInput.text.isNotEmpty;
    if (!ctrl && (editingInput || editingSearch)) return false;
    if (key == LogicalKeyboardKey.home) {
      history.scrollToOldest();
      return true;
    }
    if (key == LogicalKeyboardKey.end) {
      history.scrollToLatest();
      return true;
    }
    return false;
  }

  void _onComposerDraftChanged() {
    if (_applyingRemoteDraft || _editing != null) return;
    ChatDraftStore.instance.setLocal(widget.client, widget.peer.id, _input.text);
  }

  void _onRemoteDraftChanged() {
    if (!mounted || _editing != null) return;
    if (ChatDraftStore.instance.isRecentlyEditedLocally(widget.peer.id)) return;
    final remote = ChatDraftStore.instance.draftOf(widget.peer.id, client: widget.client);
    if (remote == _input.text) return;
    _applyingRemoteDraft = true;
    _input.value = TextEditingValue(
      text: remote,
      selection: TextSelection.collapsed(offset: remote.length),
    );
    _applyingRemoteDraft = false;
  }

  void _onRecalledPurged() {
    _model.purgeRecalledLocal();
  }

  @override
  void initState() {
    super.initState();
    AppController.recalledPurgeVersion.addListener(_onRecalledPurged);
    HardwareKeyboard.instance.addHandler(_onHistoryKeyEvent);
    _dropSub = DesktopFileDrop.instance.onDropped.listen(_handleDroppedFiles);
    _liveSub = widget.client.updates.listen((event) {
      if (event['@type'] == 'updateLive' && widget.peer.type == 2) {
        unawaited(_loadLiveRooms());
      }
      if (_botChat &&
          event['generation'] == widget.generation &&
          (event['@type'] == 'updateChatBoard' ||
              event['reason'] == 'connectionClosed')) {
        unawaited(_loadCommands());
      }
    });
    _inputFocus.addListener(_inputFocusChanged);
    final savedDraft = ChatDraftStore.instance.draftOf(widget.peer.id, client: widget.client);
    if (savedDraft.isNotEmpty && _input.text.isEmpty) {
      _applyingRemoteDraft = true;
      _input.value = TextEditingValue(
        text: savedDraft,
        selection: TextSelection.collapsed(offset: savedDraft.length),
      );
      _applyingRemoteDraft = false;
    }
    _input.addListener(_onComposerDraftChanged);
    ChatDraftStore.instance.addListener(_onRemoteDraftChanged);
    _chatSearchInput.addListener(_updateChatSearch);
    widget.onRegisterBackHandler?.call(_handleBack);
    unawaited(_model.primeLocal());
    final history = _model.load();

    if (widget.peer.type == 2) {
      unawaited(_loadLiveRooms());
      _liveRoomsTimer = Timer.periodic(
        const Duration(seconds: 10),
        (_) => unawaited(_loadLiveRooms()),
      );
      final board = _board = ChatBoard(
        widget.client,
        widget.peer,
        widget.generation,
      );
      unawaited(_loadCommands());
      history.then((_) async {
        await board.refresh();
        await _model.loadGroupRoles();
        if (_commands == null || _commandLoadFailed) {
          await _loadCommands();
        }
      });
    } else if (_botChat) {
      unawaited(_loadCommands());
    }
  }

  void _openSenderProfile(ChatMessage message) {
    final isSelf = message.outgoing;
    final uid = message.senderId.isNotEmpty
        ? message.senderId
        : (isSelf ? (widget.selfId ?? '') : widget.peer.id);
    final name = message.sender.isNotEmpty
        ? message.sender
        : (isSelf ? widget.selfName : widget.peer.title);
    final avatar = message.senderAvatar.isNotEmpty
        ? message.senderAvatar
        : (isSelf ? widget.selfAvatar : widget.peer.avatar);
    if (uid.isEmpty) return;
    unawaited(
      showSenderProfileModal(
        context,
        client: widget.client,
        strings: widget.strings,
        userId: uid,
        initialName: name,
        initialAvatar: avatar,
        selfId: widget.selfId,
        messages: _model.messages,
        onOpenChat: widget.onOpenPeer,
        onChanged: () {
          _model.loadGroupRoles();
          widget.onSent?.call();
        },
      ),
    );
  }

  Future<void> _handleDroppedFiles(List<String> paths) async {
    if (!mounted || paths.isEmpty || !TickerMode.valuesOf(context).enabled) {
      return;
    }
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    final s = widget.strings;
    final items = <ChatAttachment>[];
    var skippedTooLarge = false;
    for (final path in paths) {
      final file = File(path);
      if (!await file.exists()) continue;
      final len = await file.length();
      if (len <= 0 || len > maxChatAttachmentBytes) {
        skippedTooLarge = true;
        continue;
      }
      final dot = path.lastIndexOf('.');
      final ext = dot >= 0 ? path.substring(dot + 1).toLowerCase() : '';
      final kind = switch (ext) {
        'jpg' || 'jpeg' || 'png' || 'webp' => ChatAttachmentKind.image,
        'mp4' => ChatAttachmentKind.video,
        _ => ChatAttachmentKind.file,
      };
      items.add((kind: kind, path: path, duration: null));
    }
    if (!mounted) return;
    if (items.isEmpty) {
      if (skippedTooLarge) {
        showTgToast(context, s('attachmentSizeLimit'), error: true);
      }
      return;
    }
    try {
      if (await _model.sendAttachments(items) && mounted) {
        widget.onSent?.call();
      }
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    }
  }

  Future<void> _openGroupSettingsDirect() async {
    if (widget.peer.type != 2) {
      _openInfo();
      return;
    }
    Map<String, dynamic>? data = _model.groupInfo;
    if (data == null) {
      try {
        final res = await widget.client.request('getGroupInfo', {
          'chatId': widget.peer.id,
        });
        data = res['group'] as Map<String, dynamic>?;
      } catch (_) {}
    }
    if (!mounted) return;
    if (data == null ||
        ((data['permissionLevel'] as num?)?.toInt() != 2 &&
            (data['permissionLevel'] as num?)?.toInt() != 100)) {
      _openInfo();
      return;
    }
    var dismissed = false;
    final changed = await openChatSettings(
      context,
      widget.client,
      widget.peer.id,
      widget.strings,
      data,
      ChatSettingsKind.group,
      onDismissed: () => dismissed = true,
    );
    if (!mounted) return;
    if (dismissed) {
      widget.onSent?.call();
      widget.onBack?.call();
      return;
    }
    if (changed == true) {
      _model.loadGroupRoles();
      widget.onSent?.call();
    }
  }

  void _openInfo() => openChatInfo(
    context,
    widget.client,
    widget.peer,
    widget.strings,
    selfId: widget.selfId,
    onChanged: () {
      _model.loadGroupRoles();
      widget.onSent?.call();
    },
    onSearch: _toggleChatSearch,
    onDismissed: () {
      widget.onSent?.call();
      widget.onBack?.call();
    },
    board: _board,
    messages: _model.messages,
  );
  bool _handleBack() {
    if (_emojiOpen) {
      if (_emojiPanel.currentState?.closeSearch() == true) return true;
      _closeEmoji();
      return true;
    }
    if (_selectedIds.isNotEmpty) {
      _clearSelection();
      return true;
    }
    if (_chatSearching) {
      _toggleChatSearch();
      return true;
    }
    return false;
  }

  @override
  void didUpdateWidget(covariant MessagePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onRegisterBackHandler != widget.onRegisterBackHandler) {
      oldWidget.onRegisterBackHandler?.call(null);
      widget.onRegisterBackHandler?.call(_handleBack);
    }
    if (oldWidget.generation != widget.generation && _botChat) {
      unawaited(_loadCommands());
    }
  }

  @override
  void dispose() {
    widget.onRegisterBackHandler?.call(null);
    ChatDraftStore.instance.removeListener(_onRemoteDraftChanged);
    _input.removeListener(_onComposerDraftChanged);
    ChatDraftStore.instance.flush(widget.client, widget.peer.id);
    _model.dispose();
    _input.dispose();
    AppController.recalledPurgeVersion.removeListener(_onRecalledPurged);
    HardwareKeyboard.instance.removeHandler(_onHistoryKeyEvent);
    unawaited(_dropSub?.cancel());
    unawaited(_liveSub?.cancel());
    _liveRoomsTimer?.cancel();
    _inputFocus.removeListener(_inputFocusChanged);
    _inputFocus.dispose();
    _recording.dispose();
    _chatSearch.dispose();
    _chatSearchInput.dispose();
    _chatSearchFocus.dispose();
    _jumpToIndex.dispose();
    _highlighted.dispose();
    _board?.dispose();
    super.dispose();
  }

  void _startReply(ChatMessage message) {
    setState(() {
      _editing = null;
      _replyTo = message;
    });
    _inputFocus.requestFocus();
  }

  void _startEdit(ChatMessage message) {
    setState(() {
      _replyTo = null;
      _editing = message;
    });
    _input.value = TextEditingValue(
      text: message.text,
      selection: TextSelection.collapsed(offset: message.text.length),
    );
    _inputFocus.requestFocus();
  }

  void _cancelBanner() {
    if (_replyTo == null && _editing == null) return;
    final wasEditing = _editing != null;
    setState(() {
      _replyTo = null;
      _editing = null;
    });
    if (wasEditing) _input.clear();
  }

  static String _applyEmojiShortcuts(String text) {
    const shortcuts = {
      ':)': '😊',
      ':-)': '😊',
      ':D': '😃',
      ':(': '🙁',
      ';)': '😉',
      '<3': '❤️',
      ':P': '😛',
    };
    var out = text;
    for (final entry in shortcuts.entries) {
      out = out.replaceAll(' ${entry.key} ', ' ${entry.value} ');
      if (out.endsWith(' ${entry.key}')) {
        out = '${out.substring(0, out.length - entry.key.length)}${entry.value}';
      } else if (out == entry.key) {
        out = entry.value;
      }
    }
    return out;
  }

  Future<void> _send() async {
    final rawDraft = _input.text;
    final draft = TgPreferences.readOf(context).replaceEmoji
        ? _applyEmojiShortcuts(rawDraft)
        : rawDraft;
    final editing = _editing;
    if (editing != null) {
      if (await _model.edit(editing, draft) && mounted) {
        if (identical(editing, _editing)) {
          setState(() => _editing = null);
          if (_input.text == rawDraft) _input.clear();
        }
        widget.onSent?.call();
      }
      return;
    }
    final command = _selectedCommand;
    final reply = _replyTo;
    final atIds = [
      for (final entry in _mentions.entries)
        if (draft.contains('@${entry.value}')) entry.key,
    ];
    if (await _model.send(
          draft,
          commandId: command?.id,
          parentId: reply?.id,
          parentText: reply == null
              ? null
              : buildQuotePayload(reply, widget.strings),
          parentImage: reply?.media?.kind == ChatAttachmentKind.image
              ? reply?.media?.uri
              : null,
          atIds: atIds,
        ) &&
        mounted) {
      // 请求期间输入的新草稿留给下一条消息。
      if (identical(command, _selectedCommand) && identical(reply, _replyTo)) {
        _mentions.clear();
        if (_input.text == rawDraft) {
          _applyingRemoteDraft = true;
          _input.clear();
          _applyingRemoteDraft = false;
        }
        ChatDraftStore.instance.clearAndSync(widget.client, widget.peer.id);
        if (command != null || reply != null) {
          setState(() {
            _selectedCommand = null;
            _replyTo = null;
          });
        }
      }
      widget.onSent?.call();
    }
  }

  Future<void> _loadCommands() =>
      _commandLoad ??= Future<void>.microtask(() async {
        try {
          if (!mounted) return;
          final commands = await _model.loadBotCommands();
          if (mounted) {
            setState(() {
              _commands = commands;
              _commandLoadFailed = false;
            });
          }
        } catch (_) {
          if (mounted) setState(() => _commandLoadFailed = true);
        } finally {
          _commandLoad = null;
        }
      });

  void _pickMention(Peer member, int start, int end) {
    final text = _input.text;
    if (start < 0 || end > text.length || start > end) return;
    final inserted = '@${member.name} ';
    _mentions[member.id] = member.name;
    _input.value = TextEditingValue(
      text: text.replaceRange(start, end, inserted),
      selection: TextSelection.collapsed(offset: start + inserted.length),
    );
    _inputFocus.requestFocus();
  }

  Widget _mentionBar({required bool desktop}) => widget.peer.type != 2
      ? const SizedBox.shrink()
      : ChatMentionBar(
          client: widget.client,
          groupId: widget.peer.id,
          controller: _input,
          desktop: desktop,
          onPick: _pickMention,
        );

  Future<void> _pickSlashCommand(ChatBotCommand cmd) async {
    _input.clear();
    final selected = await runSelectedBotCommand(
      context: context,
      strings: widget.strings,
      model: _model,
      command: cmd,
      onSent: widget.onSent,
    );
    if (!mounted || selected == null) return;
    setState(() => _selectedCommand = selected);
    final text = selected.defaultText;
    if (text.isNotEmpty) {
      _input.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    _inputFocus.requestFocus();
  }

  Widget _slashCommandBar({required bool desktop}) => !_botChat
      ? const SizedBox.shrink()
      : ChatSlashCommandBar(
          controller: _input,
          commands: _commands,
          desktop: desktop,
          loadFailed: _commandLoadFailed,
          onRequestLoad: () => unawaited(_loadCommands()),
          onPick: (cmd) => unawaited(_pickSlashCommand(cmd)),
        );

  Future<void> _showCommands() async {
    if (_commandMenuOpen || _model.sending.value) return;
    setState(() => _commandMenuOpen = true);
    ChatBotCommand? command;
    try {
      if (_commands == null || _commandLoadFailed) await _loadCommands();
      if (!mounted || _model.sending.value) return;
      command = await pickAndRunBotCommand(
        context: context,
        strings: widget.strings,
        model: _model,
        commands: _commands,
        inputFocus: _inputFocus,
        onSent: widget.onSent,
        composerAnchorKey: _composerKey,
      );
    } finally {
      if (mounted) setState(() => _commandMenuOpen = false);
    }
    if (!mounted || command == null) return;
    setState(() => _selectedCommand = command);
    if (_input.text.trim().isEmpty) {
      final text = command.defaultText;
      _input.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    }
    _inputFocus.requestFocus();
  }

  Widget? _commandButton() {
    final selected = _selectedCommand;
    if (selected != null) {
      return BotMenuButton(
        label: selected.label,
        open: true,
        selected: true,
        onTap: () => setState(() => _selectedCommand = null),
      );
    }
    return !_botChat || (_commands?.isNotEmpty != true && !_commandLoadFailed)
        ? null
        : BotMenuButton(
            label: widget.strings('botCommands'),
            open: _commandMenuOpen,
            onTap: _showCommands,
          );
  }

  Widget? _desktopCommandButton(BuildContext context) {
    final palette = TgTheme.of(context);
    final selected = _selectedCommand;
    if (selected != null) {
      return DesktopBotCommandButton(
        label: selected.label,
        active: true,
        selected: true,
        color: palette.desktopComposer.hint,
        activeColor: palette.desktopComposer.send,
        onTap: () => setState(() => _selectedCommand = null),
      );
    }
    if (!_botChat || (_commands?.isNotEmpty != true && !_commandLoadFailed)) {
      return null;
    }
    return DesktopBotCommandButton(
      label: widget.strings('botCommands'),
      active: _commandMenuOpen,
      color: palette.desktopComposer.hint,
      activeColor: palette.desktopComposer.send,
      onTap: _showCommands,
    );
  }

  String get _hint => switch (_selectedCommand?.hint) {
    final String hint when hint.isNotEmpty => hint,
    _ => widget.strings('message'),
  };

  Future<void> _sendVoice(String path, int seconds) async {
    try {
      if (await _model.sendVoice(path, seconds) && mounted) {
        widget.onSent?.call();
      }
    } on ClientError catch (error) {
      if (mounted) showTgToast(context, error.message, error: true);
    }
  }

  Widget _voiceButton() => ChatVoiceButton(
    strings: widget.strings,
    recording: _recording,
    onStart: _inputFocus.unfocus,
    onSend: _sendVoice,
  );

  bool _choosingAttachment = false;

  String _chatSubtitle() {
    if (widget.peer.type == 2) {
      final count = _model.groupHeadcount;
      if (count != null && count > 0) {
        final formatted = NumberFormat.decimalPattern(
          widget.strings.locale.languageCode,
        ).format(count);
        return widget.strings('groupMemberCount').replaceFirst('{count}', formatted);
      }
      return widget.strings('groupLabel');
    }
    return widget.peer.type == 3
        ? widget.strings('botLabel')
        : widget.strings('people');
  }

  void _openBoards([int? initialIndex]) {
    final boardObj = _board;
    final list = boardObj != null && boardObj.boards.isNotEmpty
        ? boardObj.boards
        : (boardObj?.value != null ? [boardObj!.value!] : const <Map<String, dynamic>>[]);
    if (list.isEmpty) return;
    if (!MessagePage.usesWindowInsetsOf(context)) {
      setState(() {
        _boardsInitialIndex = initialIndex;
        _showingBoards = true;
      });
      return;
    }
    openChatBoardsPage(
      context,
      widget.strings,
      list,
      groupTitle: widget.peer.title,
      initialBoardIndex: initialIndex,
      onSelectBoard: boardObj?.selectBoard,
    );
  }

  void _toggleDesktopInfo(double chatWidth) {
    if (chatWidth >= 720) {
      setState(() => _desktopInfoOpen = !_desktopInfoOpen);
    } else {
      _openInfo();
    }
  }

  Widget _androidChat(BuildContext context, Widget? board) => ListenableBuilder(
    key: const ValueKey('chat_shell_android'),
    listenable: Listenable.merge([_model, LiveSessionManager.instance]),
    builder: (context, _) {
      final liveMgr = LiveSessionManager.instance;
      final activeBar = liveMgr.isMobileMinimized
          ? MobileActiveCallBar(
              strings: widget.strings,
              onExpand: () {
                final ctrl = liveMgr.inProcessController;
                if (ctrl != null) {
                  unawaited(
                    openMobileLiveCallSheet(
                      context: context,
                      controller: ctrl,
                      strings: widget.strings,
                    ),
                  );
                }
              },
            )
          : null;
      return AndroidChatShell(
      peer: widget.peer,
      subtitle: _chatSubtitle(),
      moreLabel: widget.strings('more'),
      searching: _chatSearching,
      selecting: _selectedIds.isNotEmpty,
      selectionBar: _selectionBar(desktop: false),
      searchBar: _searchBar(desktop: false),
      backLabel: widget.strings('back'),
      wallpaperUpdates: _model.wallpaperUpdates,
      activeCallBar: activeBar,
      liveBanner: liveMgr.isMobileMinimized && liveMgr.chatId == widget.peer.id
          ? null
          : _liveBanner(desktop: false),
      board: board,
      onBack: widget.onBack,
      onInfo: _openInfo,
      onMore: (anchor) => _openChatMoreMenu(anchor, desktop: false),
      onSearch: _toggleChatSearch,
      historyBuilder: _androidHistory,
    );
    },
  );

  Widget _desktopChat(BuildContext context, Widget? board) => LayoutBuilder(
    key: const ValueKey('chat_shell_desktop'),
    builder: (context, constraints) => ListenableBuilder(
      listenable: _model,
      builder: (context, _) {
        if (_showingBoards && _board != null) {
          final list = _board!.boards.isNotEmpty
              ? _board!.boards
              : (_board!.value != null
                    ? [_board!.value!]
                    : const <Map<String, dynamic>>[]);
          if (list.isNotEmpty) {
            return ChatBoardsPage(
              key: ValueKey('inline_boards_${widget.peer.key}'),
              strings: widget.strings,
              boards: list,
              groupTitle: widget.peer.title,
              initialBoardIndex: _boardsInitialIndex,
              onSelectBoard: _board!.selectBoard,
              onBack: () => setState(() => _showingBoards = false),
            );
          }
        }
        final sub = _chatSubtitle();
        final showSidebar = _desktopInfoOpen && constraints.maxWidth >= 720;
        return DesktopChatShell(
          peer: widget.peer,
          subtitle: sub,
          strings: widget.strings,
          backLabel: widget.strings('back'),
          infoOpen: showSidebar,
          wallpaperUpdates: _model.wallpaperUpdates,
          selectionBar: _selectionBar(desktop: true),
          searchBar: _searchBar(desktop: true),
          liveBanner: _liveBanner(desktop: true),
          board: board,
          rightSidebar: showSidebar
              ? DesktopChatInfoSidebar(
                  peer: widget.peer,
                  client: widget.client,
                  subtitle: sub,
                  description:
                      (_model.groupInfo?['introduction'] as String?) ?? '',
                  strings: widget.strings,
                  board: _board,
                  messages: _model.messages,
                  onClose: () => setState(() => _desktopInfoOpen = false),
                  onOpenFullInfo: _openInfo,
                  onOpenGroupSettings:
                      widget.peer.type == 2 && _model.canManageGroup
                          ? () => unawaited(_openGroupSettingsDirect())
                          : null,
                  onOpenMembers: widget.peer.type == 2 &&
                          (_model.groupInfo?['hideGroupMembers'] != true ||
                              _model.canManageGroup)
                      ? _openMembers
                      : null,
                  onInvite: widget.peer.type == 2 ? _openInvite : null,
                  onOpenBots: widget.peer.type == 2 ? _openGroupBots : null,
                  onOpenTags: widget.peer.type == 2 ? _openGroupTags : null,
                  onOpenBoards: _board != null ? () => _openBoards(null) : null,
                )
              : null,
          onBack: widget.onBack,
          onInfo: () => _toggleDesktopInfo(constraints.maxWidth),
          onSearch: _toggleChatSearch,
          onVideoChat: widget.peer.type != 3 ? (_) => unawaited(_startVideoChat()) : null,
          onMore: (anchor) => _openChatMoreMenu(anchor, desktop: true),
          onRefresh: () => _model.load(),
          history: _desktopHistory(context),
        );
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    Widget chat(BuildContext context, Map<String, dynamic>? value) {
      final boardObj = _board;
      final board = value == null
          ? null
          : ChatBoardBar(
              strings: widget.strings,
              board: value,
              boards: boardObj?.boards ?? const [],
              activeIndex: boardObj?.activeIndex ?? 0,
              groupTitle: widget.peer.title,
              onCycle: boardObj != null && boardObj.boards.length > 1
                  ? boardObj.nextBoard
                  : null,
              onSelectBoard: boardObj?.selectBoard,
              onOpenBoards: _openBoards,
            );
      return MessagePage.usesWindowInsetsOf(context)
          ? _androidChat(context, board)
          : _desktopChat(context, board);
    }

    final board = _board;
    final base = board == null
        ? chat(context, null)
        : ValueListenableBuilder(
            valueListenable: board,
            builder: (context, value, _) => chat(context, value),
          );
    if (!tgIsDesktopHost) return base;
    return Stack(
      fit: StackFit.expand,
      children: [
        base,
        ValueListenableBuilder<int>(
          valueListenable: DesktopFileDrop.instance.hoveringCount,
          builder: (context, count, _) {
            if (count <= 0) return const SizedBox.shrink();
            final s = widget.strings;
            final subtitle = count > 1
                ? s('dropFilesCount')
                      .replaceFirst('{count}', '$count')
                      .replaceFirst('{name}', widget.peer.title)
                : s('dropFilesSubtitle');
            return Positioned.fill(
              child: DesktopFileDropOverlay(
                title: s('dropFilesTitle'),
                subtitle: subtitle,
              ),
            );
          },
        ),
      ],
    );
  }
}
