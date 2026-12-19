import 'package:flutter/widgets.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/controls/field.dart';
import '../../ui/progress.dart';
import '../../ui/theme/theme.dart';

typedef ContactTarget = ({String id, int type, String name});

/// 添加申请只表示服务器接受请求，不把待审核对象当作已有联系人。
class AddContactPanel extends StatefulWidget {
  const AddContactPanel({
    required this.client,
    required this.strings,
    this.target,
    this.initialType = 1,
    super.key,
  });
  final CoreClient client;
  final Strings strings;
  final ContactTarget? target;
  final int initialType;
  @override
  State<AddContactPanel> createState() => _AddContactPanelState();
}

class _AddContactPanelState extends State<AddContactPanel> {
  final _id = TextEditingController(), _remark = TextEditingController();
  late int _type = widget.initialType.clamp(1, 3);
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    _id.dispose();
    _remark.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    if (_busy) return;
    final id = widget.target?.id ?? _id.text.trim();
    if (id.isEmpty) {
      setState(() => _error = widget.strings('idRequired'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.client.request('addContact', {
        'chatId': id,
        'chatType': widget.target?.type ?? _type,
        'remark': _remark.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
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
          s(widget.target == null && _type == 2 ? 'addGroup' : 'addContact'),
          style: Tg.text(20, color: palette.panel.ink, weight: FontWeight.w600),
        ),
        const SizedBox(height: 16),
        if (widget.target case final target?)
          Text(
            '${target.name}  ${s(target.type == 2
                ? 'groups'
                : target.type == 3
                ? 'bots'
                : 'people')}\n${s('cloudId')} ${target.id}',
            style: Tg.text(16, color: palette.panel.ink),
          )
        else
          Row(
            children: [
              for (var type = 1; type <= 3; type++)
                Expanded(
                  child: Semantics(
                    selected: _type == type,
                    child: TgTextButton(
                      s(
                        type == 1
                            ? 'friends'
                            : type == 2
                            ? 'groups'
                            : 'bots',
                      ),
                      filled: _type == type,
                      onPressed: _busy
                          ? null
                          : () => setState(() => _type = type),
                    ),
                  ),
                ),
            ],
          ),
        const SizedBox(height: 16),
        if (widget.target == null)
          TgField(controller: _id, label: s('cloudId'), enabled: !_busy),
        TgField(
          controller: _remark,
          label: s('contactRemark'),
          enabled: !_busy,
          onSubmitted: (_) => _add(),
        ),
        if (_error != null)
          Text(_error!, style: Tg.text(15, color: palette.errorText)),
        if (_busy) const Center(child: TgProgress()),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TgTextButton(
              s('cancel'),
              onPressed: _busy ? null : () => Navigator.pop(context, false),
            ),
            TgTextButton(s('add'), onPressed: _busy ? null : _add),
          ],
        ),
      ],
    );
  }
}
