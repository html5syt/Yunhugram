import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/avatar.dart';
import '../../../ui/bar.dart';
import '../../../ui/button.dart';
import '../../../ui/controls/detail_row.dart';
import '../../../ui/controls/menu.dart';
import '../../../ui/theme/theme.dart';
import '../../../ui/toast.dart';
import '../../home/models.dart';
import '../../profile/scroll_heading.dart';
import '../attachment_kind.dart';
import '../media/page.dart';
import '../message.dart';
import 'chat_info.dart';
import 'chat_settings.dart';
import 'sender_qr_dialog.dart';
import 'shared_media_section.dart';

/// 竖屏移动端发送者资料页，对照 Telegram Android 13.3.1 `ProfileActivity` 与 `ProfileActionsView` 实现。
class MobileSenderProfilePage extends StatefulWidget {
  const MobileSenderProfilePage({
    required this.client,
    required this.strings,
    required this.userId,
    required this.initialName,
    required this.initialAvatar,
    this.selfId,
    this.messages = const [],
    this.onOpenChat,
    this.onChanged,
    super.key,
  });

  final CoreClient client;
  final Strings strings;
  final String userId;
  final String initialName;
  final String initialAvatar;
  final String? selfId;
  final List<ChatMessage> messages;
  final ValueChanged<Peer>? onOpenChat;
  final VoidCallback? onChanged;

  @override
  State<MobileSenderProfilePage> createState() =>
      _MobileSenderProfilePageState();
}

class _MobileSenderProfilePageState extends State<MobileSenderProfilePage> {
  final _scroll = ScrollController();
  Map<String, dynamic>? _user;
  bool _savingMute = false;

