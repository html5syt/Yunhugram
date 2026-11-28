import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/bar.dart';
import '../../ui/button.dart';
import '../../ui/progress.dart';
import '../../ui/theme.dart';
import '../home/models.dart';
import 'controller.dart';
import 'history.dart';

/// 移动端完整页面、桌面右侧详情共用同一聊天实现。
class MessagePage extends StatefulWidget {
  const MessagePage({
    required this.client,
    required this.peer,
    required this.generation,
    required this.strings,
    this.onBack,
    this.onSent,
    super.key,
  });
  final CoreClient client;
  final Peer peer;
  final int generation;
  final Strings strings;
  final VoidCallback? onBack, onSent;
  @override
  State<MessagePage> createState() => _MessagePageState();
}

class _MessagePageState extends State<MessagePage> {
  late final _model = MessageController(
    widget.client,
    widget.peer,
    widget.generation,
  )..load();
  final _input = TextEditingController();
  final _focus = FocusNode();
  @override
  void dispose() {
    _model.dispose();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (await _model.send(_input.text) && mounted) {
      _input.clear();
      widget.onSent?.call();
    }
  }

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Tg.grouped,
    child: SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          children: [
            TgBar(
              leading: widget.onBack == null
                  ? null
                  : TgBarButton(
                      'ic_ab_back',
                      width: 56,
                      label: widget.strings('back'),
                      onTap: widget.onBack!,
                    ),
              title: Row(
                children: [
                  TgAvatar(
                    id: widget.peer.key,
                    name: widget.peer.title,
                    url: widget.peer.avatar,
                    size: 42,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.peer.title,
                      style: Tg.text(18, weight: FontWeight.w500),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: MessageHistory(
                model: _model,
                strings: widget.strings,
                group: widget.peer.type == 2,
              ),
            ),
            ColoredBox(
              color: Tg.background,
              child: Padding(
                padding: const EdgeInsets.only(left: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: EditableText(
                        controller: _input,
                        focusNode: _focus,
                        style: Tg.text(17),
                        cursorColor: Tg.blue,
                        backgroundCursorColor: Tg.divider,
                        minLines: 1,
                        maxLines: 5,
                        textInputAction: TextInputAction.newline,
                        keyboardType: TextInputType.multiline,
                      ),
                    ),
                    ValueListenableBuilder<bool>(
                      valueListenable: _model.sending,
                      builder: (context, sending, _) => TgButton(
                        onPressed: sending ? null : _send,
                        label: widget.strings('send'),
                        padding: const EdgeInsets.all(16),
                        child: sending
                            ? const TgProgress()
                            : const TgIcon('msg_send', color: Tg.blue),
                      ),
                    ),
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
