import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/controls/field.dart';
import '../../ui/theme/theme.dart';

/// 新建群聊弹层，对应云湖 `/v1/group/create-group`。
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
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _intro.dispose();
    super.dispose();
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
      });
      if (mounted) Navigator.pop(context, res['groupId'] as String? ?? '');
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
    return Column(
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
        TgField(controller: _name, label: s('groupName')),
        const SizedBox(height: 12),
        TgField(controller: _intro, label: s('groupDescription'), maxLines: 3),
        if (_error case final error?) ...[
          const SizedBox(height: 10),
          Text(error, style: Tg.text(13, color: palette.errorText)),
        ],
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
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
    );
  }
}
