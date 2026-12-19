import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/controls/field.dart';
import '../../ui/dialogs.dart';
import '../../ui/progress.dart';
import '../../ui/theme/theme.dart';
import '../home/models.dart';
import 'controller.dart';
import 'message.dart';
import '../../ui/toast.dart';

/// 复刻 Telegram 转发对象选择弹层，支持按会话名称筛选并单选转发。
Future<void> showForwardSheet({
  required BuildContext context,
  required Strings strings,
  required MessageController model,
  required ChatMessage message,
}) async {
  final target = await showTgPanel<Peer>(
    context,
    (panel) => _ForwardPicker(client: model.client, strings: strings),
    label: strings('forwardTo'),
  );
  if (target == null || !context.mounted) return;
  try {
    await model.forward(message, [(chatId: target.id, chatType: target.type)]);
    if (context.mounted) showTgToast(context, strings('forwarded'));
  } on ClientError catch (e) {
    if (context.mounted) showTgToast(context, e.message, error: true);
  }
}

/// 批量将选中的多条消息依次转发至同一目标会话。
Future<bool> showForwardBatchSheet({
  required BuildContext context,
  required Strings strings,
  required MessageController model,
  required List<ChatMessage> messages,
}) async {
  if (messages.isEmpty) return false;
  final target = await showTgPanel<Peer>(
    context,
    (panel) => _ForwardPicker(client: model.client, strings: strings),
    label: strings('forwardTo'),
  );
  if (target == null || !context.mounted) return false;
  try {
    for (final message in messages) {
      await model.forward(message, [(chatId: target.id, chatType: target.type)]);
    }
    if (context.mounted) showTgToast(context, strings('forwarded'));
    return true;
  } on ClientError catch (e) {
    if (context.mounted) showTgToast(context, e.message, error: true);
    return false;
  }
}

class _ForwardPicker extends StatefulWidget {
  const _ForwardPicker({required this.client, required this.strings});
  final CoreClient client;
  final Strings strings;

  @override
  State<_ForwardPicker> createState() => _ForwardPickerState();
}

class _ForwardPickerState extends State<_ForwardPicker> {
  final _query = TextEditingController();
  List<Peer>? _peers;
  String? _error;

  @override
  void initState() {
    super.initState();
    _query.addListener(() {
      if (mounted) setState(() {});
    });
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await widget.client.request('getConversations');
      if (!mounted) return;
      final list = (res['list'] as List? ?? const [])
          .cast<Map<String, dynamic>>()
          .map(
            (row) => Peer(
              id: row['chatId'] as String? ?? '',
              type: (row['chatType'] as num?)?.toInt() ?? 1,
              name: row['name'] as String? ?? '',
              avatar: row['avatarUrl'] as String? ?? '',
            ),
          )
          .where((p) => p.id.isNotEmpty)
          .toList(growable: false);
      setState(() => _peers = list);
    } on ClientError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    final peers = _peers;
    return SizedBox(
      height: 360,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            s('forwardTo'),
            style: Tg.text(
              18,
              color: palette.panel.ink,
              weight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          TgField(controller: _query, label: s('search')),
          const SizedBox(height: 8),
          Expanded(
            child: _error != null
                ? Center(
                    child: Text(
                      _error!,
                      style: Tg.text(14, color: palette.errorText),
                    ),
                  )
                : peers == null
                ? const Center(child: TgProgress())
                : _list(peers, palette),
          ),
        ],
      ),
    );
  }

  Widget _list(List<Peer> peers, TgPalette palette) {
    final filter = _query.text.trim().toLowerCase();
    final visible = filter.isEmpty
        ? peers
        : [
            for (final peer in peers)
              if (peer.name.toLowerCase().contains(filter) ||
                  peer.id.toLowerCase().contains(filter))
                peer,
          ];
    if (visible.isEmpty) {
      return Center(
        child: Text(
          widget.strings('noResults'),
          style: Tg.text(14, color: palette.secondaryText),
        ),
      );
    }
    return ListView.builder(
      itemCount: visible.length,
      itemBuilder: (context, index) {
        final peer = visible[index];
        final title = peer.name.isEmpty ? peer.id : peer.name;
        return TgButton(
          onPressed: () => Navigator.pop(context, peer),
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
          child: Row(
            children: [
              TgAvatar(
                id: peer.id,
                name: title,
                url: peer.avatar,
                size: 38,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tg.text(15, color: palette.panel.ink),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
