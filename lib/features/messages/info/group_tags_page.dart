import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/bar.dart';
import '../../../ui/button.dart';
import '../../../ui/controls/detail_row.dart';
import '../../../ui/controls/field.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/load_state.dart';
import '../../../ui/theme/theme.dart';
import '../../profile/subpage.dart';
import '../../../ui/toast.dart';

/// 群标签管理页：查看群内所有标签，群主与管理员可新建、编辑和删除标签。
class GroupTagsManagePage extends StatefulWidget {
  const GroupTagsManagePage({
    required this.client,
    required this.groupId,
    required this.strings,
    this.canManage = false,
    super.key,
  });

  final CoreClient client;
  final String groupId;
  final Strings strings;
  final bool canManage;

  @override
  State<GroupTagsManagePage> createState() => _GroupTagsManagePageState();
}

class _GroupTagsManagePageState extends State<GroupTagsManagePage> {
  static const _swatches = [
    '#2196F3',
    '#E91E63',
    '#4CAF50',
    '#FF9800',
    '#9C27B0',
    '#00BCD4',
    '#F44336',
    '#607D8B',
  ];

  List<Map<String, dynamic>> _tags = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.client.request('getGroupTags', {
        'groupId': widget.groupId,
      });
      if (!mounted) return;
      setState(() {
        _tags = (res['list'] as List? ?? const []).cast<Map<String, dynamic>>();
      });
    } on ClientError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Color _parseColor(String? hex) {
    if (hex == null) return Tg.blue;
    final clean = hex.replaceFirst('#', '');
    final parsed = int.tryParse(clean, radix: 16);
    if (parsed == null) return Tg.blue;
    return Color(clean.length == 6 ? 0xff000000 | parsed : parsed);
  }

  Future<void> _openEditor([Map<String, dynamic>? existing]) async {
    final s = widget.strings;
    final nameCtrl = TextEditingController(
      text: (existing?['tag'] as String?) ?? '',
    );
    final descCtrl = TextEditingController(
      text: (existing?['desc'] as String?) ?? '',
    );
    var colorHex = (existing?['color'] as String?) ?? _swatches.first;
    final saved = await showTgPanel<bool>(
      context,
      (panel) => StatefulBuilder(
        builder: (context, setModal) {
          final palette = TgTheme.of(context);
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s(existing == null ? 'createGroupTag' : 'editGroupTag'),
                style: Tg.text(
                  18,
                  color: palette.panel.ink,
                  weight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 12),
              TgField(controller: nameCtrl, label: s('tagName')),
              const SizedBox(height: 10),
              TgField(controller: descCtrl, label: s('tagDesc')),
              const SizedBox(height: 12),
              Text(
                s('tagColor'),
                style: Tg.text(13, color: palette.secondaryText),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  for (final hex in _swatches)
                    GestureDetector(
                      onTap: () => setModal(() => colorHex = hex),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: _parseColor(hex),
                          shape: BoxShape.circle,
                          border: colorHex.toUpperCase() == hex
                              ? Border.all(
                                  color: palette.primaryText,
                                  width: 2.5,
                                )
                              : null,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TgTextButton(
                    s('cancel'),
                    onPressed: () => Navigator.pop(panel, false),
                  ),
                  TgTextButton(
                    s('confirm'),
                    onPressed: () {
                      if (nameCtrl.text.trim().isNotEmpty) {
                        Navigator.pop(panel, true);
                      }
                    },
                  ),
                ],
              ),
            ],
          );
        },
      ),
      label: s(existing == null ? 'createGroupTag' : 'editGroupTag'),
    );
    final name = nameCtrl.text.trim();
    final desc = descCtrl.text.trim();
    nameCtrl.dispose();
    descCtrl.dispose();
    if (saved != true || name.isEmpty || !mounted) return;
    try {
      if (existing == null) {
        await widget.client.request('createGroupTag', {
          'groupId': widget.groupId,
          'tag': name,
          'desc': desc,
          'color': colorHex,
        });
      } else {
        await widget.client.request('editGroupTag', {
          'id': existing['id'],
          'groupId': widget.groupId,
          'tag': name,
          'desc': desc,
          'color': colorHex,
          'sort': existing['sort'] ?? 0,
        });
      }
      if (mounted) await _load();
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    }
  }

  Future<void> _delete(Map<String, dynamic> tag) async {
    final s = widget.strings;
    final name = (tag['tag'] as String?) ?? '';
    if (!await confirmTg(
          context,
          s,
          s('delete'),
          s('deleteTagConfirm').replaceFirst('{name}', name),
          action: 'delete',
        ) ||
        !mounted) {
      return;
    }
    try {
      await widget.client.request('deleteGroupTag', {'id': tag['id']});
      if (mounted) await _load();
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    return ProfileSubpage(
      title: s('manageGroupTags'),
      strings: s,
      actions: [
        if (widget.canManage)
          TgBarButton(
            'poll_add_plus',
            label: s('createGroupTag'),
            onTap: () => _openEditor(),
          ),
      ],
      body: LoadState(
        strings: s,
        loading: _loading,
        error: _error,
        emptyLabel: 'noGroupTags',
        isEmpty: _tags.isEmpty,
        onRetry: _load,
        child: ListView.builder(
          padding: const EdgeInsets.only(top: 8, bottom: 16),
          itemCount: _tags.length,
          itemBuilder: (context, index) {
            final tag = _tags[index];
            final name = (tag['tag'] as String?) ?? '';
            final desc = (tag['desc'] as String?) ?? '';
            final color = _parseColor(tag['color'] as String?);
            return TgDetailRow(
              title: name,
              subtitle: desc.isEmpty ? null : desc,
              leading: Container(
                width: 14,
                height: 14,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              onTap: widget.canManage ? () => _openEditor(tag) : null,
              trailing: widget.canManage
                  ? TgBarButton(
                      'msg_delete',
                      label: s('delete'),
                      iconColor: palette.errorText,
                      onTap: () => _delete(tag),
                    )
                  : null,
              divider: index + 1 < _tags.length,
            );
          },
        ),
      ),
    );
  }
}
