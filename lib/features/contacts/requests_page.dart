import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/desktop/desktop_box.dart';
import '../../ui/progress.dart';
import '../../ui/theme/theme.dart';
import '../../ui/toast.dart';
import '../profile/subpage.dart';

/// 参照 Telegram Desktop `RequestsBoxController` / Android `MemberRequestsActivity`：
/// 展示好友申请、进群申请与群邀请列表，提供行内“同意”“拒绝”及清理操作。
Future<void> openFriendRequestsPage({
  required BuildContext context,
  required CoreClient client,
  required Strings strings,
  String? filterGroupId,
  VoidCallback? onChanged,
}) => pushTgAdaptivePage<void>(
  context,
  desktopWidth: 420,
  desktopHeight: 600,
  label: strings(filterGroupId == null ? 'friendRequests' : 'groupJoinRequests'),
  (_) => _FriendRequestsPage(
    client: client,
    strings: strings,
    filterGroupId: filterGroupId,
    onChanged: onChanged,
  ),
);

class _FriendRequestItem {
  _FriendRequestItem({
    required this.requestId,
    required this.name,
    required this.avatar,
    required this.groupName,
    required this.groupAvatar,
    required this.botName,
    required this.botAvatar,
    required this.targetType,
    required this.targetId,
    required this.sourceType,
    required this.result,
    required this.note,
    required this.inviteAtStr,
    required this.inviterId,
    required this.receiverId,
    required this.receiverName,
  });

  factory _FriendRequestItem.fromJson(Map<String, dynamic> m) =>
      _FriendRequestItem(
        requestId: (m['requestId'] as num?)?.toInt() ?? 0,
        name: (m['name'] as String?) ?? '',
        avatar: (m['avatar'] as String?) ?? '',
        groupName: (m['groupName'] as String?) ?? '',
        groupAvatar: (m['groupAvatar'] as String?) ?? '',
        botName: (m['botName'] as String?) ?? '',
        botAvatar: (m['botAvatar'] as String?) ?? '',
        targetType: (m['targetType'] as num?)?.toInt() ?? 1,
        targetId: (m['targetId'] as String?) ?? '',
        sourceType: (m['sourceType'] as num?)?.toInt() ?? 0,
        result: (m['result'] as num?)?.toInt() ?? 0,
        note: (m['note'] as String?) ?? '',
        inviteAtStr: (m['inviteAtStr'] as String?) ?? '',
        inviterId: (m['inviterId'] as String?) ?? '',
        receiverId: (m['receiverId'] as String?) ?? '',
        receiverName: (m['receiverName'] as String?) ?? '',
      );

  final int requestId;
  final String name, avatar, groupName, groupAvatar, botName, botAvatar;
  final int targetType, sourceType;
  final String targetId, note, inviteAtStr, inviterId, receiverId, receiverName;
  int result;
}

class _FriendRequestsPage extends StatefulWidget {
  const _FriendRequestsPage({
    required this.client,
    required this.strings,
    this.filterGroupId,
    this.onChanged,
  });

  final CoreClient client;
  final Strings strings;
  final String? filterGroupId;
  final VoidCallback? onChanged;

  @override
  State<_FriendRequestsPage> createState() => _FriendRequestsPageState();
}

