import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/bar.dart';
import '../../../ui/controls/detail_row.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/desktop/desktop_box.dart';
import '../../../ui/progress.dart';
import '../../../ui/controls/switch_mark.dart';
import '../../../ui/theme/theme.dart';
import '../../profile/subpage.dart';

Future<void> openGroupPermissions(
  BuildContext context,
  CoreClient client,
  Strings strings,
  String id,
  Map<String, dynamic> group,
) => pushTgAdaptivePage<void>(
  context,
  (_) => _GroupPermissions(client, strings, id, group),
);

class _GroupPermissions extends StatefulWidget {
  const _GroupPermissions(this.client, this.strings, this.id, this.group);

  final CoreClient client;
  final Strings strings;
  final String id;
  final Map<String, dynamic> group;

  @override
  State<_GroupPermissions> createState() => _GroupPermissionsState();
}

class _GroupPermissionsState extends State<_GroupPermissions> {
  static const _types = {
    1: 'message',
    2: 'attachmentPhoto',
    10: 'attachmentVideo',
    11: 'groupVoiceMessages',
    4: 'attachmentFile',
    7: 'groupStickers',
    13: 'groupVoiceCalls',
    3: 'groupFormattedMessages',
    8: 'groupHtmlMessages',
    6: 'groupPosts',
  };
  static const _timerLabels = {
    0: 'groupAutoDeleteOff',
    90: 'groupAutoDelete90',
    365: 'groupAutoDelete365',
    730: 'groupAutoDelete730',
  };
  static const _messagesKey = 'limitedMsgType';
  static const _diskKey = 'denyMembersUploadToGroupDisk';
  static const _timerKey = 'autoDeleteMessage';

  Map<String, dynamic> get _original => widget.group;
  bool get _owner => _original['permissionLevel'] == 100;
  Set<int> get _originalLimits => {
    for (final value in (_original[_messagesKey] as String? ?? '').split(','))
      ?int.tryParse(value.trim()),
  };
  late final _limited = _originalLimits;
  late bool _denyDisk = _original[_diskKey] == true;
  late int? _days = _original[_timerKey] as int?;
  bool _saving = false;
  String? _error;

  Future<void> _chooseTimer() async {
    final s = widget.strings;
    final days = await showTgPanel<int>(
      context,
      (panel) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final entry in _timerLabels.entries)
            TgDetailRow(
              title: s(entry.value),
              accent: _days == entry.key,
              onTap: () => Navigator.pop(panel, entry.key),
            ),
        ],
      ),
      label: s('groupAutoDelete'),
    );
    if (days != null && mounted) setState(() => _days = days);
  }

  Future<void> _save() async {
    if (_saving) return;
    final changes = <String, Object>{
      if (!setEquals(_limited, _originalLimits))
        _messagesKey: _limited.toList(),
      if (_owner && _denyDisk != (_original[_diskKey] == true))
        _diskKey: _denyDisk,
      if (_owner && _days != _original[_timerKey] && _days != null)
        _timerKey: _days!,
    };
    if (changes.isEmpty) {
      Navigator.pop(context);
      return;
    }
    final s = widget.strings;
    if (changes[_timerKey] case final int days when days > 0) {
      if (!await confirmTg(
        context,
        s,
        s('groupAutoDelete'),
        s('groupAutoDeleteConfirm'),
        destructive: true,
      )) {
        return;
      }
    }
    if (!mounted || _saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      for (final change in changes.entries) {
        await widget.client.request('setGroupPermission', {
          'chatId': widget.id,
          'setting': change.key,
          'value': change.value,
        });
        // 重试时不重复保存已经成功的项目。
        _original[change.key] = change.key == _messagesKey
            ? _limited.join(',')
            : change.value;
        if (!mounted) return;
      }
      Navigator.pop(context);
    } on ClientError catch (error) {
      if (mounted) setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final p = TgTheme.of(context);
    return PopScope(
      canPop: !_saving,
      child: ProfileSubpage(
        title: s('groupPermissions'),
        strings: s,
        actions: [
          if (_saving)
            const SizedBox(width: 48, child: Center(child: TgProgress()))
          else
            TgBarButton('ic_ab_done', label: s('confirm'), onTap: _save),
        ],
        body: ListView(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(23, 14, 23, 8),
              child: Text(
                s('groupMembersCanSend'),
                style: Tg.text(15, color: p.accentText),
              ),
            ),
            for (final entry in _types.entries)
              TgDetailRow(
                title: s(entry.value),
                divider: entry.key != _types.keys.last,
                toggled: !_limited.contains(entry.key),
                trailing: TgSwitchMark(checked: !_limited.contains(entry.key)),
                onTap: _saving
                    ? null
                    : () => setState(() {
                        if (!_limited.remove(entry.key)) {
                          _limited.add(entry.key);
                        }
                      }),
              ),
            if (_owner) ...[
              const SizedBox(height: 12),
              TgDetailRow(
                title: s('groupAllowDiskUpload'),
                divider: true,
                toggled: !_denyDisk,
                trailing: TgSwitchMark(checked: !_denyDisk),
                onTap: _saving
                    ? null
                    : () => setState(() => _denyDisk = !_denyDisk),
              ),
              TgDetailRow(
                title: s('groupAutoDelete'),
                subtitle: s(_timerLabels[_days] ?? 'groupAutoDeleteUnknown'),
                onTap: _saving ? null : _chooseTimer,
              ),
            ],
            if (_error case final error?)
              Padding(
                padding: const EdgeInsets.all(23),
                child: Text(error, style: Tg.text(15, color: p.errorText)),
              ),
          ],
        ),
      ),
    );
  }
}
