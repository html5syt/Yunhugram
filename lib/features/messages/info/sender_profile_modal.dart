import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/avatar.dart';
import '../../../ui/button.dart';
import '../../../ui/controls/menu.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/desktop/desktop_box.dart';
import '../../../ui/motion.dart';
import '../../../ui/painting/desktop_text.dart';
import '../../../ui/platform.dart';
import '../../../ui/theme/theme.dart';
import '../../../ui/toast.dart';
import '../../home/models.dart';
import '../attachment_kind.dart';
import '../media/page.dart';
import '../message.dart';
import 'chat_info.dart';
import 'chat_settings.dart';
import 'mobile_sender_profile.dart';
import 'sender_qr_dialog.dart';

final _profileLinkPattern = RegExp(r'https?://[^\s<>()]+');

/// 点击聊天记录中的用户头像时弹出 Telegram 风格居中资料卡：
/// 包含大头像、昵称、消息/更多快捷按钮、用户 ID/手机/备注、当前会话共享媒体统计与分享联系人入口。
Future<void> showSenderProfileModal(
  BuildContext context, {
  required CoreClient client,
  required Strings strings,
  required String userId,
  required String initialName,
  required String initialAvatar,
  String? selfId,
  List<ChatMessage> messages = const [],
  ValueChanged<Peer>? onOpenChat,
  VoidCallback? onChanged,
}) async {
  if (userId.isEmpty) return;
  if (!tgIsDesktopLayout(context)) {
    await pushTgAdaptivePage<void>(
      context,
      (_) => MobileSenderProfilePage(
        client: client,
        strings: strings,
        userId: userId,
        initialName: initialName,
        initialAvatar: initialAvatar,
        selfId: selfId,
        messages: messages,
        onOpenChat: onOpenChat,
        onChanged: onChanged,
      ),
    );
    return;
  }
  await showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: strings('chatProfile'),
    barrierColor: const Color(0x66000000),
    transitionDuration: TgMotion.of(context, TgMotion.modal),
    pageBuilder: (dialogContext, _, _) => _SenderProfileDialog(
      client: client,
      strings: strings,
      userId: userId,
      initialName: initialName,
      initialAvatar: initialAvatar,
      selfId: selfId,
      messages: messages,
      onOpenChat: onOpenChat,
      onChanged: onChanged,
    ),
    transitionBuilder: (_, animation, _, child) {
      final curve = CurvedAnimation(
        parent: animation,
        curve: TgMotion.desktopEaseOut,
        reverseCurve: TgMotion.easeIn,
      );
      return FadeTransition(
        opacity: curve,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.95, end: 1.0).animate(curve),
          child: child,
        ),
      );
    },
  );
}

class _SenderProfileDialog extends StatefulWidget {
  const _SenderProfileDialog({
    required this.client,
    required this.strings,
    required this.userId,
    required this.initialName,
    required this.initialAvatar,
    this.selfId,
    this.messages = const [],
    this.onOpenChat,
    this.onChanged,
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
  State<_SenderProfileDialog> createState() => _SenderProfileDialogState();
}

class _SenderProfileDialogState extends State<_SenderProfileDialog> {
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

  String get _avatarUrl =>
      (_user?['avatarUrl'] as String?) ?? widget.initialAvatar;

  Peer _asPeer() {
    final remark = _user?['remarkInfo'] as Map<String, dynamic>?;
    return Peer(
      id: widget.userId,
      type: 1,
      name: (_user?['name'] as String?) ?? widget.initialName,
      remark: (remark?['remarkName'] as String?) ?? '',
      avatar: _avatarUrl,
    );
  }

  Future<void> _copy(String value) async {
    if (value.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) showTgToast(context, widget.strings('copied'));
  }

  Future<void> _shareContact() async {
    try {
      final res = await widget.client.request('createShare', {
        'chatId': widget.userId,
        'chatType': 1,
        'chatName': _displayName,
      });
      final url = (res['url'] as String?)?.trim() ?? '';
      if (url.isNotEmpty) {
        await _copy('$_displayName $url');
        return;
      }
    } catch (_) {
      // 分享链接暂时不可用时回退复制昵称与账号编号。
    }
    await _copy('$_displayName (${widget.userId})');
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
        if (_user == null) return;
        final changed = await openChatSettings(
          context,
          widget.client,
          widget.userId,
          s,
          _user!,
          ChatSettingsKind.remark,
        );
        if (changed == true && mounted) {
          widget.onChanged?.call();
          await _load();
        }
      case 'mute':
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
          if (mounted) await noticeTg(context, s, e.message);
        } finally {
          if (mounted) setState(() => _savingMute = false);
        }
      case 'fullInfo':
        await _openFullInfo();
    }
  }

