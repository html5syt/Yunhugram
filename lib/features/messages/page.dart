import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/composer/composer.dart';
import '../../ui/dialogs.dart';
import '../../ui/glass/glass_sampling.dart';
import '../../ui/theme/theme.dart';
import '../home/models.dart';
import 'android_header.dart';
import 'attachment.dart';
import 'bots/bot_command.dart';
import 'bots/bot_command_sheet.dart';
import 'bots/bot_form.dart';
import 'bots/bot_menu_button.dart';
import 'info/chat_board.dart';
import 'info/chat_info.dart';
import 'controller.dart';
import 'desktop_header.dart';
import 'wallpaper/desktop_wallpaper.dart';
import 'emoji/data.dart';
import 'emoji/desktop_popup.dart';
import 'emoji/dock.dart';
import 'emoji/panel.dart';
import 'history/history.dart';
import 'input_edge.dart';
import 'voice/voice_button.dart';
import 'voice/voice_recording.dart';
import 'wallpaper/wallpaper.dart';

/// 移动端完整页面、桌面右侧详情共用同一聊天实现。
class MessagePage extends StatefulWidget {
  const MessagePage({
    required this.client,
    required this.peer,
    required this.generation,
    required this.strings,
    this.selfId,
    this.onBack,
    this.onSent,
    super.key,
  });
  final CoreClient client;
  final Peer peer;
  final int generation;
  final String? selfId;
  final Strings strings;
  final VoidCallback? onBack, onSent;

  static bool get usesWindowInsets =>
      defaultTargetPlatform == TargetPlatform.android;

  @override
  State<MessagePage> createState() => _MessagePageState();
}

class _MessagePageState extends State<MessagePage> {
  late final _model = MessageController(
    widget.client,
    widget.peer,
    widget.generation,
  );
  final _input = TextEditingController();
  final _inputFocus = FocusNode();
  final _recording = ChatVoiceRecording();
  final _emojiPanel = GlobalKey<ChatEmojiPanelState>();
  bool _emojiOpen = false, _desktopEmojiOpen = false, _emojiSearching = false;
  double? _keyboardHeight;
  ChatBoard? _board;
  List<ChatBotCommand>? _commands;
  ChatBotCommand? _selectedCommand;
  bool _commandMenuOpen = false, _commandLoadFailed = false;
  Future<void>? _commandLoad;
  bool get _botChat => widget.peer.type == 3 || widget.peer.type == 2;

  @override
  void initState() {
    super.initState();
    _inputFocus.addListener(_inputFocusChanged);
    final history = _model.load();

    if (widget.peer.type == 2) {
      final board = _board = ChatBoard(
        widget.client,
        widget.peer,
        widget.generation,
      );
      history.then((_) async {
        await board.refresh();
        await _model.loadGroupRoles();
        await _loadCommands();
      });
    } else if (_botChat) {
      history.then((_) => _loadCommands());
    }
  }

  void _openInfo() => openChatInfo(
    context,
    widget.client,
    widget.peer,
    widget.strings,
    selfId: widget.selfId,
    onChanged: widget.onSent,
    board: _board,
  );
  static const _transparent = Color(0x00000000);
  @override
  void dispose() {
    _model.dispose();
    _input.dispose();
    _inputFocus.removeListener(_inputFocusChanged);
    _inputFocus.dispose();
    _recording.dispose();
    _board?.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final draft = _input.text;
    final command = _selectedCommand;
    if (await _model.send(draft, commandId: command?.id) && mounted) {
      // 请求期间输入的新草稿留给下一条消息。
      if (identical(command, _selectedCommand)) {
        if (_input.text == draft) _input.clear();
        if (command != null) setState(() => _selectedCommand = null);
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
        } on ClientError {
          if (mounted) setState(() => _commandLoadFailed = true);
        } finally {
          _commandLoad = null;
        }
      });

