import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/controls/menu.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../../home/models.dart';
import '../../../ui/toast.dart';

enum MemberAction { permissions, tags, remove }

/// 只对普通成员显示管理入口；云湖服务端仍会核对实际权限。
bool canManageMember(int permission, String? selfId, Peer peer) =>
    selfId != null &&
    selfId != peer.id &&
    (permission == 100 || permission == 2) &&
    peer.permission == 0;

Future<MemberAction?> chooseMemberAction(
  BuildContext anchor,
  Strings s,
  String name,
) async {
  final action = await showTgMenu(
    anchor,
    [
      TgMenuItem(
        'permissions',
        s('memberPermissions'),
        'msg_permissions',
        desktopIcon: 'msg_permissions.webp',
      ),
      TgMenuItem(
        'tags',
        s('memberTags'),
        'msg_edit',
      ),
      TgMenuItem(
        'remove',
        s('memberRemove'),
        'msg_remove',
        desktopIcon: 'msg_remove.webp',
        destructive: true,
      ),
    ],
    label: name,
    minimumWidth: 190,
  );
  return MemberAction.values.asNameMap()[action];
}

const _durations = {
  600: 'memberMute10m',
  3600: 'memberMute1h',
  21600: 'memberMute6h',
  43200: 'memberMute12h',
  -1: 'memberMutePermanent',
};

Future<int?> chooseMemberMute(BuildContext context, Strings s, bool isMuted) =>
    showTgPanel<int>(
      context,
      (panel) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            s('memberPermissions'),
            style: Tg.text(
              20,
              color: TgTheme.of(panel).panel.ink,
              weight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          for (final entry in {
            if (isMuted) 0: 'memberUnmute',
            ..._durations,
          }.entries)
            TgTextButton(
              s(entry.value),
              onPressed: () => Navigator.pop(panel, entry.key),
            ),
        ],
      ),
      label: s('memberPermissions'),
    );

/// 弹出群标签授予/撤回面板（对应云湖 `/v1/group-tag/relate` 与 `relate-cancel`）。
Future<void> showMemberTagSheet({
  required BuildContext context,
  required CoreClient client,
  required String groupId,
  required String userId,
  required String userName,
  required Strings strings,
}) => showTgPanel<void>(
  context,
  (_) => _MemberTagPanel(
    client: client,
    groupId: groupId,
    userId: userId,
    userName: userName,
    strings: strings,
  ),
  label: strings('memberTags'),
);

class _MemberTagPanel extends StatefulWidget {
  const _MemberTagPanel({
    required this.client,
    required this.groupId,
    required this.userId,
    required this.userName,
    required this.strings,
  });

  final CoreClient client;
  final String groupId, userId, userName;
  final Strings strings;

  @override
  State<_MemberTagPanel> createState() => _MemberTagPanelState();
}

class _MemberTagPanelState extends State<_MemberTagPanel> {
  List<Map<String, dynamic>>? _tags;
  String? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final res = await widget.client.request('getGroupTags', {
        'groupId': widget.groupId,
      });
      if (mounted) {
        setState(() {
          _tags = (res['tags'] as List? ?? const [])
              .cast<Map<String, dynamic>>();
        });
      }
    } on ClientError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _apply(int tagId, {required bool grant}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.client.request(
        grant ? 'relateGroupTag' : 'unrelateGroupTag',
        {'userId': widget.userId, 'tagGroupId': tagId},
      );
      if (mounted) {
        showTgToast(context, widget.strings('tagUpdated'));
      }
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    final tags = _tags;
    return SizedBox(
      height: 300,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${s('memberTags')}  ${widget.userName}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Tg.text(
              18,
              color: palette.panel.ink,
              weight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _error != null
                ? Center(
                    child: Text(
                      _error!,
                      style: Tg.text(14, color: palette.errorText),
                    ),
                  )
                : tags == null
                ? const Center(child: TgProgress())
                : tags.isEmpty
                ? Center(
                    child: Text(
                      s('noGroupTags'),
                      style: Tg.text(14, color: palette.secondaryText),
                    ),
                  )
                : ListView.builder(
                    itemCount: tags.length,
                    itemBuilder: (context, i) {
                      final t = tags[i];
                      final id = (t['id'] as num?)?.toInt() ?? 0;
                      final name = (t['tag'] as String?) ?? '';
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Tg.text(15, color: palette.panel.ink),
                              ),
                            ),
                            TgTextButton(
                              s('assignTag'),
                              onPressed: _busy || id <= 0
                                  ? null
                                  : () => _apply(id, grant: true),
                            ),
                            TgTextButton(
                              s('revokeTag'),
                              onPressed: _busy || id <= 0
                                  ? null
                                  : () => _apply(id, grant: false),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TgTextButton(
              s('cancel'),
              onPressed: () => Navigator.pop(context),
            ),
          ),
        ],
      ),
    );
  }
}
