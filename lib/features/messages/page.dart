import 'package:flutter/widgets.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/bar.dart';
import '../../ui/composer.dart';
import '../../ui/theme.dart';
import '../home/models.dart';
import 'controller.dart';
import 'history.dart';
import 'wallpaper.dart';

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
  @override
  void dispose() {
    _model.dispose();
    _input.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final draft = _input.text;
    if (await _model.send(draft) && mounted) {
      // 请求期间输入的新草稿留给下一条消息。
      if (_input.text == draft) _input.clear();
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
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ChatWallpaper(updates: _model.wallpaperUpdates),
                  Column(
                    children: [
                      Expanded(
                        child: MessageHistory(
                          model: _model,
                          strings: widget.strings,
                          group: widget.peer.type == 2,
                        ),
                      ),
                      TgComposer(
                        controller: _input,
                        sending: _model.sending,
                        hint: widget.strings('message'),
                        sendLabel: widget.strings('send'),
                        onSend: _send,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
