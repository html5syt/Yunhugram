import 'dart:async';
import 'dart:math' as math;
import '../../ui/controls/editable_text.dart';

import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/motion.dart';
import '../../ui/progress.dart';
import '../../ui/theme/theme.dart';

typedef LiveInviteResult = ({List<String> userIds, String title});

typedef _InviteCandidate = ({String id, String name, String avatar});

/// 参照 Telegram `image-3.png` 设计的「邀请成员」弹窗（替代已移除的“以哪个身份发起视频聊天”弹窗）。
Future<LiveInviteResult?> showLiveInviteDialog({
  required BuildContext context,
  required CoreClient client,
  required Strings strings,
  required String chatId,
  required int chatType,
  String? selfId,
  bool showTitleInput = true,
  String initialTitle = '',
}) => showGeneralDialog<LiveInviteResult>(
  context: context,
  barrierDismissible: true,
  barrierLabel: strings('liveInviteMembers'),
  barrierColor: const Color(0x88000000),
  transitionDuration: TgMotion.of(context, TgMotion.modal),
  pageBuilder: (_, _, _) => _LiveInviteDialog(
    client: client,
    strings: strings,
    chatId: chatId,
    chatType: chatType,
    selfId: selfId,
    showTitleInput: showTitleInput,
    initialTitle: initialTitle,
  ),
  transitionBuilder: (_, anim, _, child) => FadeTransition(
    opacity: CurvedAnimation(parent: anim, curve: Curves.easeOut),
    child: child,
  ),
);

class _LiveInviteDialog extends StatefulWidget {
  const _LiveInviteDialog({
    required this.client,
    required this.strings,
    required this.chatId,
    required this.chatType,
    this.selfId,
    required this.showTitleInput,
    required this.initialTitle,
  });

  final CoreClient client;
  final Strings strings;
  final String chatId;
  final int chatType;
  final String? selfId;
  final bool showTitleInput;
  final String initialTitle;

  @override
  State<_LiveInviteDialog> createState() => _LiveInviteDialogState();
}

