import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/detail_row.dart';
import '../../ui/page_route.dart';
import '../../ui/theme.dart';
import '../home/models.dart';
import '../profile/subpage.dart';

/// 看板独立更新，不会刷新消息历史。
class ChatBoard extends ValueNotifier<Map<String, dynamic>?> {
  ChatBoard(this.client, this.peer, int generation) : super(null) {
    _subscription = client.updates.listen((event) {
      if (event['generation'] == generation &&
          (event['@type'] == 'updateChatBoard' ||
              event['reason'] == 'connectionClosed')) {
        _timer?.cancel();
        _timer = Timer(const Duration(milliseconds: 250), refresh);
      }
    });
  }

  final CoreClient client;
  final Peer peer;
  late final StreamSubscription<Map<String, dynamic>> _subscription;
  Timer? _timer;
  bool _closed = false;
  int _revision = 0;

  Future<void> refresh() async {
    if (_closed) return;
    final revision = ++_revision;
    try {
      final result = await client.request('getChatBoard', {
        'chatId': peer.id,
        'chatType': peer.type,
      });
      if (!_closed && revision == _revision) {
        final next = result['board'] as Map<String, dynamic>?;
        if (next?['content'] != value?['content'] ||
            next?['botName'] != value?['botName'] ||
            next?['contentType'] != value?['contentType']) {
          value = next;
        }
      }
    } on ClientError {
      // 刷新失败时保留先前的看板。
    }
  }

  @override
  void dispose() {
    _closed = true;
    _timer?.cancel();
    unawaited(_subscription.cancel());
    super.dispose();
  }
}

/// 置顶条与正文分开显示，不在聊天列表中排版长文。
class ChatBoardBar extends StatelessWidget {
  const ChatBoardBar({required this.strings, required this.board, super.key});
  static const height = 64.0;
  final Strings strings;
  final Map<String, dynamic> board;

  @override
  Widget build(BuildContext context) {
    final content = board['content'] as String;
    final palette = TgTheme.of(context);
    final author = board['botName'] as String;
    final title = strings('chatBoard');
    final end = content.indexOf('\n');
    final preview = (end < 0 ? content : content.substring(0, end)).trim();
    return SizedBox(
      height: height,
      child: ClipRect(
        child: ColoredBox(
          color: palette.surface,
          child: TgDetailRow(
            title: title,
            subtitle: preview,
            leading: TgIcon('msg_openprofile', color: palette.accentText),
            divider: true,
            onTap: () => pushTgPage<void>(
              context,
              (context) => ProfileSubpage(
                title: title,
                strings: strings,
                body: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    if (author.isNotEmpty) ...[
                      Text(
                        author,
                        style: Tg.text(14, color: palette.secondaryText),
                      ),
                      const SizedBox(height: 12),
                    ],
                    Text(
                      content,
                      style: Tg.text(16, color: palette.primaryText),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