class _FriendRequestsPageState extends State<_FriendRequestsPage> {
  final _items = <_FriendRequestItem>[];
  final _busyIds = <int>{};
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
      final res = await widget.client.request('getFriendRequests');
      final raw = res['requests'] as List? ?? const [];
      final parsed = [
        for (final row in raw)
          if (row is Map<String, dynamic>) _FriendRequestItem.fromJson(row),
      ];
      final gid = widget.filterGroupId;
      final filtered = gid == null
          ? parsed
          : parsed.where((r) => r.targetType == 2 && r.targetId == gid).toList();
      if (!mounted) return;
      setState(() {
        _items
          ..clear()
          ..addAll(filtered);
        _loading = false;
      });
    } on ClientError catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    }
  }

  Future<void> _handle(_FriendRequestItem item, int agree) async {
    if (_busyIds.contains(item.requestId)) return;
    setState(() => _busyIds.add(item.requestId));
    final s = widget.strings;
    try {
      if (item.targetType == 2) {
        try {
          await widget.client.request('agreeGroupInvite', {
            'id': item.requestId,
            'agree': agree,
          });
        } on ClientError {
          await widget.client.request('agreeFriendApply', {
            'id': item.requestId,
            'agree': agree,
          });
        }
      } else {
        await widget.client.request('agreeFriendApply', {
          'id': item.requestId,
          'agree': agree,
        });
      }
      if (!mounted) return;
      setState(() => item.result = agree);
      showTgToast(
        context,
        s(agree == 1 ? 'requestApproved' : 'requestRejected'),
      );
      widget.onChanged?.call();
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busyIds.remove(item.requestId));
    }
  }

  Future<void> _delete(_FriendRequestItem item) async {
    if (_busyIds.contains(item.requestId)) return;
    setState(() => _busyIds.add(item.requestId));
    try {
      await widget.client.request('deleteFriendRequest', {
        'id': item.requestId,
      });
      if (!mounted) return;
      setState(() => _items.removeWhere((e) => e.requestId == item.requestId));
      widget.onChanged?.call();
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _busyIds.remove(item.requestId));
    }
  }

  String _subtitle(_FriendRequestItem item, Strings s) {
    final kind = switch (item.targetType) {
      2 => item.groupName.isNotEmpty
          ? '${s('requestApplyGroup')} ${item.groupName}'
          : s('requestApplyGroup'),
      3 => item.botName.isNotEmpty
          ? '${s('requestApplyBot')} ${item.botName}'
          : s('requestApplyBot'),
      _ => s('requestApplyFriend'),
    };
    final parts = <String>[
      kind,
      if (item.note.trim().isNotEmpty) item.note.trim(),
      if (item.inviteAtStr.trim().isNotEmpty) item.inviteAtStr.trim(),
    ];
    return parts.join('  ');
  }

  String _statusLabel(int result, Strings s) => switch (result) {
    1 => s('requestApproved'),
    2 => s('requestRejected'),
    3 || 4 => s('requestExpired'),
    _ => s('requestIgnore'),
  };

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final p = TgTheme.of(context);
    final title = s(
      widget.filterGroupId == null ? 'friendRequests' : 'groupJoinRequests',
    );

    return ProfileSubpage(
      title: title,
      strings: s,
      body: _loading
          ? const Center(child: TgProgress())
          : _error != null
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 10,
                children: [
                  Text(_error!, style: Tg.text(14.5, color: p.secondaryText)),
                  TgTextButton(s('retry'), onPressed: _load),
                ],
              ),
            )
          : _items.isEmpty
          ? Center(
              child: Text(
                s('requestsEmpty'),
                style: Tg.text(15, color: p.secondaryText),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 8),
              itemCount: _items.length,
              separatorBuilder: (_, _) => Padding(
                padding: const EdgeInsets.only(left: 72),
                child: ColoredBox(
                  color: p.divider,
                  child: const SizedBox(height: 0.5),
                ),
              ),
              itemBuilder: (_, index) {
                final item = _items[index];
                final busy = _busyIds.contains(item.requestId);
                final displayName = item.name.isNotEmpty
                    ? item.name
                    : (item.groupName.isNotEmpty
                        ? item.groupName
                        : item.inviterId);
                final displayAvatar = item.avatar.isNotEmpty
                    ? item.avatar
                    : item.groupAvatar;
                final avatarId = item.inviterId.isNotEmpty
                    ? item.inviterId
                    : item.targetId;
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 10,
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TgAvatar(
                        id: avatarId,
                        name: displayName,
                        url: displayAvatar,
                        size: 44,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 4,
                          children: [
                            Text(
                              displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Tg.text(
                                15,
                                color: p.primaryText,
                                weight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              _subtitle(item, s),
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                              style: Tg.text(13, color: p.secondaryText),
                            ),
                            const SizedBox(height: 4),
                            if (item.result == 0)
                              Row(
                                spacing: 8,
                                children: [
                                  TgButton(
                                    filled: true,
                                    radius: 8,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 6,
                                    ),
                                    onPressed: busy
                                        ? null
                                        : () => _handle(item, 1),
                                    child: Text(
                                      s('requestAgree'),
                                      style: Tg.text(
                                        13.5,
                                        color: p.floating.ink,
                                        weight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  TgButton(
                                    radius: 8,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                    onPressed: busy
                                        ? null
                                        : () => _handle(item, 2),
                                    child: Text(
                                      s('requestReject'),
                                      style: Tg.text(
                                        13.5,
                                        color: p.secondaryText,
                                        weight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                  if (busy) const TgProgress(size: 16),
                                ],
                              )
                            else
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    _statusLabel(item.result, s),
                                    style: Tg.text(
                                      13,
                                      color: item.result == 1
                                          ? p.accentText
                                          : p.secondaryText,
                                      weight: FontWeight.w500,
                                    ),
                                  ),
                                  TgButton(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 4,
                                    ),
                                    onPressed: busy
                                        ? null
                                        : () => _delete(item),
                                    child: Text(
                                      s('requestDelete'),
                                      style: Tg.text(
                                        12.5,
                                        color: p.secondaryText,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