  bool get _isSelf =>
      widget.selfId != null &&
      widget.selfId!.isNotEmpty &&
      widget.selfId == widget.userId;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final res = await widget.client.request('getChatUser', {
        'chatId': widget.userId,
      });
      if (!mounted) return;
      final data = res['user'];
      if (data is Map<String, dynamic>) {
        setState(() => _user = data);
      }
    } catch (_) {
      // 资料读取失败时仍展示头像与基础昵称。
    }
  }

  String get _displayName {
    final remark = _user?['remarkInfo'] as Map<String, dynamic>?;
    final remarkName = (remark?['remarkName'] as String?)?.trim() ?? '';
    if (remarkName.isNotEmpty) return remarkName;
    final name = (_user?['name'] as String?)?.trim() ?? '';
    if (name.isNotEmpty) return name;
    return widget.initialName.isNotEmpty ? widget.initialName : widget.userId;
  }

  String get _avatarUrl {
    final url = (_user?['avatarUrl'] as String?)?.trim() ?? '';
    return url.isNotEmpty ? url : widget.initialAvatar;
  }

  Peer _asPeer() => Peer(
    id: widget.userId,
    type: 1,
    name: _displayName,
    avatar: _avatarUrl,
  );

  Future<void> _copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) showTgToast(context, widget.strings('copied'));
  }

  void _openDirectChat() {
    final peer = _asPeer();
    Navigator.pop(context);
    widget.onOpenChat?.call(peer);
  }

  Future<void> _toggleMute() async {
    final muted = _user?['doNotDisturb'] as bool?;
    if (_savingMute || muted == null) return;
    setState(() => _savingMute = true);
    try {
      await widget.client.request('setChatMuted', {
        'chatId': widget.userId,
        'muted': !muted,
      });
      if (mounted) {
        setState(() => _user = {...?_user, 'doNotDisturb': !muted});
        widget.onChanged?.call();
      }
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _savingMute = false);
    }
  }

  Future<void> _shareContact() async {
    try {
      final res = await widget.client.request('getUserShareCard', {
        'chatId': widget.userId,
      });
      final link = (res['link'] as String?)?.trim() ?? '';
      if (link.isNotEmpty) {
        await _copy(link);
        return;
      }
    } catch (_) {
      // 分享链接暂时不可用时回退复制昵称与账号编号。
    }
    await _copy('$_displayName (${widget.userId})');
  }

  Future<void> _editRemark() async {
    if (_user == null) return;
    final changed = await openChatSettings(
      context,
      widget.client,
      widget.userId,
      widget.strings,
      _user!,
      ChatSettingsKind.remark,
    );
    if (changed == true && mounted) {
      widget.onChanged?.call();
      await _load();
    }
  }

  Future<void> _openFullInfo() async {
    final nav = Navigator.of(context);
    nav.pop();
    await openChatInfo(
      nav.context,
      widget.client,
      _asPeer(),
      widget.strings,
      selfId: widget.selfId,
      messages: widget.messages,
      onChanged: widget.onChanged,
    );
  }

  Future<void> _openMoreMenu(BuildContext anchor) async {
    final s = widget.strings;
    final muted = _user?['doNotDisturb'] as bool?;
    final items = <TgMenuItem>[
      TgMenuItem('copyId', s('copy'), 'menu_copy_s'),
      if (!_isSelf && _user != null)
        TgMenuItem('remark', s('editRemark'), 'msg_edit'),
      if (!_isSelf && muted != null)
        TgMenuItem(
          'mute',
          s(muted ? 'profileUnmute' : 'profileMute'),
          'msg_mute',
        ),
      TgMenuItem('fullInfo', s('chatProfile'), 'msg_openprofile'),
    ];
    final action = await showTgMenu(anchor, items, label: s('profileMore'));
    if (!mounted || action == null) return;
    switch (action) {
      case 'copyId':
        await _copy(widget.userId);
      case 'remark':
        await _editRemark();
      case 'mute':
        await _toggleMute();
      case 'fullInfo':
        await _openFullInfo();
    }
  }

  List<ChatMessage> _filteredMessages() => [
    for (final m in widget.messages)
      if (!m.recalled &&
          ((_isSelf && (m.outgoing || m.senderId == widget.userId)) ||
              (!_isSelf &&
                  (m.senderId.isEmpty || m.senderId == widget.userId))))
        m,
  ];

  Widget _wrapCard(TgPalette palette, Widget child) => Padding(
    padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: ColoredBox(color: palette.surface, child: child),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final s = widget.strings;
    final remark = _user?['remarkInfo'] as Map<String, dynamic>?;
    final phone = (remark?['phone'] as String?)?.trim() ?? '';
    final extraRemark = (remark?['extraRemark'] as String?)?.trim() ?? '';
    final intro = (_user?['introduction'] as String?)?.trim() ?? '';
    final muted = _user?['doNotDisturb'] as bool?;
    final isVip = _user?['isVip'] == true;
    final userMessages = _filteredMessages();

    final heading = <String, dynamic>{
      'id': widget.userId,
      'name': _displayName,
      'avatarUrl': _avatarUrl,
      'isVip': isVip,
    };

    final avatarUri = _avatarUrl.isEmpty
        ? null
        : Uri.tryParse(TgAvatar.resolveUrl(_avatarUrl));

    // 对照 ProfileActionsView.java (MODE_USER)：16dp 圆角动作栏（消息、静音、二维码、分享）。
    final actions = <(String icon, String label, VoidCallback? onTap)>[
      if (widget.onOpenChat != null)
        ('msg_viewchats', s('profileMessageAction'), _openDirectChat),
      if (!_isSelf && muted != null)
        (
          'msg_mute',
          s(muted ? 'profileUnmute' : 'profileMute'),
          _savingMute ? null : _toggleMute,
        ),
      (
        'msg_qrcode',
        s('profileQrAction'),
        () => showSenderQrDialog(
          context,
          client: widget.client,
          strings: s,
          userId: widget.userId,
          displayName: _displayName,
          avatarUrl: _avatarUrl,
        ),
      ),
      ('msg_share', s('profileShareAction'), _shareContact),
    ];

    final infoCard = Column(
      children: [
        if (intro.isNotEmpty)
          TgDetailRow(
            title: intro,
            subtitle: s('bio'),
            divider: true,
            onTap: () => _copy(intro),
          ),
        if (phone.isNotEmpty)
          TgDetailRow(
            title: phone,
            subtitle: s('profilePhone'),
            divider: true,
            onTap: () => _copy(phone),
          ),
        TgDetailRow(
          title: widget.userId,
          subtitle: s('accountId'),
          divider: extraRemark.isNotEmpty,
          trailing: TgButton(
            label: s('showQrCode'),
            radius: 18,
            padding: const EdgeInsets.all(6),
            onPressed: () => showSenderQrDialog(
              context,
              client: widget.client,
              strings: s,
              userId: widget.userId,
              displayName: _displayName,
              avatarUrl: _avatarUrl,
            ),
            child: TgIcon('msg_qrcode', size: 22, color: p.accentText),
          ),
          onTap: () => _copy(widget.userId),
        ),
        if (extraRemark.isNotEmpty)
          TgDetailRow(
            title: extraRemark,
            subtitle: s('profileRemark'),
            onTap: () => _copy(extraRemark),
          ),
      ],
    );

    final list = CustomScrollView(
      controller: _scroll,
      slivers: [
        SliverList.list(
          children: [
            const ProfileHeadingSpace(),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 12),
              child: Row(
                children: [
                  for (var i = 0; i < actions.length; i++) ...[
                    if (i > 0) const SizedBox(width: 7),
                    Expanded(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: p.surface,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: TgButton(
                          label: actions[i].$2,
                          radius: 16,
                          padding: const EdgeInsets.symmetric(horizontal: 2),
                          onPressed: actions[i].$3,
                          child: ExcludeSemantics(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 56),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  TgIcon(
                                    actions[i].$1,
                                    size: 24,
                                    color: p.accentText,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    actions[i].$2,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Tg.text(
                                      11,
                                      color: p.accentText,
                                      weight: FontWeight.w600,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            _wrapCard(p, infoCard),
            _wrapCard(
              p,
              SharedMediaSection(
                messages: userMessages,
                strings: s,
                client: widget.client,
                peer: Peer(
                  id: widget.userId,
                  type: 1,
                  name: _displayName,
                  avatar: _avatarUrl,
                ),
              ),
            ),
            _wrapCard(
              p,
              Column(
                children: [
                  if (!_isSelf && _user != null)
                    TgDetailRow(
                      title: s('editRemark'),
                      leading: TgIcon('msg_edit', color: p.secondaryText),
                      divider: true,
                      onTap: _editRemark,
                    ),
                  TgDetailRow(
                    title: s('shareContactInfo'),
                    leading: TgIcon('msg_share', color: p.secondaryText),
                    onTap: _shareContact,
                  ),
                ],
              ),
            ),
          ],
        ),
        const ProfileHeadingFooter(),
      ],
    );

    return ColoredBox(
      color: p.groupedSurface,
      child: SafeArea(
        child: ProfileScrollHeading(
          user: heading,
          strings: s,
          scroll: _scroll,
          toolbarBuilder: (_, iconColor, _) => TgBar.transparent(
            title: const SizedBox.shrink(),
            leading: TgBarButton(
              'ic_ab_back',
              label: s('back'),
              iconColor: iconColor,
              onTap: () => Navigator.maybePop(context),
            ),
            actions: [
              Builder(
                builder: (btnCtx) => TgBarButton(
                  'ic_ab_other',
                  label: s('profileMore'),
                  iconColor: iconColor,
                  onTap: () => _openMoreMenu(btnCtx),
                ),
              ),
            ],
          ),
          onExpandedAvatarTap: avatarUri == null
              ? null
              : () => openChatMedia(
                  context,
                  s,
                  (
                    kind: ChatAttachmentKind.image,
                    uri: avatarUri,
                    name: _displayName,
                    seconds: 0,
                    bytes: 0,
                    aspect: 1.0,
                  ),
                ),
          child: list,
        ),
      ),
    );
  }
}