  Future<void> _showCommands() async {
    if (_commandMenuOpen || _model.sending.value) return;
    setState(() => _commandMenuOpen = true);
    ChatBotCommand? command;
    try {
      if (_commands == null) await _loadCommands();
      if (!mounted || _model.sending.value) return;
      if (_commands == null) {
        await noticeTg(
          context,
          widget.strings,
          widget.strings('botCommandsLoadFailed'),
        );
        return;
      }
      if (_commands!.isEmpty) {
        await noticeTg(
          context,
          widget.strings,
          widget.strings('noBotCommands'),
        );
        return;
      }
      _inputFocus.unfocus();
      command = await showBotCommands(
        context,
        _commands!,
        widget.strings('botCommands'),
      );
    } finally {
      if (mounted) setState(() => _commandMenuOpen = false);
    }
    if (!mounted || command == null || _model.sending.value) return;
    if (command.kind == 1) {
      setState(() => _selectedCommand = command);
      if (_input.text.trim().isEmpty) {
        final text = command.defaultText;
        _input.value = TextEditingValue(
          text: text,
          selection: TextSelection.collapsed(offset: text.length),
        );
      }
      _inputFocus.requestFocus();
      return;
    }
    final form = command.kind == 5
        ? await showBotForm(context, widget.strings, command)
        : null;
    if (!mounted || (command.kind == 5 && form == null)) return;
    final text = command.defaultText.isEmpty
        ? command.label
        : command.defaultText;
    if (await _model.send(text, commandId: command.id, commandForm: form) &&
        mounted) {
      widget.onSent?.call();
    }
  }

  Widget? _commandButton() {
    final selected = _selectedCommand;
    if (selected != null) {
      return BotMenuButton(
        label: selected.label,
        open: true,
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
      if (mounted) await noticeTg(context, widget.strings, error.message);
    }
  }

  Widget _voiceButton() => ChatVoiceButton(
    strings: widget.strings,
    recording: _recording,
    onStart: _inputFocus.unfocus,
    onSend: _sendVoice,
  );

  bool _choosingAttachment = false;

  Future<void> _attach(BuildContext anchor) async {
    if (_choosingAttachment || _model.sending.value) return;
    _choosingAttachment = true;
    final generation = widget.generation;
    final peer = widget.peer;
    final s = widget.strings;
    try {
      final selected = await pickChatAttachments(
        anchor,
        context,
        s,
        peer.title,
      );
      if (!mounted ||
          selected.isEmpty ||
          widget.generation != generation ||
          widget.peer.key != peer.key) {
        return;
      }
      if (await _model.sendAttachments(selected) && mounted) {
        widget.onSent?.call();
      }
    } on ClientError catch (e) {
      if (mounted) await noticeTg(context, s, e.message);
    } on PlatformException {
      if (mounted) await noticeTg(context, s, s('attachmentOpenFailed'));
    } on FileSystemException {
      if (mounted) await noticeTg(context, s, s('attachmentOpenFailed'));
    } finally {
      _choosingAttachment = false;
    }
  }

  Widget _history({
    Widget? input,
    double topObstruction = 0,
    bool desktop = false,
  }) => MessageHistory(
    model: _model,
    strings: widget.strings,
    group: widget.peer.type == 2,
    topObstruction: topObstruction,
    input: input,
    desktop: desktop,
  );

  void _closeEmoji() {
    if (!_emojiOpen) return;
    _emojiPanel.currentState?.closeSearch();
    setState(() => _emojiOpen = false);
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
      setState(() => _emojiOpen = true);
    }
  }

