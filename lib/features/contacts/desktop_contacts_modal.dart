import 'dart:math' as math;
import '../../ui/controls/editable_text.dart';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/button.dart';
import '../../ui/motion.dart';
import '../../ui/painting/desktop_contact_style.dart';
import '../../ui/painting/desktop_text.dart';
import '../../ui/progress.dart';
import '../../ui/theme/theme.dart';
import '../home/controller.dart';
import '../home/models.dart';
import 'requests_page.dart';

/// 参照 Telegram Desktop `ContactsBoxController` / `PeerListBox` 实现居中悬浮联系人窗口：
/// 顶部标题 + 排序切换按钮、常驻搜索栏、56px 标准联系人行，底部左侧“添加联系人”与右侧“关闭”。
Future<void> showDesktopContactsModal({
  required BuildContext context,
  required HomeController home,
  required Strings strings,
  required bool initialSortName,
  required ValueChanged<bool> onSortChanged,
  required ValueChanged<Peer> onOpen,
  required VoidCallback onAddContact,
}) {
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: strings('contacts'),
    barrierColor: const Color(0x66000000),
    transitionDuration: TgMotion.of(context, TgMotion.modal),
    pageBuilder: (dialogContext, _, _) => _DesktopContactsModalBody(
      home: home,
      strings: strings,
      initialSortName: initialSortName,
      onSortChanged: onSortChanged,
      onOpen: (peer) {
        Navigator.pop(dialogContext);
        onOpen(peer);
      },
      onAddContact: () {
        Navigator.pop(dialogContext);
        onAddContact();
      },
      onClose: () => Navigator.pop(dialogContext),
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
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curve),
          child: child,
        ),
      );
    },
  );
}

class _DesktopContactsModalBody extends StatefulWidget {
  const _DesktopContactsModalBody({
    required this.home,
    required this.strings,
    required this.initialSortName,
    required this.onSortChanged,
    required this.onOpen,
    required this.onAddContact,
    required this.onClose,
  });

  final HomeController home;
  final Strings strings;
  final bool initialSortName;
  final ValueChanged<bool> onSortChanged;
  final ValueChanged<Peer> onOpen;
  final VoidCallback onAddContact;
  final VoidCallback onClose;

  @override
  State<_DesktopContactsModalBody> createState() =>
      _DesktopContactsModalBodyState();
}