  ({int photos, int videos, int files, int links}) _countMedia() {
    var photos = 0;
    var videos = 0;
    var files = 0;
    var links = 0;
    for (final m in widget.messages) {
      if (m.recalled) continue;
      if (m.senderId.isNotEmpty && m.senderId != widget.userId && !_isSelf) {
        continue;
      }
      if (_isSelf && !m.outgoing && m.senderId != widget.userId) continue;
      switch (m.media?.kind) {
        case ChatAttachmentKind.image:
          photos++;
        case ChatAttachmentKind.video:
          videos++;
        case ChatAttachmentKind.file:
          files++;
        case ChatAttachmentKind.audio || null:
          break;
      }
      final raw = m.markdown ?? m.text;
      if (raw.contains('http://') || raw.contains('https://')) {
        links += _profileLinkPattern.allMatches(raw).length;
      }
    }
    return (photos: photos, videos: videos, files: files, links: links);
  }

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final s = widget.strings;
    final dark = p.brightness == Brightness.dark;
    final size = MediaQuery.sizeOf(context);
    final width = math.min(392.0, math.max(304.0, size.width - 40));
    final maxHeight = math.min(660.0, math.max(380.0, size.height - 56));
    final remark = _user?['remarkInfo'] as Map<String, dynamic>?;
    final phone = (remark?['phone'] as String?)?.trim() ?? '';
    final extraRemark = (remark?['extraRemark'] as String?)?.trim() ?? '';
    final isVip = _user?['isVip'] == true;
    final counts = _countMedia();
    final hasCounts =
        counts.photos > 0 ||
        counts.videos > 0 ||
        counts.files > 0 ||
        counts.links > 0;
    final sectionGap = ColoredBox(
      color: dark ? const Color(0xff101921) : p.groupedSurface,
      child: const SizedBox(height: 8, width: double.infinity),
    );
    final cardBtnColor = dark ? const Color(0xff1f2c3a) : p.groupedSurface;
    final resolvedAvatar = _avatarUrl.isEmpty
        ? null
        : Uri.tryParse(TgAvatar.resolveUrl(_avatarUrl));

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.pop(context),
      },
      child: Focus(
        autofocus: true,
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: dark
                    ? const Color(0x28ffffff)
                    : const Color(0x14000000),
                width: 0.75,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x55000000),
                  blurRadius: 28,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: width,
                  maxHeight: maxHeight,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Stack(
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 22, 20, 16),
                            child: Column(
                              children: [
                                GestureDetector(
                                  onTap: resolvedAvatar == null
                                      ? null
                                      : () => openChatMedia(
                                          context,
                                          s,
                                          (
                                            kind: ChatAttachmentKind.image,
                                            uri: resolvedAvatar,
                                            name: _displayName,
                                            seconds: 0,
                                            bytes: 0,
                                            aspect: 1.0,
                                          ),
                                        ),
                                  child: TgAvatar(
                                    id: widget.userId,
                                    name: _displayName,
                                    url: _avatarUrl,
                                    size: 86,
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Text(
                                  _displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: tgDesktopText(
                                    18,
                                    p.primaryText,
                                    semibold: true,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  isVip ? 'VIP' : widget.userId,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: tgDesktopText(13, p.accentText),
                                ),
                                const SizedBox(height: 16),
                                Row(
                                  children: [
                                    Expanded(
                                      child: _ActionTile(
                                        background: cardBtnColor,
                                        icon: 'msg_viewchats',
                                        label: s('profileMessage'),
                                        color: p.primaryText,
                                        onTap: () {
                                          Navigator.pop(context);
                                          widget.onOpenChat?.call(_asPeer());
                                        },
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Builder(
                                        builder: (btnCtx) => _ActionTile(
                                          background: cardBtnColor,
                                          icon: 'ic_ab_other',
                                          label: s('profileMore'),
                                          color: p.primaryText,
                                          onTap: () => _openMoreMenu(btnCtx),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          PositionedDirectional(
                            top: 8,
                            end: 8,
                            child: SizedBox.square(
                              dimension: 36,
                              child: TgButton(
                                label: s('close'),
                                radius: 18,
                                padding: EdgeInsets.zero,
                                onPressed: () => Navigator.pop(context),
                                child: Center(
                                  child: TgIcon(
                                    'miniplayer_close',
                                    size: 20,
                                    color: p.secondaryText,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                      sectionGap,
                      if (phone.isNotEmpty)
                        _InfoFieldRow(
                          value: phone,
                          label: s('profilePhone'),
                          onTap: () => _copy(phone),
                        ),
                      _InfoFieldRow(
                        value: widget.userId,
                        valueColor: p.accentText,
                        label: s('accountId'),
                        trailingIcon: 'msg_qrcode',
                        trailingLabel: s('showQrCode'),
                        onTap: () => _copy(widget.userId),
                        onTrailingTap: () => showSenderQrDialog(
                          context,
                          client: widget.client,
                          strings: s,
                          userId: widget.userId,
                          displayName: _displayName,
                          avatarUrl: _avatarUrl,
                        ),
                      ),
                      if (extraRemark.isNotEmpty)
                        _InfoFieldRow(
                          value: extraRemark,
                          label: s('profileRemark'),
                          onTap: () => _copy(extraRemark),
                        ),
                      if (hasCounts) ...[
                        sectionGap,
                        if (counts.photos > 0)
                          _CounterRow(
                            icon: 'msg_gallery',
                            label: s('profilePhotosCount').replaceFirst(
                              '{count}',
                              '${counts.photos}',
                            ),
                            onTap: _openFullInfo,
                          ),
                        if (counts.videos > 0)
                          _CounterRow(
                            icon: 'msg_video',
                            label: s('profileVideosCount').replaceFirst(
                              '{count}',
                              '${counts.videos}',
                            ),
                            onTap: _openFullInfo,
                          ),
                        if (counts.files > 0)
                          _CounterRow(
                            icon: 'msg_input_attach2',
                            label: s('profileFilesCount').replaceFirst(
                              '{count}',
                              '${counts.files}',
                            ),
                            onTap: _openFullInfo,
                          ),
                        if (counts.links > 0)
                          _CounterRow(
                            customIcon: _TelegramLinkIcon(
                              size: 20,
                              color: p.secondaryText,
                            ),
                            label: s('profileLinksCount').replaceFirst(
                              '{count}',
                              '${counts.links}',
                            ),
                            onTap: _openFullInfo,
                          ),
                      ],
                      sectionGap,
                      _CounterRow(
                        icon: 'msg_share',
                        label: s('shareContactInfo'),
                        onTap: () => _shareContact(),
                      ),
                      const SizedBox(height: 6),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.background,
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final Color background;
  final String icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(10),
    ),
    child: TgButton(
      label: label,
      radius: 10,
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
      onPressed: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TgIcon(icon, size: 22, color: color),
          const SizedBox(height: 4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tgDesktopText(12.5, color, semibold: true),
          ),
        ],
      ),
    ),
  );
}

class _InfoFieldRow extends StatelessWidget {
  const _InfoFieldRow({
    required this.value,
    required this.label,
    required this.onTap,
    this.valueColor,
    this.trailingIcon,
    this.trailingLabel,
    this.onTrailingTap,
  });

  final String value;
  final String label;
  final Color? valueColor;
  final String? trailingIcon;
  final String? trailingLabel;
  final VoidCallback onTap;
  final VoidCallback? onTrailingTap;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    return TgButton(
      label: '$label $value',
      radius: 0,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      onPressed: onTap,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  value,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: tgDesktopText(14, valueColor ?? p.primaryText),
                ),
                const SizedBox(height: 2),
                Text(label, style: tgDesktopText(12, p.secondaryText)),
              ],
            ),
          ),
          if (trailingIcon != null)
            SizedBox.square(
              dimension: 36,
              child: TgButton(
                label: trailingLabel ?? label,
                radius: 18,
                padding: EdgeInsets.zero,
                onPressed: onTrailingTap ?? onTap,
                child: Center(
                  child: TgIcon(trailingIcon!, size: 20, color: p.accentText),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CounterRow extends StatelessWidget {
  const _CounterRow({
    this.icon,
    this.customIcon,
    required this.label,
    required this.onTap,
  });

  final String? icon;
  final Widget? customIcon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    return TgButton(
      label: label,
      radius: 0,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 11),
      onPressed: onTap,
      child: Row(
        children: [
          SizedBox.square(
            dimension: 20,
            child: Center(
              child:
                  customIcon ??
                  TgIcon(icon!, size: 20, color: p.secondaryText),
            ),
          ),
          const SizedBox(width: 18),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: tgDesktopText(14, p.primaryText),
            ),
          ),
        ],
      ),
    );
  }
}

/// 与 Telegram 20dp 列表图标视觉尺寸一致的链环链接图标，替代过小的 bot_link 角标。
class _TelegramLinkIcon extends StatelessWidget {
  const _TelegramLinkIcon({required this.size, required this.color});

  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _TelegramLinkPainter(color)),
  );
}

class _TelegramLinkPainter extends CustomPainter {
  const _TelegramLinkPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.75
      ..strokeCap = StrokeCap.round
      ..isAntiAlias = true;
    canvas.save();
    canvas.translate(size.width / 2, size.height / 2);
    canvas.rotate(-math.pi / 4);
    final w = size.width * 0.44;
    final h = size.height * 0.34;
    final r = Radius.circular(h / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(-w - 1.2, -h / 2, w + 1.8, h), r),
      stroke,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(-0.6, -h / 2, w + 1.8, h), r),
      stroke,
    );
    canvas.drawLine(
      Offset(-w * 0.28, 0),
      Offset(w * 0.28, 0),
      stroke,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TelegramLinkPainter oldDelegate) =>
      oldDelegate.color != color;
}
