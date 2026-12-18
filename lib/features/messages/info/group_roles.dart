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
  List<String> tags, {
  String? roleLabel,
}) => showTgPanel<void>(context, (panel) {
  final p = TgTheme.of(panel);
  final hasRole = roleLabel != null && roleLabel.trim().isNotEmpty;
  final cleanTags = tags
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty)
      .toList(growable: false);
  return Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        s('groupTags'),
        style: Tg.text(19, color: p.panel.ink, weight: FontWeight.w600),
      ),
      if (sender.trim().isNotEmpty) ...[
        const SizedBox(height: 4),
        Text(
          sender.trim(),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Tg.text(14, color: p.secondaryText),
        ),
      ],
      if (hasRole) ...[
        const SizedBox(height: 16),
        Text(
          s('groupIdentityLabel'),
          style: Tg.text(12.5, color: p.secondaryText, weight: FontWeight.w500),
        ),
        const SizedBox(height: 6),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: p.accentText.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Text(
                roleLabel.trim(),
                style: Tg.text(
                  13.5,
                  color: p.accentText,
                  weight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ],
      const SizedBox(height: 14),
      Text(
        s('groupCustomTagsLabel'),
        style: Tg.text(12.5, color: p.secondaryText, weight: FontWeight.w500),
      ),
      const SizedBox(height: 8),
      if (cleanTags.isEmpty)
        Text(
          s('groupTagsEmpty'),
          style: Tg.text(14, color: p.secondaryText),
        )
      else
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final tag in cleanTags)
              DecoratedBox(
                decoration: BoxDecoration(
                  color: p.groupedSurface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: p.divider.withValues(alpha: 0.8),
                    width: 0.75,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Text(
                    tag,
                    style: Tg.text(14, color: p.panel.ink),
                  ),
                ),
              ),
          ],
        ),
      const SizedBox(height: 12),
      Text(
        s('groupTagsHint'),
        style: Tg.text(12, color: p.secondaryText),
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
