import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/theme/theme.dart';
import '../message.dart';

/// 群气泡右上角头衔类型：区分群主、管理员（高亮胶囊）与普通成员自定义标签。
enum GroupRoleKind { none, tag, admin, owner }

/// 单条群消息气泡需要显示的头衔与样式信息。
typedef BubbleRoleBadge = ({
  String text,
  GroupRoleKind kind,
  Color? customColor,
});

/// 解析云湖标签自带的十六进制颜色字符串（如 `#3A8BFF` 或 `3A8BFF`）。
Color? parseGroupTagColor(String? raw) {
  if (raw == null) return null;
  var hex = raw.trim();
  if (hex.isEmpty) return null;
  if (hex.startsWith('#')) hex = hex.substring(1);
  if (hex.length == 6) hex = 'ff$hex';
  if (hex.length != 8) return null;
  final value = int.tryParse(hex, radix: 16);
  return value == null ? null : Color(value);
}

/// 头衔由群资料决定；自定义标签不代表群权限。
class GroupRoles {
  GroupRoles(Map<String, dynamic> group)
    : owner = group['owner'] as String? ?? '',
      admins =
          (group['admin'] as List?)?.whereType<String>().toSet() ?? const {};

  final String owner;
  final Set<String> admins;

  GroupRoleKind kindOf(String sender, {bool hasCustomTag = false}) =>
      sender.isEmpty
      ? GroupRoleKind.none
      : sender == owner
      ? GroupRoleKind.owner
      : admins.contains(sender)
      ? GroupRoleKind.admin
      : hasCustomTag
      ? GroupRoleKind.tag
      : GroupRoleKind.none;

  String? title(String sender, bool tagged) => switch (kindOf(
    sender,
    hasCustomTag: tagged,
  )) {
    GroupRoleKind.owner => 'groupOwner',
    GroupRoleKind.admin => 'groupAdmin',
    GroupRoleKind.tag => 'groupMember',
    GroupRoleKind.none => null,
  };
}

/// 按 Telegram 群头衔规则计算气泡头衔：群主与管理员优先显示高亮身份，普通成员直接显示所佩戴标签。
BubbleRoleBadge? resolveBubbleRole({
  required Strings strings,
  required GroupRoles? roles,
  required ChatMessage message,
}) {
  final tagItems = chatMessageTagItems(message);
  final kind =
      roles?.kindOf(message.senderId, hasCustomTag: tagItems.isNotEmpty) ??
      (tagItems.isNotEmpty ? GroupRoleKind.tag : GroupRoleKind.none);
  return switch (kind) {
    GroupRoleKind.owner => (
      text: strings('groupOwner'),
      kind: GroupRoleKind.owner,
      customColor: null,
    ),
    GroupRoleKind.admin => (
      text: strings('groupAdmin'),
      kind: GroupRoleKind.admin,
      customColor: null,
    ),
    GroupRoleKind.tag when tagItems.isNotEmpty => (
      text: tagItems.first.text,
      kind: GroupRoleKind.tag,
      customColor: parseGroupTagColor(tagItems.first.color),
    ),
    _ => null,
  };
}

/// 组装鼠标悬浮在群标签或身份头衔上时展示的完整提示文案。
String buildGroupRoleTooltip({
  required Strings strings,
  required BubbleRoleBadge badge,
  required List<String> tags,
}) {
  final cleanTags = tags
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty)
      .toList(growable: false);
  final isRole =
      badge.kind == GroupRoleKind.owner || badge.kind == GroupRoleKind.admin;
  if (isRole) {
    if (cleanTags.isEmpty) return badge.text;
    return '${badge.text}\n${strings('groupTagsTooltipPrefix')}${cleanTags.join('、')}';
  }
  if (cleanTags.isEmpty) return badge.text;
  return '${strings('groupTagsTooltipPrefix')}${cleanTags.join('、')}';
}

Future<void> showGroupTags(
  BuildContext context,
  Strings s,
  String sender,
  List<String> tags, {
  String? roleLabel,
  List<({String text, String? color})>? tagItems,
}) => showTgPanel<void>(context, (panel) {
  final p = TgTheme.of(panel);
  final isDark = p.brightness == Brightness.dark;
  final hasRole = roleLabel != null && roleLabel.trim().isNotEmpty;
  final cleanTags = tagItems != null
      ? [
          for (final item in tagItems)
            if (item.text.trim().isNotEmpty)
              (text: item.text.trim(), color: parseGroupTagColor(item.color)),
        ]
      : [
          for (final t in tags)
            if (t.trim().isNotEmpty) (text: t.trim(), color: null),
        ];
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
                  color: tag.color != null
                      ? tag.color!.withValues(alpha: isDark ? 0.22 : 0.14)
                      : p.groupedSurface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: tag.color != null
                        ? tag.color!.withValues(alpha: isDark ? 0.58 : 0.44)
                        : p.divider.withValues(alpha: 0.8),
                    width: 0.85,
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (tag.color != null) ...[
                        DecoratedBox(
                          decoration: BoxDecoration(
                            color: tag.color,
                            shape: BoxShape.circle,
                          ),
                          child: const SizedBox.square(dimension: 7),
                        ),
                        const SizedBox(width: 6),
                      ],
                      Text(
                        tag.text,
                        style: Tg.text(
                          14,
                          color: tag.color ?? p.panel.ink,
                          weight: tag.color != null
                              ? FontWeight.w600
                              : FontWeight.w400,
                        ),
                      ),
                    ],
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