  Future<void> _openDesktopEmoji(BuildContext anchor) async {
    if (_desktopEmojiOpen) return;
    _desktopEmojiOpen = true;
    try {
      await showDesktopEmoji(anchor, widget.strings, (value) {
        if (mounted) editChatEmoji(_input, value);
      });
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
    final desired = _keyboardHeight ?? 200.0;
    return LayoutBuilder(
      builder: (context, constraints) => ChatEmojiDock(
        open: _emojiOpen,
        height: desired.clamp(
          0.0,
          constraints.maxHeight * (landscape ? .65 : .55),
        ),
        searching: _emojiSearching,
        maxHeight: constraints.maxHeight,
        onClose: () {
          if (_emojiPanel.currentState?.closeSearch() != true) _closeEmoji();
        },
        panel: ChatEmojiPanel(
          key: _emojiPanel,
          strings: widget.strings,
          onSearchModeChanged: (active) =>
              setState(() => _emojiSearching = active),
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
        child: TgComposer(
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
  );

  Widget _desktopHistory(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => Column(
      children: [
        Expanded(child: _history(desktop: true)),
        TgComposer.desktop(
          availableHeight: constraints.maxHeight,
          controller: _input,
          sending: _model.sending,
          hint: _hint,
          leading: _commandButton(),
          trailing: Builder(
            builder: (anchor) => _emojiButton(anchor, desktop: true),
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
      ],
    ),
  );

  Widget _androidChat(BuildContext context, Widget? board) {
    final window = MediaQuery.sizeOf(context);
    final height = window.shortestSide >= 600
        ? 58.0
        : window.width > window.height
        ? 48.0
        : Tg.barHeight;
    final statusBar = MediaQuery.paddingOf(context).top;
    final palette = TgTheme.of(context);
    // 负强度夜间壁纸使用黑色系统栏背板，与图案无关。
    final bars =
        (palette.brightness == Brightness.dark
                ? TgTheme.barsOn(const Color(0xff000000))
                : Tg.systemBars)
            .copyWith(
              statusBarColor: _transparent,
              systemNavigationBarColor: _transparent,
            );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: bars,
      child: TgGlassScene(
        child: ChatWallpaper(
          updates: _model.wallpaperUpdates,
          child: Stack(
            fit: StackFit.expand,
            children: [
              _androidHistory(
                context,
                statusBar + height + (board == null ? 0 : ChatBoardBar.height),
              ),
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                child: Padding(
                  padding: EdgeInsets.only(top: statusBar),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ChatAndroidHeader(
                        height: height,
                        peer: widget.peer,
                        backLabel: widget.strings('back'),
                        onBack: widget.onBack,
                        onInfo: _openInfo,
                      ),
                      _boardTransition(board),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _boardTransition(Widget? board) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180),
    switchInCurve: Curves.easeOutCubic,
    transitionBuilder: (child, animation) => SizeTransition(
      alignment: Alignment.topCenter,
      sizeFactor: animation,
      child: FadeTransition(opacity: animation, child: child),
    ),
    child: board,
  );

  Widget _desktopChat(BuildContext context, Widget? board) {
    final palette = TgTheme.of(context);
    return ColoredBox(
      color: palette.groupedSurface,
      child: SafeArea(
        bottom: false,
        child: DesktopChatWallpaper(
          updates: _model.wallpaperUpdates,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Column(
                children: [
                  ChatDesktopHeader(
                    peer: widget.peer,
                    backLabel: widget.strings('back'),
                    onBack: widget.onBack,
                    onInfo: _openInfo,
                  ),
                  _boardTransition(board),
                  Expanded(child: _desktopHistory(context)),
                ],
              ),
              // 细线压在历史上，不占用历史或顶栏的高度。
              PositionedDirectional(
                start: widget.onBack == null ? 1 : 0,
                end: 0,
                top: ChatDesktopHeader.height,
                height: 1,
                child: IgnorePointer(
                  child: ColoredBox(color: palette.desktopHeader.shadow),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget chat(BuildContext context, Map<String, dynamic>? value) {
      final board = value == null
          ? null
          : ChatBoardBar(strings: widget.strings, board: value);
      return MessagePage.usesWindowInsets
          ? _androidChat(context, board)
          : _desktopChat(context, board);
    }

    final board = _board;
    return board == null
        ? chat(context, null)
        : ValueListenableBuilder(
            valueListenable: board,
            builder: (context, value, _) => chat(context, value),
          );
  }
}
