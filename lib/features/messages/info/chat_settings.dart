import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/avatar.dart';
import '../../../ui/bar.dart';
import '../../../ui/controls/detail_row.dart';
import '../../../ui/button.dart';
import '../../../ui/controls/field.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/desktop/desktop_box.dart';
import '../../../ui/progress.dart';
import '../../../ui/controls/switch_mark.dart';
import '../../../ui/theme/theme.dart';
import '../../profile/subpage.dart';
import '../../contacts/requests_page.dart';
import 'group_permissions.dart';
import '../../../ui/toast.dart';

/// 资料编辑只发送有改动的字段，保存失败时保留输入。
Future<bool?> openChatSettings(
  BuildContext context,
  CoreClient client,
  String id,
  Strings strings,
  Map<String, dynamic> data,
  ChatSettingsKind kind, {
  VoidCallback? onDismissed,
}) => pushTgAdaptivePage<bool>(
  context,
  (_) => _ChatSettingsPage(
    client: client,
    id: id,
    strings: strings,
    data: data,
    kind: kind,
    onDismissed: onDismissed,
  ),
);

enum ChatSettingsKind {
  group('groupSettings', 'editGroupSettings'),
  nickname('myGroupNickname', 'editGroupNickname'),
  remark('editChatRemark', 'editChatRemark');

  const ChatSettingsKind(this.title, this.command);
  final String title, command;
}

class _ChatSettingsPage extends StatefulWidget {
  const _ChatSettingsPage({
    required this.client,
    required this.id,
    required this.strings,
    required this.data,
    required this.kind,
    this.onDismissed,
  });

  final CoreClient client;
  final String id;
  final Strings strings;
  final Map<String, dynamic> data;
  final ChatSettingsKind kind;
  final VoidCallback? onDismissed;

  @override
  State<_ChatSettingsPage> createState() => _ChatSettingsPageState();
}

