import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/avatar.dart';
import '../../../ui/button.dart';
import '../../../ui/controls/field.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../../home/models.dart';
import '../../../ui/toast.dart';

/// 弹出邀请好友或机器人加入群聊的选择面板（对应云湖 `/v1/group/invite`）。
Future<bool> showGroupInviteSheet({
  required BuildContext context,
  required CoreClient client,
  required String groupId,
  required Strings strings,
  int targetType = 1,
}) async {
  final picked = await showTgPanel<Peer>(
    context,
    (_) => _InvitePicker(
      client: client,
      strings: strings,
      targetType: targetType,
    ),
    label: strings(targetType == 3 ? 'inviteBotToGroup' : 'inviteToGroup'),
  );
  if (picked == null || !context.mounted) return false;
  try {
    await client.request('inviteToGroup', {
      'groupId': groupId,
      'chatId': picked.id,
      'chatType': targetType,
    });
    if (context.mounted) showTgToast(context, strings('inviteSent'));
    return true;
  } on ClientError catch (e) {
    if (context.mounted) showTgToast(context, e.message, error: true);
    return false;
  }
}

class _InvitePicker extends StatefulWidget {
  const _InvitePicker({
    required this.client,
    required this.strings,
    required this.targetType,
  });

  final CoreClient client;
  final Strings strings;
  final int targetType;

  @override
  State<_InvitePicker> createState() => _InvitePickerState();
}

class _InvitePickerState extends State<_InvitePicker> {
  final _query = TextEditingController();
  List<Peer>? _items;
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
      final res = await widget.client.request('getContacts');
      if (!mounted) return;
      final out = <Peer>[];
      for (final group in (res['list'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()) {
        final gType = ((group['chatType'] ?? group['type']) as num?)?.toInt();
        if (gType != widget.targetType) continue;
        final rows = (group['data'] ?? group['list']) as List? ?? const [];
        for (final row in rows.whereType<Map<String, dynamic>>()) {
          final id = (row['chatId'] ?? row['id'] ?? '').toString().trim();
          if (id.isEmpty) continue;
          final name = (row['name'] ?? '').toString().trim();
          final remark = (row['remark'] ?? '').toString().trim();
          final avatar = (row['avatarUrl'] ?? '').toString().trim();
          out.add(
            Peer(
              id: id,
              type: widget.targetType,
              name: name,
              remark: remark,
              avatar: avatar,
            ),
          );
        }
      }
      setState(() => _items = out);
    } on ClientError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    final items = _items;
    final filter = _query.text.trim().toLowerCase();
    final visible = items == null
        ? const <Peer>[]
        : filter.isEmpty
        ? items
        : [
            for (final p in items)
              if (p.title.toLowerCase().contains(filter) ||
                  p.id.toLowerCase().contains(filter))
                p,
          ];
    return SizedBox(
      height: 360,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            s(widget.targetType == 3 ? 'inviteBotToGroup' : 'inviteToGroup'),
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
                : items == null
                ? const Center(child: TgProgress())
                : visible.isEmpty
                ? Center(
                    child: Text(
                      s('noResults'),
                      style: Tg.text(14, color: palette.secondaryText),
                    ),
                  )
                : ListView.builder(
                    itemCount: visible.length,
                    itemBuilder: (context, i) {
                      final peer = visible[i];
                      return TgButton(
                        onPressed: () => Navigator.pop(context, peer),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 8,
                        ),
                        child: Row(
                          children: [
                            TgAvatar(
                              id: peer.id,
                              name: peer.title,
                              url: peer.avatar,
                              size: 38,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                peer.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Tg.text(15, color: palette.panel.ink),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