class _DesktopContactsModalBodyState extends State<_DesktopContactsModalBody> {
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  late bool _sortName = widget.initialSortName;
  String _query = '';
  int _pendingRequests = 0;

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(_onSearchChanged);
    _loadPendingCount();
  }

  Future<void> _loadPendingCount() async {
    try {
      final res = await widget.home.client.request('getFriendRequests');
      if (!mounted) return;
      setState(() => _pendingRequests = (res['pending'] as num?)?.toInt() ?? 0);
    } catch (_) {}
  }

  void _onSearchChanged() {
    final next = _searchCtrl.text.trim();
    if (next == _query) return;
    setState(() => _query = next);
  }

  void _toggleSort() {
    setState(() => _sortName = !_sortName);
    widget.onSortChanged(_sortName);
  }

  @override
  void dispose() {
    _searchCtrl.removeListener(_onSearchChanged);
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  String _subtitle(Peer p) {
    final s = widget.strings;
    if (p.type == 3) return s('bots');
    if (p.type == 2) {
      if (p.permission == 100) return s('owner');
      if (p.permission == 2) return s('admin');
      return s('groups');
    }
    return '${s('cloudId')} ${p.id}';
  }

  List<Peer> _collectPeers(List<ContactGroup> groups) {
    final q = _query.toLowerCase();
    final friends = <Peer>[];
    final others = <Peer>[];
    for (final g in groups) {
      for (final p in g.peers) {
        if (q.isNotEmpty &&
            !p.title.toLowerCase().contains(q) &&
            !p.id.toLowerCase().contains(q)) {
          continue;
        }
        if (g.type == 1) {
          friends.add(p);
        } else {
          others.add(p);
        }
      }
    }
    if (_sortName) {
      int cmp(Peer a, Peer b) =>
          a.title.toLowerCase().compareTo(b.title.toLowerCase());
      friends.sort(cmp);
      others.sort(cmp);
    }
    return [...friends, ...others];
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    final dark = palette.brightness == Brightness.dark;
    final contactColors = DesktopContactColors.resolve(palette.brightness);
    final size = MediaQuery.sizeOf(context);
    final width = math.min(384.0, math.max(320.0, size.width - 48));
    final height = math.min(580.0, math.max(380.0, size.height - 64));

    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): widget.onClose},
      child: Focus(
        autofocus: true,
        child: Center(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: dark
                    ? const Color(0x28ffffff)
                    : const Color(0x14000000),
                width: 0.75,
              ),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x45000000),
                  blurRadius: 28,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: SizedBox(
                width: width,
                height: height,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 顶部标题栏：左“联系人”，右排序图标按钮（对应 tdesktop 48×54 区域）
                    SizedBox(
                      height: 54,
                      child: Row(
                        children: [
                          const SizedBox(width: 22),
                          Expanded(
                            child: Text(
                              s('contacts'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: tgDesktopText(
                                18,
                                palette.primaryText,
                                semibold: true,
                              ),
                            ),
                          ),
                          SizedBox.square(
                            dimension: 42,
                            child: TgButton(
                              key: const ValueKey('desktop_contacts_sort'),
                              label: s(_sortName ? 'sortDefault' : 'sortName'),
                              radius: 21,
                              padding: EdgeInsets.zero,
                              onPressed: _toggleSort,
                              child: Center(
                                child: Image.asset(
                                  _sortName
                                      ? 'assets/telegram/contacts_online.png'
                                      : 'assets/telegram/contacts_alphabet.png',
                                  width: 20,
                                  height: 20,
                                  color: palette.secondaryText,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                        ],
                      ),
                    ),
                    // 常驻搜索栏
                    SizedBox(
                      height: 44,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        child: Row(
                          children: [
                            Image.asset(
                              'assets/telegram/info_search.png',
                              width: 18,
                              height: 18,
                              color: palette.secondaryText,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Stack(
                                alignment: AlignmentDirectional.centerStart,
                                children: [
                                  if (_query.isEmpty)
                                    IgnorePointer(
                                      child: Text(
                                        s('search'),
                                        style: tgDesktopText(
                                          14,
                                          palette.secondaryText,
                                        ),
                                      ),
                                    ),
                                  TgEditableText(
                                    key: const ValueKey(
                                      'desktop_contacts_search',
                                    ),
                                    controller: _searchCtrl,
                                    focusNode: _searchFocus,
                                    style: tgDesktopText(
                                      14,
                                      palette.primaryText,
                                    ),
                                    cursorColor: palette.accentText,
                                    backgroundCursorColor: palette.divider,
                                  ),
                                ],
                              ),
                            ),
                            if (_query.isNotEmpty)
                              SizedBox.square(
                                dimension: 30,
                                child: TgButton(
                                  label: s('clear'),
                                  radius: 15,
                                  padding: EdgeInsets.zero,
                                  onPressed: _searchCtrl.clear,
                                  child: Center(
                                    child: TgIcon(
                                      'miniplayer_close',
                                      size: 16,
                                      color: palette.secondaryText,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                    ColoredBox(
                      color: palette.divider,
                      child: const SizedBox(height: 0.5),
                    ),
                    // 申请与邀请入口（带待处理红点计数，点击打开申请列表）
                    if (_query.isEmpty)
                      GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () async {
                          await openFriendRequestsPage(
                            context: context,
                            client: widget.home.client,
                            strings: s,
                            onChanged: () {
                              widget.home.refresh(force: true);
                              _loadPendingCount();
                            },
                          );
                          if (mounted) _loadPendingCount();
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 11,
                          ),
                          child: Row(
                            children: [
                              TgIcon(
                                'msg_contact_add',
                                size: 20,
                                color: palette.accentText,
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  s('friendRequests'),
                                  style: tgDesktopText(
                                    14.5,
                                    palette.primaryText,
                                    semibold: true,
                                  ),
                                ),
                              ),
                              if (_pendingRequests > 0)
                                DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: palette.accentText,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    child: Text(
                                      '$_pendingRequests',
                                      style: tgDesktopText(
                                        12,
                                        palette.floating.ink,
                                        semibold: true,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    if (_query.isEmpty)
                      ColoredBox(
                        color: palette.divider,
                        child: const SizedBox(height: 0.5),
                      ),
                    // 联系人列表区（标准 56px 行高、42px 圆形头像）
                    Expanded(
                      child: ValueListenableBuilder<List<ContactGroup>>(
                        valueListenable: widget.home.contacts,
                        builder: (context, groups, _) {
                          final peers = _collectPeers(groups);
                          if (peers.isEmpty) {
                            return ValueListenableBuilder<bool>(
                              valueListenable: widget.home.contactLoading,
                              builder: (_, loading, _) => Center(
                                child: loading
                                    ? const TgProgress()
                                    : Text(
                                        s('emptyContacts'),
                                        style: tgDesktopText(
                                          14,
                                          palette.secondaryText,
                                        ),
                                      ),
                              ),
                            );
                          }
                          return ListView.builder(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            itemCount: peers.length,
                            itemExtent: 56,
                            itemBuilder: (_, index) {
                              final peer = peers[index];
                              return _DesktopContactPeerRow(
                                peer: peer,
                                subtitle: _subtitle(peer),
                                hoverColor: contactColors.hover,
                                onTap: () => widget.onOpen(peer),
                              );
                            },
                          );
                        },
                      ),
                    ),
                    // 底部操作栏：左“添加联系人”、右“关闭”
                    ColoredBox(
                      color: palette.divider,
                      child: const SizedBox(height: 0.5),
                    ),
                    SizedBox(
                      height: 52,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            TgTextButton(
                              s('addContact'),
                              onPressed: widget.onAddContact,
                            ),
                            TgTextButton(
                              s('close'),
                              onPressed: widget.onClose,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DesktopContactPeerRow extends StatefulWidget {
  const _DesktopContactPeerRow({
    required this.peer,
    required this.subtitle,
    required this.hoverColor,
    required this.onTap,
  });

  final Peer peer;
  final String subtitle;
  final Color hoverColor;
  final VoidCallback onTap;

  @override
  State<_DesktopContactPeerRow> createState() => _DesktopContactPeerRowState();
}

class _DesktopContactPeerRowState extends State<_DesktopContactPeerRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: ColoredBox(
          color: _hovered ? widget.hoverColor : const Color(0x00000000),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            child: Row(
              children: [
                TgAvatar(
                  id: widget.peer.id,
                  name: widget.peer.title,
                  url: widget.peer.avatar,
                  size: 42,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.peer.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tgDesktopText(
                          14.5,
                          palette.primaryText,
                          semibold: true,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tgDesktopText(13, palette.secondaryText),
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
