import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/controls/detail_row.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/controls/field.dart';
import '../../../ui/controls/switch_mark.dart';
import '../../../ui/theme/theme.dart';
import 'bot_command.dart';
import '../../../ui/toast.dart';

/// 解析并弹出机器人指令表单，供用户填写后提交。
Future<Map<String, Object>?> showBotForm(
  BuildContext context,
  Strings s,
  ChatBotCommand command,
) {
  final List<BotFormField> fields;
  try {
    fields = BotFormField.parse(command.form);
  } on FormatException {
    showTgToast(context, s('unsupportedBotForm'), error: true);
    return Future<Map<String, Object>?>.value(null);
  }
  return showTgPanel<Map<String, Object>>(
    context,
    (_) => _BotForm(fields, s, command.label),
    label: command.label,
  );
}

class _BotForm extends StatefulWidget {
  const _BotForm(this.fields, this.s, this.title);

  final List<BotFormField> fields;
  final Strings s;
  final String title;

  @override
  State<_BotForm> createState() => _BotFormState();
}

class _BotFormState extends State<_BotForm> {
  late final _values = {
    for (final field in widget.fields) field: field.initial,
  };
  late final _inputs = {
    for (final field in widget.fields)
      if (field.isText)
        field: TextEditingController(text: field.initial as String),
  };

  @override
  void dispose() {
    for (final input in _inputs.values) {
      input.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        widget.title,
        style: Tg.text(20, color: TgTheme.of(context).panel.ink),
      ),
      for (final field in widget.fields)
        Padding(padding: const EdgeInsets.only(top: 10), child: _field(field)),
      const SizedBox(height: 16),
      TgTextButton(
        widget.s('send'),
        onPressed: () => Navigator.pop(context, {
          for (final field in widget.fields)
            field.id: field.payload(_inputs[field]?.text ?? _values[field]!),
        }),
      ),
    ],
  );

  Widget _field(BotFormField field) {
    final value = _values[field];
    if (value is bool) {
      return TgDetailRow(
        title: field.label,
        toggled: value,
        trailing: TgSwitchMark(checked: value),
        onTap: () => setState(() => _values[field] = !value),
      );
    }
    if (value is int) {
      return TgDetailRow(
        title: field.label,
        subtitle: field.options[value],
        onTap: () async {
          final picked = await showTgPanel<int>(
            context,
            (panel) => Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (index, option) in field.options.indexed)
                  TgDetailRow(
                    title: option,
                    accent: index == value,
                    onTap: () => Navigator.pop(panel, index),
                  ),
              ],
            ),
            label: field.label,
          );
          if (picked != null && mounted) {
            setState(() => _values[field] = picked);
          }
        },
      );
    }
    return TgField(
      controller: _inputs[field]!,
      label: field.label,
      maxLines: field.type == 'textarea' ? 3 : 1,
    );
  }
}
