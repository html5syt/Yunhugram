import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/theme/theme.dart';

/// 头衔由群资料决定；自定义标签不代表群权限。
class GroupRoles {
  GroupRoles(Map<String, dynamic> group)
    : owner = group['owner'] as String? ?? '',
      admins =
          (group['admin'] as List?)?.whereType<String>().toSet() ?? const {};

  final String owner;
  final Set<String> admins;

  String? title(String sender, bool tagged) => sender.isEmpty
      ? null
      : sender == owner
      ? 'groupOwner'
      : admins.contains(sender)
      ? 'groupAdmin'
      : tagged
      ? 'groupMember'
      : null;
}

Future<void> showGroupTags(
  BuildContext context,
  Strings s,
  String sender,
  List<String> tags,
) => showTgPanel<void>(context, (panel) {
  final p = TgTheme.of(panel);
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        sender.isEmpty ? s('groupTags') : sender,
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: Tg.text(20, color: p.panel.ink, weight: FontWeight.w600),
      ),
      const SizedBox(height: 16),
      for (final tag in tags.isEmpty ? [s('groupTagsEmpty')] : tags)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            tag,
            style: Tg.text(
              16,
              color: tags.isEmpty ? p.secondaryText : p.panel.ink,
            ),
          ),
        ),
      const SizedBox(height: 12),
      Align(
        alignment: AlignmentDirectional.centerEnd,
        child: TgTextButton(
          s('confirm'),
          onPressed: () => Navigator.pop(panel),
        ),
      ),
    ],
  );
}, label: s('groupTags'));
