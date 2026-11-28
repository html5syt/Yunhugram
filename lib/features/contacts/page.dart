import 'package:flutter/widgets.dart';
import 'package:vector_graphics/vector_graphics.dart';
import '../../l10n/strings.dart';
import '../../ui/action_row.dart';
import '../../ui/button.dart';
import '../../ui/list_cell.dart';
import '../../ui/progress.dart';
import '../../ui/section_row.dart';
import '../../ui/floating_button.dart';
import '../../ui/theme.dart';
import '../home/controller.dart';
import '../home/models.dart';
import '../home/navigation.dart';
import 'add_button.dart';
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
  void _toggle(int type) => setState(() {
    if (!_expanded.remove(type)) _expanded.add(type);
  });
  String _subtitle(Peer p) => p.type == 3
      ? widget.strings('bots')
      : p.permission == 100
      ? widget.strings('owner')
      : p.permission == 2
      ? widget.strings('admin')
      : '${widget.strings('cloudId')}: ${p.id}';
  List<_Entry> _rows() {
    final rows = <_Entry>[
      (group: null, peer: null, invite: InviteTarget.wechat),
      (group: null, peer: null, invite: InviteTarget.qq),
    ];
    for (final g in widget.home.contacts.value) {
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
    return rows;
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    return ColoredBox(color: palette.surface, child: _buildList(palette));
  }

  Widget _buildList(TgPalette palette) => AnimatedBuilder(
    animation: Listenable.merge([
      widget.home.contacts,
      widget.home.contactError,
      widget.home.contactLoading,
    ]),
    builder: (context, _) {
      final rows = _rows(), s = widget.strings;
      Key rowKey(int i) {
        final row = rows[i];
        if (row.invite case final target?) return ValueKey(target);
        if (row.group case final group?) {
          return ValueKey('contact_group_${group.type}');
        }
        return ValueKey('peer_${row.peer!.key}');
      }

      final indices = {for (var i = 0; i < rows.length; i++) rowKey(i): i};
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
                  padding: EdgeInsets.only(bottom: widget.bottomPadding),
                  findChildIndexCallback: (key) => indices[key],
                  itemCount: rows.length,
                  itemBuilder: (context, i) {
                    final row = rows[i];
                    if (row.invite != null) {
                      return TgColorIconRow(
                        key: rowKey(i),
                        title: s(
                          row.invite == InviteTarget.wechat
                              ? 'inviteWechat'
                              : 'inviteQQ',
                        ),
                        glyph: const AssetBytesLoader(
                          'assets/telegram/settings_invite.vec',
                        ),
                        badgeColors: (Color(0xff1ca5ed), Color(0xff1488e1)),
                        onTap: () => widget.onInvite(row.invite!),
                      );
                    }
                    if (row.group != null) {
                      final g = row.group!;
                      return TgSectionRow(
                        key: rowKey(i),
                        title: s(g.titleKey),
                        trailing: widget.home.contactLoading.value
                            ? null
                            : '${g.peers.length}',
                        expanded: _expanded.contains(g.type),
                        onTap: () => _toggle(g.type),
                      );
                    }
                    final p = row.peer!;
                    return TgListCell(
                      key: rowKey(i),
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
            ],
          ),
          if (widget.onAdd case final onAdd?)
            PositionedDirectional(
              end: TgFloatingButton.endMargin,
              bottom: widget.bottomPadding + TgFloatingButton.bottomMargin,
              child: ContactAddButton(label: s('addContact'), onPressed: onAdd),
            ),
        ],
      );
    },
  );
}
