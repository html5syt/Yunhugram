import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/bar.dart';
import '../../../ui/controls/detail_row.dart';
import '../../../ui/controls/field.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/page_route.dart';
import '../../../ui/progress.dart';
import '../../../ui/controls/switch_mark.dart';
import '../../../ui/theme/theme.dart';
import '../../profile/subpage.dart';
import 'group_permissions.dart';

/// 资料编辑只发送有改动的字段，保存失败时保留输入。
Future<bool?> openChatSettings(
  BuildContext context,
  CoreClient client,
  String id,
  Strings strings,
  Map<String, dynamic> data,
  ChatSettingsKind kind, {
  VoidCallback? onDismissed,
}) => pushTgPage<bool>(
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
  String? _error;

  String _originalText(String key) => _initial[key] as String? ?? '';

  Future<void> _save() async {
    if (_saving) return;
    final changes = <String, dynamic>{
      for (final entry in _fields.entries)
        if (entry.value.text != _originalText(entry.key))
          entry.key: entry.value.text.trim(),
      for (final entry in _flags.entries)
        if (entry.value != (_initial[entry.key] == true))
          entry.key: entry.value,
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
