import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/controls/menu.dart';
import '../../../ui/theme/theme.dart';
import '../../home/models.dart';

enum MemberAction { permissions, remove }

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
