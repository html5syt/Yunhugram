import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/bar.dart';
import '../../../ui/controls/search_field.dart';
import '../../../ui/theme/theme.dart';
import '../../profile/subpage.dart';
import '../models.dart';
import 'rows.dart';

/// 批量选择例外会话；隐藏或离线的对象按原键保留。
class FolderPeerPicker extends StatefulWidget {
  const FolderPeerPicker({
    required this.strings,
    required this.title,
    required this.peers,
    required this.keys,
    super.key,
  });
  final Strings strings;
  final String title;
  final Set<String> keys;
  final List<Peer> peers;

  @override
  State<FolderPeerPicker> createState() => _FolderPeerPickerState();
}

class _FolderPeerPickerState extends State<FolderPeerPicker> {
  late final _picked = widget.keys.toSet();
  final _search = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _search.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final query = _search.text.trim().toLowerCase();
    final rows = query.isEmpty
        ? widget.peers
        : widget.peers
              .where(
                (peer) =>
                    peer.title.toLowerCase().contains(query) ||
                    peer.id.contains(query),
              )
              .toList(growable: false);
    return ProfileSubpage(
      title: widget.title,
      strings: s,
      actions: [
        TgBarButton(
          'ic_ab_done',
          label: s('folderDone'),
          onTap: () => Navigator.pop(context, _picked),
        ),
      ],
      body: Column(
        children: [
          ColoredBox(
            color: TgTheme.of(context).surface,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: TgSearchField(
                controller: _search,
                focusNode: _focus,
                label: s('search'),
                closeLabel: s('close'),
                active: true,
                onOpen: _focus.requestFocus,
                onClose: () {
                  _search.clear();
                  setState(() {});
                },
                onChanged: (_) => setState(() {}),
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: rows.length,
              itemExtent: 50,
              itemBuilder: (context, i) {
                final peer = rows[i];
                return FolderOption(
                  peer.title,
                  peer: peer,
                  checked: _picked.contains(peer.key),
                  onTap: () => setState(() {
                    if (!_picked.remove(peer.key)) _picked.add(peer.key);
                  }),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
