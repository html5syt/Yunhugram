import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';
import '../../l10n/strings.dart';
import '../../ui/controls/action_row.dart';
import '../../ui/button.dart';
import '../../ui/desktop/desktop_action_row.dart';
import '../../ui/painting/desktop_contact_style.dart';
import '../../ui/platform.dart';
import '../../ui/controls/list_cell.dart';
import '../../ui/progress.dart';
import '../../ui/controls/section_row.dart';
import '../../ui/controls/floating_button.dart';
import '../../ui/theme/theme.dart';
import '../home/controller.dart';
import '../home/models.dart';
import '../home/navigation.dart';
import 'add_button.dart';
import 'desktop_controls.dart';
import 'invitations.dart';
import 'requests_page.dart';

typedef _Entry = ({ContactGroup? group, Peer? peer, InviteTarget? invite, bool requests});

/// 好友、加入的聊天和机器人可分别展开或收起。云湖不提供最近通话。
class ContactsView extends StatefulWidget {
  const ContactsView({
    required this.home,
    required this.strings,
    required this.sortName,
    required this.onOpen,
    required this.onInvite,
    this.bottomPadding = HomeNavigation.clearance,
    this.selected,
    this.onAdd,
    super.key,
  });
  final HomeController home;
  final Strings strings;
  final bool sortName;
  final ValueChanged<Peer> onOpen;
  final ValueChanged<InviteTarget> onInvite;
  final String? selected;
  final double bottomPadding;
  final VoidCallback? onAdd;
  @override
  State<ContactsView> createState() => _ContactsViewState();
}