class _LiveInviteDialogState extends State<_LiveInviteDialog> {
  final _search = TextEditingController();
  final _title = TextEditingController();
  final _searchFocus = FocusNode();
  final _titleFocus = FocusNode();
  final _selected = <String>{};
  List<_InviteCandidate> _members = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _title.text = widget.initialTitle;
    _search.addListener(() => setState(() {}));
    unawaited(_loadCandidates());
  }

  @override
  void dispose() {
    _search.dispose();
    _title.dispose();
    _searchFocus.dispose();
    _titleFocus.dispose();
    super.dispose();
  }

  Future<void> _loadCandidates() async {
    final found = <_InviteCandidate>[];
    final seen = <String>{};
    try {
      if (widget.chatType == 2) {
        final res = await widget.client.request('getGroupMembers', {
          'chatId': widget.chatId,
          'page': 1,
          'size': 80,
        });
        final rawRows = (res['members'] as List?) ??
            (res['list'] as List?) ??
            const [];
        for (final row in rawRows) {
          if (row is! Map) continue;
          final info = row['userInfo'] is Map ? row['userInfo'] as Map : row;
          final id = ((info['userId'] ?? info['id'] ?? row['userId'] ?? row['id']) ?? '')
              .toString()
              .trim();
          if (id.isEmpty || id == widget.selfId || !seen.add(id)) continue;
          final nick = (info['nickname'] ?? row['nickname'] ?? '').toString().trim();
          final fallback = (info['name'] ?? row['name'] ?? '').toString().trim();
          final name = nick.isNotEmpty
              ? nick
              : (fallback.isNotEmpty ? fallback : id);
          final avatar =
              ((info['avatarUrl'] ?? row['avatarUrl']) ?? '').toString();
          found.add((id: id, name: name, avatar: avatar));
        }
      } else {
        final res = await widget.client.request('getContacts', const {});
        for (final row in (res['users'] as List? ?? const [])) {
          if (row is! Map<String, dynamic>) continue;
          final id = (row['id'] as String?) ?? (row['chatId'] as String?) ?? '';
          if (id.isEmpty || id == widget.selfId || !seen.add(id)) continue;
          final name = (row['name'] as String?)?.trim() ?? id;
          final avatar = (row['avatarUrl'] as String?) ?? '';
          found.add((id: id, name: name, avatar: avatar));
        }
      }
    } catch (_) {}
    if (mounted) {
      setState(() {
        _members = found;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final screen = MediaQuery.sizeOf(context);
    final width = math.min(392.0, math.max(300.0, screen.width - 36));
    final maxH = math.min(540.0, math.max(360.0, screen.height - 64));
    final query = _search.text.trim().toLowerCase();
    final filtered = query.isEmpty
        ? _members
        : _members
              .where(
                (m) =>
                    m.name.toLowerCase().contains(query) ||
                    m.id.toLowerCase().contains(query),
              )
              .toList(growable: false);

    final palette = TgTheme.of(context);
    final isDark = palette.brightness == Brightness.dark;
    final cardBg = palette.panel.surface;
    final sectionBg = palette.groupedSurface;
    final primary = palette.primaryText;
    final muted = palette.secondaryText;
    final accent = palette.accentText;
    final divider = palette.divider;

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width, maxHeight: maxH),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: cardBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: isDark ? const Color(0x22ffffff) : divider, width: 0.7),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
                  child: Text(
                    s('liveInviteMembers'),
                    style: Tg.text(17.5, color: primary, weight: FontWeight.w600),
                  ),
                ),
                if (widget.showTitleInput)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: sectionBg,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        child: Stack(
                          children: [
                            if (_title.text.isEmpty)
                              Text(
                                s('liveRoomTitleHint'),
                                style: Tg.text(13.5, color: muted),
                              ),
                            TgEditableText(
                              controller: _title,
                              focusNode: _titleFocus,
                              style: Tg.text(13.5, color: primary),
                              cursorColor: accent,
                              backgroundCursorColor: muted,
                              onChanged: (_) => setState(() {}),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
                  child: Row(
                    children: [
                      TgIcon('msg_search', size: 18, color: muted),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Stack(
                          children: [
                            if (_search.text.isEmpty)
                              Text(
                                s('search'),
                                style: Tg.text(14, color: muted),
                              ),
                            TgEditableText(
                              controller: _search,
                              focusNode: _searchFocus,
                              style: Tg.text(14, color: primary),
                              cursorColor: accent,
                              backgroundCursorColor: muted,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                ColoredBox(
                  color: sectionBg,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 6,
                    ),
                    child: Text(
                      s('liveContactsSection'),
                      style: Tg.text(12.5, color: muted, weight: FontWeight.w500),
                    ),
                  ),
                ),
                Expanded(
                  child: _loading
                      ? Center(child: TgProgress(color: accent))
                      : filtered.isEmpty
                      ? Center(
                          child: Text(
                            s('searchEmpty'),
                            style: Tg.text(13.5, color: muted),
                          ),
                        )
                      : ListView.builder(
                          itemCount: filtered.length,
                          itemBuilder: (_, index) {
                            final item = filtered[index];
                            final checked = _selected.contains(item.id);
                            return TgButton(
                              label: item.name,
                              radius: 0,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 18,
                                vertical: 8,
                              ),
                              onPressed: () => setState(() {
                                if (!checked) {
                                  _selected.add(item.id);
                                } else {
                                  _selected.remove(item.id);
                                }
                              }),
                              child: Row(
                                children: [
                                  Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      TgAvatar(
                                        id: item.id,
                                        name: item.name,
                                        url: item.avatar,
                                        size: 40,
                                      ),
                                      if (checked)
                                        Positioned(
                                          right: -2,
                                          bottom: -2,
                                          child: DecoratedBox(
                                            decoration: BoxDecoration(
                                              color: accent,
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: cardBg,
                                                width: 2,
                                              ),
                                            ),
                                            child: const SizedBox.square(
                                              dimension: 18,
                                              child: Center(
                                                child: TgIcon(
                                                  'ic_ab_done',
                                                  size: 12,
                                                  color: Color(0xffffffff),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.name,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: Tg.text(
                                            14,
                                            color: primary,
                                            weight: FontWeight.w600,
                                          ),
                                        ),
                                        Text(
                                          item.id,
                                          style: Tg.text(12, color: muted),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TgButton(
                        label: s('cancel'),
                        radius: 6,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        onPressed: () => Navigator.pop(context),
                        child: Text(
                          s('cancel'),
                          style: Tg.text(
                            14,
                            color: accent,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      TgButton(
                        key: const ValueKey('live_invite_confirm'),
                        label: _selected.isEmpty
                            ? s('liveStartDirectly')
                            : s('liveInvite'),
                        radius: 6,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        onPressed: () => Navigator.pop<LiveInviteResult>(
                          context,
                          (
                            userIds: _selected.toList(growable: false),
                            title: _title.text.trim(),
                          ),
                        ),
                        child: Text(
                          _selected.isEmpty
                              ? s('liveStartDirectly')
                              : '${s('liveInvite')} (${_selected.length})',
                          style: Tg.text(
                            14,
                            color: accent,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
