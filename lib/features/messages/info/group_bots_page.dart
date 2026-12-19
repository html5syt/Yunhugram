import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/avatar.dart';
import '../../../ui/bar.dart';
import '../../../ui/controls/detail_row.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/load_state.dart';
import '../../../ui/theme/theme.dart';
import '../../profile/subpage.dart';
import 'group_invite_sheet.dart';
import '../../../ui/toast.dart';

/// 群内机器人列表与管理页，支持邀请机器人入群及移除机器人。
class GroupBotsPage extends StatefulWidget {
  const GroupBotsPage({
    required this.client,
    required this.groupId,
    required this.strings,
    this.canManage = false,
    super.key,
  });

  final CoreClient client;
  final String groupId;
  final Strings strings;
  final bool canManage;

  @override
  State<GroupBotsPage> createState() => _GroupBotsPageState();
}

class _GroupBotsPageState extends State<GroupBotsPage> {
  List<Map<String, dynamic>> _bots = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.client.request('getGroupBots', {
        'groupId': widget.groupId,
      });
      if (!mounted) return;
      setState(() {
        _bots = (res['bots'] as List? ?? const []).cast<Map<String, dynamic>>();
      });
    } on ClientError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _inviteBot() async {
    if (await showGroupInviteSheet(
          context: context,
          client: widget.client,
          groupId: widget.groupId,
          strings: widget.strings,
          targetType: 3,
        ) &&
        mounted) {
      await _load();
    }
  }

  Future<void> _remove(Map<String, dynamic> bot) async {
    final s = widget.strings;
    final name = (bot['name'] as String?) ?? (bot['botId'] as String? ?? '');
    if (!await confirmTg(
          context,
          s,
          s('delete'),
          s('removeGroupBotConfirm').replaceFirst('{name}', name),
          action: 'delete',
        ) ||
        !mounted) {
      return;
    }
    try {
      await widget.client.request('removeGroupBot', {
        'groupId': widget.groupId,
        'botId': bot['botId'],
      });
      if (mounted) await _load();
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    return ProfileSubpage(
      title: s('groupBots'),
      strings: s,
      actions: [
        if (widget.canManage)
          TgBarButton(
            'poll_add_plus',
            label: s('inviteBotToGroup'),
            onTap: _inviteBot,
          ),
      ],
      body: LoadState(
        strings: s,
        loading: _loading,
        error: _error,
        emptyLabel: 'noGroupBots',
        isEmpty: _bots.isEmpty,
        onRetry: _load,
        child: ListView.builder(
          padding: const EdgeInsets.only(top: 8, bottom: 16),
          itemCount: _bots.length,
          itemBuilder: (context, index) {
            final bot = _bots[index];
            final id = (bot['botId'] as String?) ?? '';
            final name = (bot['name'] as String?) ?? id;
            final intro = (bot['introduction'] as String?) ?? '';
            return TgDetailRow(
              title: name,
              subtitle: intro.isEmpty ? '${s('cloudId')} $id' : intro,
              leading: TgAvatar(
                id: id,
                name: name,
                url: (bot['avatarUrl'] as String?) ?? '',
                size: 40,
              ),
              trailing: widget.canManage
                  ? TgBarButton(
                      'msg_delete',
                      label: s('delete'),
                      iconColor: palette.errorText,
                      onTap: () => _remove(bot),
                    )
                  : null,
              divider: index + 1 < _bots.length,
            );
          },
        ),
      ),
    );
  }
}