class _ContactsViewState extends State<ContactsView>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  late bool _shownSort = widget.sortName;
  late final _fade = AnimationController(vsync: this, value: 1);

  @override
  void didUpdateWidget(ContactsView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.sortName != oldWidget.sortName) _changeSort();
  }

  /// 先淡出，待列表不可见时重排，然后淡入。
  Future<void> _changeSort() async {
    if (MediaQuery.disableAnimationsOf(context)) {
      _shownSort = widget.sortName;
      _scrollToStart();
      _fade.value = 1;
      return;
    }
    try {
      if (_shownSort != widget.sortName) {
        await _fade
            .animateTo(
              0,
              duration: const Duration(milliseconds: 120),
              curve: const Cubic(0, 0, .58, 1),
            )
            .orCancel;
        _scrollToStart();
        setState(() => _shownSort = widget.sortName);
      }
      await _fade
          .animateTo(
            1,
            duration: const Duration(milliseconds: 220),
            curve: const Cubic(.23, 1, .32, 1),
          )
          .orCancel;
    } on TickerCanceled {
      // 快速切换时，从当前透明度继续或反向。
    }
  }

  void _scrollToStart() {
    if (!tgIsDesktopLayout(context) && _scroll.hasClients) _scroll.jumpTo(0);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _fade.dispose();
    _addVisible.dispose();
    super.dispose();
  }

  final _addVisible = ValueNotifier(true);
  final _expanded = <int>{1, 2, 3};

  bool _onScroll(ScrollUpdateNotification event) {
    final delta = event.scrollDelta ?? 0;
    if (event.depth == 0 && event.metrics.axis == Axis.vertical) {
      final pixels = event.metrics.pixels;
      if (pixels <= 4) {
        _addVisible.value = true;
      } else if (delta > 0.5 && pixels > 0) {
        _addVisible.value = false;
      } else if (delta < -0.5 && pixels <= event.metrics.maxScrollExtent) {
        _addVisible.value = true;
      }
    }
    return false;
  }

  (List<ContactGroup>, bool)? _rowSource;
  late List<_Entry> _cachedRows;
  late Map<Key, int> _indices;
  void _toggle(int type) => setState(() {
    if (!_expanded.remove(type)) _expanded.add(type);
    _rowSource = null;
  });
  String _subtitle(Peer p) => p.type == 3
      ? widget.strings('bots')
      : p.permission == 100
      ? widget.strings('owner')
      : p.permission == 2
      ? widget.strings('admin')
      : '${widget.strings('cloudId')}: ${p.id}';
  Key _key(_Entry row) {
    if (row.requests) return const ValueKey('friend_requests');
    if (row.invite case final target?) return ValueKey(target);
    if (row.group case final group?) {
      return ValueKey('contact_group_${group.type}');
    }
    return ValueKey('peer_${row.peer!.key}');
  }

  /// 仅在联系人、顺序或折叠状态改变时重新排列列表。
  List<_Entry> _rows() {
    final source = (widget.home.contacts.value, _shownSort);
    if (_rowSource == source) return _cachedRows;
    final rows = <_Entry>[
      (group: null, peer: null, invite: null, requests: true),
      (group: null, peer: null, invite: InviteTarget.wechat, requests: false),
      (group: null, peer: null, invite: InviteTarget.qq, requests: false),
    ];
    for (final g in source.$1) {
      rows.add((group: g, peer: null, invite: null, requests: false));
      if (_expanded.contains(g.type)) {
        final peers = [...g.peers];
        if (_shownSort) {
          peers.sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          );
        }
        rows.addAll(peers.map((p) => (group: null, peer: p, invite: null, requests: false)));
      }
    }
    _rowSource = source;
    _indices = {for (var i = 0; i < rows.length; i++) _key(rows[i]): i};
    return _cachedRows = rows;
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final desktop = tgIsDesktopLayout(context)
        ? DesktopContactColors.resolve(palette.brightness)
        : null;
    return ColoredBox(
      color: palette.surface,
      child: _buildList(palette, desktop),
    );
  }

  Widget _buildList(
    TgPalette palette,
    DesktopContactColors? desktop,
  ) => AnimatedBuilder(
    animation: Listenable.merge([
      widget.home.contacts,
      widget.home.contactError,
      widget.home.contactLoading,
    ]),
    builder: (context, _) {
      final rows = _rows(), s = widget.strings;
      final indices = _indices;
      final desktopAdd = desktop == null ? null : widget.onAdd;
      return Stack(
        children: [
          Column(
            children: [
              if (widget.home.contactLoading.value)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      TgProgress(size: 16, color: palette.accentText),
                      const SizedBox(width: 8),
                      Text(
                        s('loading'),
                        style: Tg.text(14, color: palette.secondaryText),
                      ),
                    ],
                  ),
                ),
              if (widget.home.contactError.value != null)
                Padding(
                  padding: const EdgeInsets.only(left: 12),
                  child: Row(
                    children: [
                      Text('! ', style: Tg.text(15, color: palette.errorText)),
                      Expanded(
                        child: Text(
                          widget.home.contactError.value!,
                          style: Tg.text(14, color: palette.errorText),
                        ),
                      ),
                      TgTextButton(
                        s('retry'),
                        textColor: palette.accentText,
                        onPressed: () => widget.home.refresh(force: true),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: NotificationListener<ScrollUpdateNotification>(
                  onNotification: _onScroll,
                  child: FadeTransition(
                    opacity: _fade,
                    child: ListView.builder(
                      key: const PageStorageKey('contacts'),
                      controller: _scroll,
                      padding: EdgeInsets.only(
                        bottom:
                            (desktopAdd == null ? widget.bottomPadding : 0) +
                            (desktop == null && widget.onAdd != null ? 60 : 0),
                      ),
                      findChildIndexCallback: (key) => indices[key],
                      itemCount: rows.length,
                      itemBuilder: (context, i) {
                        final row = rows[i];
                        if (row.requests) {
                          void openRequests() => openFriendRequestsPage(
                            context: context,
                            client: widget.home.client,
                            strings: s,
                            onChanged: () => widget.home.refresh(force: true),
                          );
                          if (desktop != null) {
                            return TgDesktopActionRow(
                              key: _key(row),
                              title: s('friendRequests'),
                              onTap: openRequests,
                              icon: const AssetImage(
                                'assets/telegram/invite.png',
                              ),
                              iconColor: desktop.icon,
                              ink: desktop.title,
                              hover: desktop.hover,
                            );
                          }
                          return Padding(
                            key: _key(row),
                            padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
                            child: ClipRRect(
                              borderRadius: const BorderRadius.all(
                                Radius.circular(14),
                              ),
                              child: ColoredBox(
                                color: palette.groupedSurface,
                                child: TgColorIconRow(
                                  title: s('friendRequests'),
                                  glyph: const AssetBytesLoader(
                                    'assets/telegram/settings_invite.vec',
                                  ),
                                  badgeColors: const (
                                    Color(0xff34c759),
                                    Color(0xff28a745),
                                  ),
                                  onTap: openRequests,
                                ),
                              ),
                            ),
                          );
                        }
                        if (row.invite case final target?) {
                          final title = s(
                            target == InviteTarget.wechat
                                ? 'inviteWechat'
                                : 'inviteQQ',
                          );
                          void invite() => widget.onInvite(target);
                          if (desktop != null) {
                            return TgDesktopActionRow(
                              key: _key(row),
                              title: title,
                              onTap: invite,
                              icon: const AssetImage(
                                'assets/telegram/invite.png',
                              ),
                              iconColor: desktop.icon,
                              ink: desktop.title,
                              hover: desktop.hover,
                            );
                          }
                          final first = target == InviteTarget.wechat;
                          const corner = Radius.circular(14);
                          return Padding(
                            key: _key(row),
                            padding: EdgeInsets.fromLTRB(
                              10,
                              first ? 8 : 0,
                              10,
                              first ? 0 : 8,
                            ),
                            child: ClipRRect(
                              borderRadius: first
                                  ? const BorderRadius.vertical(top: corner)
                                  : const BorderRadius.vertical(bottom: corner),
                              child: ColoredBox(
                                color: palette.groupedSurface,
                                child: TgColorIconRow(
                                  title: title,
                                  glyph: const AssetBytesLoader(
                                    'assets/telegram/settings_invite.vec',
                                  ),
                                  badgeColors: (
                                    Color(0xff1ca5ed),
                                    Color(0xff1488e1),
                                  ),
                                  onTap: invite,
                                ),
                              ),
                            ),
                          );
                        }
                        if (row.group != null) {
                          final g = row.group!;
                          final section = TgSectionRow(
                            key: desktop != null ? _key(row) : null,
                            title: s(g.titleKey),
                            style: desktop != null
                                ? TgSectionStyle.desktopContacts
                                : TgSectionStyle.android,
                            trailing: widget.home.contactLoading.value
                                ? null
                                : '${g.peers.length}',
                            expanded: _expanded.contains(g.type),
                            onTap: () => _toggle(g.type),
                          );
                          if (desktop != null) return section;
                          final expanded =
                              _expanded.contains(g.type) && g.peers.isNotEmpty;
                          const corner = Radius.circular(14);
                          return Padding(
                            padding: EdgeInsets.fromLTRB(
                              10,
                              6,
                              10,
                              expanded ? 0 : 4,
                            ),
                            child: ClipRRect(
                              key: _key(row),
                              borderRadius: expanded
                                  ? const BorderRadius.vertical(top: corner)
                                  : const BorderRadius.all(corner),
                              child: section,
                            ),
                          );
                        }
                        final p = row.peer!;
                        final cell = TgListCell(
                          key: _key(row),
                          id: p.key,
                          title: p.title,
                          subtitle: _subtitle(p),
                          avatar: p.avatar,
                          contact: true,
                          selected: p.key == widget.selected,
                          onTap: () => widget.onOpen(p),
                        );
                        if (desktop != null) return cell;
                        final isLastInGroup =
                            i + 1 >= rows.length ||
                            rows[i + 1].peer == null;
                        return Padding(
                          padding: EdgeInsets.fromLTRB(
                            10,
                            0,
                            10,
                            isLastInGroup ? 4 : 0,
                          ),
                          child: ClipRRect(
                            borderRadius: isLastInGroup
                                ? const BorderRadius.vertical(
                                    bottom: Radius.circular(14),
                                  )
                                : BorderRadius.zero,
                            child: cell,
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
              if (desktopAdd != null)
                Padding(
                  padding: EdgeInsets.only(bottom: widget.bottomPadding),
                  child: DesktopContactAdd(
                    label: s('addContact'),
                    colors: desktop!,
                    onTap: desktopAdd,
                  ),
                ),
            ],
          ),
          if (desktop == null && widget.onAdd != null)
            PositionedDirectional(
              end: TgFloatingButton.endMargin,
              bottom: widget.bottomPadding + TgFloatingButton.bottomMargin,
              child: ValueListenableBuilder(
                valueListenable: _addVisible,
                child: ContactAddButton(
                  label: s('addContact'),
                  onPressed: widget.onAdd!,
                ),
                builder: (_, visible, button) =>
                    ContactAddMotion(visible: visible, child: button!),
              ),
            ),
        ],
      );
    },
  );
}
