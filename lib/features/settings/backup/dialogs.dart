import 'dart:convert';

import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/controls/outline_field.dart';
import '../../../ui/theme/theme.dart';
import 'service.dart';

/// 弹窗让用户勾选需要导入或导出的备份内容。
Future<Set<BackupPart>?> selectBackupParts(
  BuildContext context,
  Strings s,
  String title,
  Set<BackupPart> available,
) {
  final selected = available.difference({BackupPart.accounts});
  return showTgPanel(
    context,
    (panel) => StatefulBuilder(
      builder: (context, update) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Title(title),
          const SizedBox(height: 8),
          for (final part in available)
            Semantics(
              checked: selected.contains(part),
              child: TgButton(
                onPressed: () => update(() {
                  if (!selected.remove(part)) selected.add(part);
                }),
                child: Row(
                  children: [
                    Expanded(child: Text(s('backup_${part.name}'))),
                    SizedBox.square(
                      dimension: 24,
                      child: selected.contains(part)
                          ? TgIcon(
                              'ic_ab_done',
                              color: TgTheme.of(panel).accentText,
                            )
                          : null,
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          _Actions(
            s,
            onConfirm: selected.isEmpty
                ? null
                : () => Navigator.pop(panel, Set<BackupPart>.of(selected)),
          ),
        ],
      ),
    ),
    label: title,
  );
}

Future<String?> askBackupPassword(
  BuildContext context,
  Strings s, {
  required bool create,
}) => showTgPanel<String>(
  context,
  (_) => _PasswordPanel(s, create: create),
  label: s('backupPassword'),
);

class _PasswordPanel extends StatefulWidget {
  const _PasswordPanel(this.s, {required this.create});
  final Strings s;
  final bool create;

  @override
  State<_PasswordPanel> createState() => _PasswordPanelState();
}

class _PasswordPanelState extends State<_PasswordPanel> {
  final _password = TextEditingController(), _repeat = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    _repeat.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Title(s('backupPassword')),
        const SizedBox(height: 16),
        TgOutlineField(
          controller: _password,
          label: s('password'),
          password: true,
        ),
        if (widget.create) ...[
          const SizedBox(height: 12),
          TgOutlineField(
            controller: _repeat,
            label: s('backupRepeatPassword'),
            password: true,
          ),
          const SizedBox(height: 8),
          Text(
            s('backupPasswordLength'),
            style: Tg.text(13, color: TgTheme.of(context).secondaryText),
          ),
        ],
        const SizedBox(height: 12),
        ListenableBuilder(
          listenable: Listenable.merge([_password, _repeat]),
          builder: (context, _) {
            final password = _password.text;
            final valid =
                password.isNotEmpty &&
                utf8.encode(password).length <= 512 &&
                (!widget.create ||
                    (password.runes.length >= 8 && password == _repeat.text));
            return _Actions(
              s,
              onConfirm: valid ? () => Navigator.pop(context, password) : null,
            );
          },
        ),
      ],
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Text(
    text,
    style: Tg.text(
      20,
      color: TgTheme.of(context).panel.ink,
      weight: FontWeight.w600,
    ),
  );
}

class _Actions extends StatelessWidget {
  const _Actions(this.s, {this.onConfirm});
  final Strings s;
  final VoidCallback? onConfirm;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.end,
    children: [
      TgTextButton(s('cancel'), onPressed: () => Navigator.pop(context)),
      TgTextButton(s('confirm'), onPressed: onConfirm),
    ],
  );
}
