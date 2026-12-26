import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import '../../../ui/controls/editable_text.dart';

import '../../../app/controller.dart';
import '../../../l10n/strings.dart';
import '../../../ui/bar.dart';
import '../../../ui/theme/theme.dart';
import '../../profile/subpage.dart';
import '../controller.dart';
import '../models.dart';
import 'picker.dart';
import 'rows.dart';
import 'store.dart';

/// 编辑时使用独立草稿，返回或关闭窗口不会修改当前规则。
class FolderEditor extends StatefulWidget {
  const FolderEditor({
    required this.app,
    required this.home,
    required this.strings,
    this.folder,
    super.key,
  });
  final AppController app;
  final HomeController home;
  final Strings strings;
  final ChatFolder? folder;

  @override
  State<FolderEditor> createState() => _FolderEditorState();
}

class _FolderEditorState extends State<FolderEditor> {
  late final _name = TextEditingController(text: widget.folder?.title);
  final _focus = FocusNode();
  late final _types = widget.folder?.types.toSet() ?? <FolderChatType>{};
  late Set<String> _included = widget.folder?.included.toSet() ?? {};
  late Set<String> _excluded = widget.folder?.excluded.toSet() ?? {};
  late bool _hideMuted = widget.folder?.hideMuted ?? false;
  late bool _hideRead = widget.folder?.hideRead ?? false;
  bool get _canSave =>
      _name.text.trim().isNotEmpty &&
      (_types.isNotEmpty || _included.isNotEmpty);

  @override
  void dispose() {
    _name.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _done() {
    if (!_canSave) return;
    Navigator.pop(
      context,
      ChatFolder(
        id:
            widget.folder?.id ??
            DateTime.now().microsecondsSinceEpoch.toString(),
        title: _name.text.trim(),
        types: _types,
        included: _included,
        excluded: _excluded,
        hideMuted: _hideMuted,
        hideRead: _hideRead,
      ),
    );
  }

  Future<void> _pick(bool include) async {
    final home = widget.home;
    final items = <String, Peer>{
      for (final row in home.conversations.value) row.peer.key: row.peer,
      for (final group in home.contacts.value)
        for (final peer in group.peers) peer.key: peer,
    };
    final picked = await openProfilePage<Set<String>>(
      context,
      widget.app,
      (_) => FolderPeerPicker(
        strings: widget.strings,
        title: widget.strings(include ? 'folderAdd' : 'folderRemove'),
        peers: items.values.toList(growable: false),
        keys: include ? _included : _excluded,
      ),
    );
    if (!mounted || picked == null) return;
    setState(() {
      if (include) {
        _included = picked;
        _excluded.removeAll(picked);
      } else {
        _excluded = picked;
        _included.removeAll(picked);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final p = TgTheme.of(context);
    return ProfileSubpage(
      title: s(widget.folder == null ? 'folderCreate' : 'folderEdit'),
      strings: s,
      actions: [
        IgnorePointer(
          ignoring: !_canSave,
          child: ExcludeSemantics(
            excluding: !_canSave,
            child: TgBarButton(
              'ic_ab_done',
              label: s('folderDone'),
              onTap: _done,
              iconColor: p.bar.icon.withValues(alpha: _canSave ? 1 : .35),
            ),
          ),
        ),
      ],
      body: ListView(
        children: [
          FolderIntro('filter_new', s('folderEditInfo'), size: 100),
          FolderCaption(s('folderName')),
          ColoredBox(
            color: p.surface,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              child: TgEditableText(
                controller: _name,
                focusNode: _focus,
                style: Tg.text(16, color: p.primaryText),
                cursorColor: p.accentText,
                backgroundCursorColor: p.divider,
                selectAllOnFocus: false,
                inputFormatters: [
                  LengthLimitingTextInputFormatter(ChatFolder.titleLimit),
                ],
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _done(),
              ),
            ),
          ),
          FolderCaption(s('folderIncluded')),
          FolderOption(
            _summary(s('folderAdd'), _included),
            icon: 'msg_contact_add',
            accent: true,
            onTap: () => _pick(true),
          ),
          for (final type in FolderChatType.values)
            FolderOption(
              folderPeerType(s, type.peerType),
              checked: _types.contains(type),
              onTap: () => setState(() {
                if (!_types.remove(type)) _types.add(type);
              }),
            ),
          FolderCaption(s('folderExcluded')),
          FolderOption(
            _summary(s('folderRemove'), _excluded),
            icon: 'msg_chats_remove',
            accent: true,
            onTap: () => _pick(false),
          ),
          FolderOption(
            s('folderHideMuted'),
            checked: _hideMuted,
            onTap: () => setState(() => _hideMuted = !_hideMuted),
          ),
          FolderOption(
            s('folderHideRead'),
            checked: _hideRead,
            onTap: () => setState(() => _hideRead = !_hideRead),
          ),
        ],
      ),
    );
  }

  String _summary(String title, Set<String> keys) =>
      keys.isEmpty ? title : '$title (${keys.length})';
}