class _ChatSettingsPageState extends State<_ChatSettingsPage> {
  static const _groupFlags = {
    'private': 'privateGroup',
    'directJoin': 'directJoin',
    'historyMsg': 'groupHistoryVisible',
    'hideGroupMembers': 'hideGroupMembers',
  };
  late final _textLabels = switch (widget.kind) {
    ChatSettingsKind.group => {
      'name': 'groupName',
      'introduction': 'groupDescription',
    },
    ChatSettingsKind.nickname => {'nickname': 'myGroupNickname'},
    ChatSettingsKind.remark => {
      'name': 'chatRemarkName',
      'phone': 'chatRemarkPhone',
    },
  };
  late final _initial = switch (widget.kind) {
    ChatSettingsKind.group => widget.data,
    ChatSettingsKind.nickname => {'nickname': widget.data['myGroupNickname']},
    ChatSettingsKind.remark => {
      'name': _remark?['remarkName'],
      'phone': _remark?['phone'],
    },
  };
  Map<String, dynamic>? get _remark =>
      widget.data['remarkInfo'] as Map<String, dynamic>?;
  late final _fields = {
    for (final key in _textLabels.keys)
      key: TextEditingController(text: _originalText(key)),
  };
  late final _flags = {
    if (widget.kind == ChatSettingsKind.group)
      for (final key in _groupFlags.keys) key: _initial[key] == true,
  };
  late final _permissions = Map<String, dynamic>.of(widget.data);
  bool _saving = false;
  late bool _stopUpload =
      widget.data['denyMembersUploadToGroupDisk'] == true ||
      widget.data['stopMemberUploadGroupFile'] == true ||
      widget.data['stopMemberUploadGroupFile'] == 1;
  late int _autoDelete = (widget.data['autoDeleteMessage'] as num?)?.toInt() ?? 0;
  late String _keyword =
      (widget.data['groupCode'] as String?)?.isNotEmpty == true
          ? (widget.data['groupCode'] as String)
          : ((widget.data['keyword'] as String?) ?? '');
  late bool _recommend = widget.data['recommandation'] == true;
  late String _categoryName = (widget.data['categoryName'] as String?) ?? '';
  late int _categoryId = (widget.data['categoryId'] as num?)?.toInt() ?? 0;
  int _shopEntry = 0;
  int _pendingRequests = 0;
  String? _pickedAvatarPath;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.kind == ChatSettingsKind.group) {
      _loadPendingRequests();
    }
  }

  Future<void> _loadPendingRequests() async {
    try {
      final res = await widget.client.request('getFriendRequests');
      final raw = res['requests'] as List? ?? const [];
      var count = 0;
      for (final row in raw) {
        if (row is Map &&
            (row['targetType'] as num?)?.toInt() == 2 &&
            row['targetId'] == widget.id &&
            (row['result'] as num?)?.toInt() == 0) {
          count++;
        }
      }
      if (mounted) setState(() => _pendingRequests = count);
    } catch (_) {}
  }

  Future<void> _toggleRecommend() async {
    if (_saving) return;
    final next = !_recommend;
    setState(() => _saving = true);
    try {
      await widget.client.request('setGroupRecommend', {
        'groupId': widget.id,
        'recommend': next,
      });
      if (mounted) setState(() => _recommend = next);
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _pickCategory() async {
    if (_saving) return;
    final s = widget.strings;
    setState(() => _saving = true);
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
          final children = entry['subItems'] ?? entry['children'] ?? entry['child'];
          if (children is List) collect(children);
        }
      }
      collect(raw);
      items = collected;
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (!mounted || items.isEmpty) return;
    final picked = await showTgPanel<({int id, String name})>(
      context,
      (panel) => ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 360),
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
    if (!mounted || picked == null || picked.id == _categoryId) return;
    setState(() => _saving = true);
    try {
      await widget.client.request('editGroupSettings', {
        'chatId': widget.id,
        'changes': {
          'categoryId': picked.id,
          'categoryName': picked.name,
        },
      });
      if (mounted) {
        setState(() {
          _categoryId = picked.id;
          _categoryName = picked.name;
        });
        showTgToast(context, s('saved'));
      }
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _shopEntryLabel(Strings s, int pos) => switch (pos) {
    1 => s('shopEntryPanel'),
    2 => s('shopEntryFloat'),
    _ => s('shopEntryOff'),
  };

  Future<void> _pickShopEntry() async {
    if (_saving) return;
    final s = widget.strings;
    final picked = await showTgPanel<int>(
      context,
      (panel) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            s('groupShopEntry'),
            style: Tg.text(
              18,
              color: TgTheme.of(panel).panel.ink,
              weight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 8),
          for (final pos in [0, 1, 2])
            TgDetailRow(
              title: _shopEntryLabel(s, pos),
              accent: pos == _shopEntry,
              onTap: () => Navigator.pop(panel, pos),
            ),
        ],
      ),
      label: s('groupShopEntry'),
    );
    if (!mounted || picked == null || picked == _shopEntry) return;
    setState(() => _saving = true);
    try {
      await widget.client.request('setGroupShopEntry', {
        'groupId': widget.id,
        'entryPosition': picked,
      });
      if (mounted) {
        setState(() => _shopEntry = picked);
        showTgToast(context, s('saved'));
      }
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _originalText(String key) => _initial[key] as String? ?? '';

  Future<void> _pickGroupAvatar() async {
    if (_saving) return;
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
        _pickedAvatarPath = path;
        _error = null;
      });
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    final changes = <String, dynamic>{
      for (final entry in _fields.entries)
        if (entry.value.text != _originalText(entry.key))
          entry.key: entry.value.text.trim(),
      for (final entry in _flags.entries)
        if (entry.value != (_initial[entry.key] == true))
          entry.key: entry.value,
      if (_pickedAvatarPath != null && _pickedAvatarPath!.isNotEmpty)
        'avatarPath': _pickedAvatarPath!,
    };
    if (changes.isEmpty) {
      Navigator.pop(context, false);
      return;
    }
    if (widget.kind == ChatSettingsKind.group && changes['name'] == '') {
      setState(() => _error = widget.strings('nicknameRequired'));
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      await widget.client.request(widget.kind.command, {
        'chatId': widget.id,
        if (widget.kind == ChatSettingsKind.nickname)
          'nickname': changes['nickname']
        else
          'changes': changes,
      });
      if (mounted) Navigator.pop(context, true);
    } on ClientError catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _saving = false;
        });
      }
    }
  }



  String _autoDeleteLabel(Strings s, int days) => switch (days) {
    90 => s('autoDelete90d'),
    365 => s('autoDelete1y'),
    730 => s('autoDelete2y'),
    _ => s('autoDeleteOff'),
  };

  Future<void> _pickAutoDelete() async {
    final s = widget.strings;
    final picked = await showTgPanel<int>(
      context,
      (panel) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            s('groupAutoDelete'),
            style: Tg.text(
              20,
              color: TgTheme.of(panel).panel.ink,
              weight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          for (final days in [0, 90, 365, 730])
            TgTextButton(
              _autoDeleteLabel(s, days),
              onPressed: () => Navigator.pop(panel, days),
            ),
        ],
      ),
      label: s('groupAutoDelete'),
    );
    if (picked == null || picked == _autoDelete || !mounted) return;
    setState(() => _saving = true);
    try {
      await widget.client.request('setGroupAutoDelete', {
        'groupId': widget.id,
        'autoDeleteMessage': picked,
      });
      if (mounted) setState(() => _autoDelete = picked);
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _editKeyword() async {
    final s = widget.strings;
    final ctrl = TextEditingController(text: _keyword);
    final result = await showTgPanel<String>(
      context,
      (panel) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            s('groupKeyword'),
            style: Tg.text(
              20,
              color: TgTheme.of(panel).panel.ink,
              weight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          TgField(controller: ctrl, label: s('groupKeywordHint')),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TgTextButton(s('cancel'), onPressed: () => Navigator.pop(panel)),
              TgTextButton(
                s('saveProfile'),
                onPressed: () => Navigator.pop(panel, ctrl.text.trim()),
              ),
            ],
          ),
        ],
      ),
      label: s('groupKeyword'),
    );
    ctrl.dispose();
    if (result == null || !mounted) return;
    setState(() => _saving = true);
    try {
      await widget.client.request('setGroupKeyword', {
        'groupId': widget.id,
        'keyword': result,
      });
      if (mounted) {
        setState(() => _keyword = result);
        showTgToast(context, s('saved'));
      }
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _toggleStopUpload() async {
    if (_saving) return;
    final next = !_stopUpload;
    setState(() => _saving = true);
    try {
      await widget.client.request('setGroupStopUpload', {
        'groupId': widget.id,
        'stop': next,
      });
      if (mounted) setState(() => _stopUpload = next);
    } on ClientError catch (e) {
      if (mounted) showTgToast(context, e.message, error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _dismissGroup() async {
    if (_saving) return;
    final s = widget.strings;
    if (!await confirmTg(
      context,
      s,
      s('dismissGroup'),
      s('dismissGroupConfirm'),
      action: 'dismissGroup',
    )) {
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    try {
      await widget.client.request('dismissGroup', {'groupId': widget.id});
      if (!mounted) return;
      Navigator.pop(context, true);
      widget.onDismissed?.call();
    } on ClientError catch (error) {
      if (mounted) {
        setState(() {
          _error = error.message;
          _saving = false;
        });
      }
    }
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    return PopScope(
      canPop: !_saving,
      child: ProfileSubpage(
        title: s(widget.kind.title),
        strings: s,
        actions: [
          if (_saving)
            const SizedBox(width: 48, child: Center(child: TgProgress()))
          else
            TgBarButton('ic_ab_done', label: s('saveProfile'), onTap: _save),
        ],
        body: ListView(
          children: [
            ColoredBox(
              color: palette.surface,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(23, 20, 23, 0),
                child: Column(
                  children: [
                    if (widget.kind == ChatSettingsKind.group)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 16),
                        child: Row(
                          children: [
                            TgButton(
                              label: s('changeGroupAvatar'),
                              radius: 32,
                              padding: EdgeInsets.zero,
                              onPressed: _saving ? null : _pickGroupAvatar,
                              child: ClipOval(
                                child: SizedBox.square(
                                  dimension: 64,
                                  child: _pickedAvatarPath != null
                                      ? Image.file(
                                          File(_pickedAvatarPath!),
                                          fit: BoxFit.cover,
                                        )
                                      : TgAvatar(
                                          id: widget.id,
                                          name: (_initial['name'] as String?) ?? widget.id,
                                          url: (_initial['avatarUrl'] as String?) ?? '',
                                          size: 64,
                                        ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            TgTextButton(
                              s('changeGroupAvatar'),
                              onPressed: _saving ? null : _pickGroupAvatar,
                            ),
                          ],
                        ),
                      ),
                    for (final entry in _textLabels.entries)
                      TgField(
                        controller: _fields[entry.key]!,
                        label: s(entry.value),
                        keyboardType: entry.key == 'phone'
                            ? TextInputType.phone
                            : TextInputType.text,
                        maxLines: entry.key == 'introduction' ? 4 : 1,
                        enabled: !_saving,
                      ),
                  ],
                ),
              ),
            ),
            if (_flags.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final entry in _flags.entries)
                TgDetailRow(
                  title: s(_groupFlags[entry.key]!),
                  toggled: entry.value,
                  trailing: TgSwitchMark(checked: entry.value),
                  divider: entry.key != _flags.keys.last,
                  onTap: _saving
                      ? null
                      : () => setState(() => _flags[entry.key] = !entry.value),
                ),
            ],
            if (widget.kind == ChatSettingsKind.group) ...[
              const SizedBox(height: 12),
              TgDetailRow(
                title: s('groupJoinRequests'),
                subtitle: _pendingRequests > 0 ? '$_pendingRequests' : null,
                leading: TgIcon('msg_contacts', color: palette.secondaryText),
                divider: true,
                trailing: _pendingRequests > 0
                    ? DecoratedBox(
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
                            style: Tg.text(
                              12,
                              color: palette.floating.ink,
                              weight: FontWeight.w600,
                            ),
                          ),
                        ),
                      )
                    : null,
                onTap: _saving
                    ? null
                    : () async {
                        await openFriendRequestsPage(
                          context: context,
                          client: widget.client,
                          strings: s,
                          filterGroupId: widget.id,
                          onChanged: _loadPendingRequests,
                        );
                        if (mounted) _loadPendingRequests();
                      },
              ),
              TgDetailRow(
                title: s('groupCategory'),
                subtitle: _categoryName.isEmpty ? null : _categoryName,
                leading: TgIcon('msg_groups', color: palette.secondaryText),
                divider: true,
                onTap: _saving ? null : _pickCategory,
              ),
              TgDetailRow(
                title: s('groupRecommend'),
                toggled: _recommend,
                trailing: TgSwitchMark(checked: _recommend),
                divider: true,
                onTap: _saving ? null : _toggleRecommend,
              ),
              TgDetailRow(
                title: s('groupPermissions'),
                leading: TgIcon(
                  'msg_permissions',
                  color: palette.secondaryText,
                ),
                onTap: _saving
                    ? null
                    : () => openGroupPermissions(
                        context,
                        widget.client,
                        s,
                        widget.id,
                        _permissions,
                      ),
              ),
              if (widget.data['permissionLevel'] == 100) ...[
                const SizedBox(height: 12),
                TgDetailRow(
                  title: s('groupAutoDelete'),
                  subtitle: _autoDeleteLabel(s, _autoDelete),
                  leading: TgIcon('msg_retry', color: palette.secondaryText),
                  divider: true,
                  onTap: _saving ? null : _pickAutoDelete,
                ),
                TgDetailRow(
                  title: s('groupKeyword'),
                  subtitle: _keyword.isEmpty ? null : _keyword,
                  leading: TgIcon('msg_search', color: palette.secondaryText),
                  divider: true,
                  onTap: _saving ? null : _editKeyword,
                ),
                TgDetailRow(
                  title: s('stopMemberUpload'),
                  toggled: _stopUpload,
                  trailing: TgSwitchMark(checked: _stopUpload),
                  divider: true,
                  onTap: _saving ? null : _toggleStopUpload,
                ),
                TgDetailRow(
                  title: s('groupShopEntry'),
                  subtitle: _shopEntryLabel(s, _shopEntry),
                  leading: TgIcon('menu_shop', color: palette.secondaryText),
                  onTap: _saving ? null : _pickShopEntry,
                ),
                const SizedBox(height: 12),
                TgDetailRow(
                  title: s('dismissGroup'),
                  titleColor: palette.errorText,
                  leading: TgIcon('msg_delete', color: palette.errorText),
                  onTap: _saving ? null : _dismissGroup,
                ),
              ],
            ],
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.all(23),
                child: Text(
                  error,
                  style: Tg.text(15, color: palette.errorText),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
