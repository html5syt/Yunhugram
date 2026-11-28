import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';
import '../../l10n/strings.dart';
import '../../ui/action_row.dart';
import '../../ui/button.dart';
import '../../ui/desktop_action_row.dart';
import '../../ui/painting/desktop_contact_style.dart';
import '../../ui/platform.dart';
import '../../ui/list_cell.dart';
import '../../ui/progress.dart';
import '../../ui/section_row.dart';
import '../../ui/floating_button.dart';
import '../../ui/theme.dart';
import '../home/controller.dart';
import '../home/models.dart';
import '../home/navigation.dart';
import 'add_button.dart';
import 'desktop_controls.dart';
import 'invitations.dart';

typedef _Entry = ({ContactGroup? group, Peer? peer, InviteTarget? invite});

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

class _ContactsViewState extends State<ContactsView> {
  final _expanded = <int>{1, 2, 3};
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
    if (row.invite case final target?) return ValueKey(target);
    if (row.group case final group?) {
      return ValueKey('contact_group_${group.type}');
    }
    return ValueKey('peer_${row.peer!.key}');
  }

  /// 仅在联系人、顺序或折叠状态改变时重新排列列表。
  List<_Entry> _rows() {
    final source = (widget.home.contacts.value, widget.sortName);
    if (_rowSource == source) return _cachedRows;
    final rows = <_Entry>[
      (group: null, peer: null, invite: InviteTarget.wechat),
      (group: null, peer: null, invite: InviteTarget.qq),
    ];
    for (final g in source.$1) {
      rows.add((group: g, peer: null, invite: null));
      if (_expanded.contains(g.type)) {
        final peers = [...g.peers];
        if (widget.sortName) {
          peers.sort(
            (a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
          );
        }
        rows.addAll(peers.map((p) => (group: null, peer: p, invite: null)));
      }
    }
    _rowSource = source;
    _indices = {for (var i = 0; i < rows.length; i++) _key(rows[i]): i};
    return _cachedRows = rows;
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final desktop = tgUsesDesktopUi
        ? DesktopContactColors.resolve(palette.brightness)
        : null;
    return ColoredBox(
      color: desktop?.surface ?? palette.surface,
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
      final desktopAdd = desktop == null ? null : widget.onAdd;
      final indices = _indices;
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
                child: ListView.builder(
                  key: const PageStorageKey('contacts'),
                  padding: EdgeInsets.only(
                    bottom: desktopAdd == null ? widget.bottomPadding : 0,
                  ),
                  findChildIndexCallback: (key) => indices[key],
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final row = rows[i];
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
                          icon: const AssetImage('assets/telegram/invite.png'),
                          iconColor: desktop.icon,
                          ink: desktop.title,
                          hover: desktop.hover,
                        );
                      }
                      return TgColorIconRow(
                        key: _key(row),
                        title: title,
                        glyph: const AssetBytesLoader(
                          'assets/telegram/settings_invite.vec',
                        ),
                        badgeColors: (Color(0xff1ca5ed), Color(0xff1488e1)),
                        onTap: invite,
                      );
                    }
                    if (row.group != null) {
                      final g = row.group!;
                      return TgSectionRow(
                        key: _key(row),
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
                    }
                    final p = row.peer!;
                    return TgListCell(
                      key: _key(row),
                      id: p.key,
                      title: p.title,
                      subtitle: _subtitle(p),
                      avatar: p.avatar,
                      contact: true,
                      selected: p.key == widget.selected,
                      onTap: () => widget.onOpen(p),
                    );
                  },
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
              child: ContactAddButton(
                label: s('addContact'),
                onPressed: widget.onAdd!,
              ),
            ),
        ],
      );
    },
  );
}
