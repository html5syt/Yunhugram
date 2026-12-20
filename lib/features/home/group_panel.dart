import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/controls/detail_row.dart';
import '../../ui/controls/field.dart';
import '../../ui/controls/switch_mark.dart';
import '../../ui/dialogs.dart';
import '../../ui/progress.dart';
import '../../ui/theme/theme.dart';

/// 新建群聊弹层（参照 Telegram 新建群组设计）：支持自定义群头像上传、群名称、群简介、分类与入群基础选项。
class CreateGroupPanel extends StatefulWidget {
  const CreateGroupPanel({
    required this.client,
    required this.strings,
    super.key,
  });

  final CoreClient client;
  final Strings strings;

  @override
  State<CreateGroupPanel> createState() => _CreateGroupPanelState();
}

class _CreateGroupPanelState extends State<CreateGroupPanel> {
  final _name = TextEditingController();
  final _intro = TextEditingController();
  String? _avatarPath;
  int _categoryId = 0;
  String _categoryName = '';
  bool _privateGroup = false;
  bool _directJoin = true;
  bool _historyVisible = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _intro.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    if (_busy) return;
    final picked = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(
          label: 'images',
          extensions: ['png', 'jpg', 'jpeg', 'webp', 'gif'],
        ),
      ],
    );
    final path = picked?.path;
    if (path != null && path.isNotEmpty && mounted) {
      setState(() {
        _avatarPath = path;
        _error = null;
      });
    }
  }

  Future<void> _pickCategory() async {
    if (_busy) return;
    final s = widget.strings;
    setState(() => _busy = true);
    List<({int id, String name})> items = const [];
    try {
      final res = await widget.client.request('getGroupCategories');
      final raw =
          (res['category'] ?? res['categories'] ?? res['list']) as List? ??
          const [];
      final collected = <({int id, String name})>[];
      void collect(List list) {
        for (final entry in list) {
          if (entry is! Map) continue;
          final id = (entry['id'] as num?)?.toInt() ?? 0;
          final name = (entry['name'] as String?) ?? '';
          if (id > 0 && name.isNotEmpty) {
            collected.add((id: id, name: name));
          }
          final children =
              entry['subItems'] ?? entry['children'] ?? entry['child'];
          if (children is List) collect(children);
        }
      }
      collect(raw);
      items = collected;
    } on ClientError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted || items.isEmpty) return;
    final picked = await showTgPanel<({int id, String name})>(
      context,
      (panel) => ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 340),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s('groupCategory'),
                style: Tg.text(
                  18,
                  color: TgTheme.of(panel).panel.ink,
                  weight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              for (final item in items)
                TgDetailRow(
                  title: item.name,
                  accent: item.id == _categoryId,
                  onTap: () => Navigator.pop(panel, item),
                ),
            ],
          ),
        ),
      ),
      label: s('groupCategory'),
    );
    if (picked != null && mounted) {
      setState(() {
        _categoryId = picked.id;
        _categoryName = picked.name;
      });
    }
  }

  Future<void> _submit() async {
    final name = _name.text.trim();
    if (_busy || name.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final res = await widget.client.request('createGroup', {
        'name': name,
        'introduction': _intro.text.trim(),
        if (_avatarPath != null && _avatarPath!.isNotEmpty)
          'avatarPath': _avatarPath,
      });
      final groupId = (res['groupId'] as String?) ?? '';
      // 若用户同时指定了分类或隐私/审核开关，建群成功后立刻应用一次群资料更新。
      if (groupId.isNotEmpty &&
          (_categoryId > 0 ||
              _privateGroup ||
              !_directJoin ||
              !_historyVisible)) {
        try {
          await widget.client.request('editGroupSettings', {
            'chatId': groupId,
            'changes': {
              'private': _privateGroup,
              'directJoin': _directJoin,
              'historyMsg': _historyVisible,
              if (_categoryId > 0) ...{
                'categoryId': _categoryId,
                'categoryName': _categoryName,
              },
            },
          });
        } catch (_) {
          // 建群已成功，附加配置失败不阻断返回。
        }
      }
      if (mounted) Navigator.pop(context, groupId);
    } on ClientError catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 520),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              s('createGroup'),
              style: Tg.text(
                20,
                color: palette.panel.ink,
                weight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                TgButton(
                  label: s('groupAvatar'),
                  radius: 30,
                  padding: EdgeInsets.zero,
                  onPressed: _busy ? null : _pickAvatar,
                  child: ClipOval(
                    child: SizedBox.square(
                      dimension: 60,
                      child: _avatarPath != null
                          ? Image.file(
                              File(_avatarPath!),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => _cameraCircle(palette),
                            )
                          : _cameraCircle(palette),
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: TgField(
                    controller: _name,
                    label: s('groupName'),
                    enabled: !_busy,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TgField(
              controller: _intro,
              label: s('groupDescription'),
              maxLines: 3,
              enabled: !_busy,
            ),
            const SizedBox(height: 8),
            TgDetailRow(
              title: s('groupCategory'),
              subtitle: _categoryName.isEmpty ? null : _categoryName,
              leading: TgIcon('msg_groups', color: palette.secondaryText),
              divider: true,
              onTap: _busy ? null : _pickCategory,
            ),
            TgDetailRow(
              title: s('privateGroup'),
              toggled: _privateGroup,
              trailing: TgSwitchMark(checked: _privateGroup),
              divider: true,
              onTap: _busy
                  ? null
                  : () => setState(() => _privateGroup = !_privateGroup),
            ),
            TgDetailRow(
              title: s('directJoin'),
              toggled: _directJoin,
              trailing: TgSwitchMark(checked: _directJoin),
              divider: true,
              onTap: _busy
                  ? null
                  : () => setState(() => _directJoin = !_directJoin),
            ),
            TgDetailRow(
              title: s('groupHistoryVisible'),
              toggled: _historyVisible,
              trailing: TgSwitchMark(checked: _historyVisible),
              onTap: _busy
                  ? null
                  : () => setState(() => _historyVisible = !_historyVisible),
            ),
            if (_error case final error?) ...[
              const SizedBox(height: 10),
              Text(error, style: Tg.text(13, color: palette.errorText)),
            ],
            const SizedBox(height: 14),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (_busy)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14),
                    child: TgProgress(),
                  ),
                TgTextButton(
                  s('cancel'),
                  onPressed: _busy ? null : () => Navigator.pop(context),
                ),
                TgTextButton(
                  s('create'),
                  onPressed: _busy ? null : _submit,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _cameraCircle(TgPalette palette) => DecoratedBox(
    decoration: BoxDecoration(
      color: palette.accentText.withValues(alpha: 0.16),
      shape: BoxShape.circle,
    ),
    child: Center(
      child: TgIcon('msg_gallery', size: 26, color: palette.accentText),
    ),
  );
}
