import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/theme/theme.dart';
import '../home/models.dart';

/// 检测光标前是否存在正在输入的 `@` 提及词，返回替换范围与查询关键字。
({int start, int end, String query})? activeMentionQuery(
  TextEditingValue value,
) {
  final caret = value.selection.baseOffset;
  if (!value.selection.isCollapsed || caret <= 0 || caret > value.text.length) {
    return null;
  }
  final prefix = value.text.substring(0, caret);
  final at = prefix.lastIndexOf('@');
  if (at < 0) return null;
  if (at > 0 && !RegExp(r'\s').hasMatch(prefix[at - 1])) return null;
  final query = prefix.substring(at + 1);
  if (query.contains(RegExp(r'\s')) || query.length > 32) return null;
  return (start: at, end: caret, query: query);
}

/// 群聊输入 `@` 时在输入栏上方弹出的 Telegram 风格成员提及候选条。
class ChatMentionBar extends StatefulWidget {
  const ChatMentionBar({
    required this.client,
    required this.groupId,
    required this.controller,
    required this.desktop,
    required this.onPick,
    super.key,
  });

  final CoreClient client;
  final String groupId;
  final TextEditingController controller;
  final bool desktop;
  final void Function(Peer member, int start, int end) onPick;

  @override
  State<ChatMentionBar> createState() => _ChatMentionBarState();
}

class _ChatMentionBarState extends State<ChatMentionBar> {
  Timer? _debounce;
  String? _lastQuery;
  ({int start, int end, String query})? _active;
  List<Peer> _members = const [];
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
  }

  @override
  void didUpdateWidget(covariant ChatMentionBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
    }
    if (oldWidget.groupId != widget.groupId) {
      _lastQuery = null;
      _active = null;
      _members = const [];
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  void _onTextChanged() {
    final next = activeMentionQuery(widget.controller.value);
    if (next == null) {
      if (_active != null || _members.isNotEmpty) {
        _debounce?.cancel();
        setState(() {
          _active = null;
          _lastQuery = null;
          _members = const [];
        });
      }
      return;
    }
    _active = next;
    if (next.query == _lastQuery) return;
    _lastQuery = next.query;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 160), () {
      unawaited(_fetch(next.query));
    });
  }

  Future<void> _fetch(String query) async {
    final rev = ++_revision;
    try {
      final result = await widget.client.request('getGroupMembers', {
        'chatId': widget.groupId,
        'page': 1,
        'query': query,
      });
      if (!mounted || rev != _revision || _active == null) return;
      final list = <Peer>[];
      for (final row in (result['members'] as List? ?? const [])
          .cast<Map<String, dynamic>>()) {
        final user = row['userInfo'] as Map<String, dynamic>?;
        final id = (user?['userId'] as String?)?.trim();
        if (id == null || id.isEmpty) continue;
        String pickName(Object? v) => v is String ? v.trim() : '';
        final rawName = [
          pickName(row['groupNickname']),
          pickName(row['nickname']),
          pickName(user?['name']),
          pickName(user?['nickname']),
        ].firstWhere((n) => n.isNotEmpty, orElse: () => '');
        list.add(
          Peer(
            id: id,
            type: 1,
            name: rawName.isNotEmpty ? rawName : id,
            avatar: (user?['avatarUrl'] as String?) ?? '',
          ),
        );
        if (list.length >= 20) break;
      }
      setState(() => _members = list);
    } on ClientError {
      // 网络波动时不打断用户继续输入。
    }
  }

  @override
  Widget build(BuildContext context) {
    final active = _active;
    if (active == null || _members.isEmpty) return const SizedBox.shrink();
    final palette = TgTheme.of(context);
    final surface = widget.desktop
        ? palette.desktopComposer.surface
        : palette.chat.composer.glass.solid.withValues(alpha: 0.96);
    final height = math.min(4, _members.length) * 44.0;
    final list = SizedBox(
      height: height,
      child: ListView.builder(
        itemExtent: 44,
        itemCount: _members.length,
        itemBuilder: (context, index) {
          final member = _members[index];
          return TgButton(
            onPressed: () => widget.onPick(member, active.start, active.end),
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                TgAvatar(
                  id: member.id,
                  name: member.name,
                  url: member.avatar,
                  size: 30,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    member.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Tg.text(
                      14,
                      color: palette.primaryText,
                      weight: FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  member.id,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Tg.text(12.5, color: palette.secondaryText),
                ),
              ],
            ),
          );
        },
      ),
    );
    if (widget.desktop) {
      return DecoratedBox(
        decoration: BoxDecoration(
          color: surface,
          border: Border(top: BorderSide(color: palette.divider, width: 0.5)),
        ),
        child: list,
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: surface,
            boxShadow: const [
              BoxShadow(
                color: Color(0x18000000),
                blurRadius: 6,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: list,
        ),
      ),
    );
  }
}
