import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/controls/field.dart';
import '../../../ui/desktop/desktop_box.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../../profile/subpage.dart';
import '../controller.dart';
import '../message.dart';
import 'document.dart';

/// 只在打开时读取机器人表单，消息列表不展开组件树。
Future<void> openA2ui(
  BuildContext context,
  Strings s,
  MessageController model,
  ChatMessage message,
) async {
  final source = message.a2ui!;
  final documents = compute(_readMessage, source);
  await pushTgAdaptivePage<void>(
    context,
    (_) => ProfileSubpage(
      title: s('chatBotCard'),
      strings: s,
      body: FutureBuilder<List<A2uiDocument>>(
        future: documents,
        builder: (context, state) {
          if (state.connectionState != ConnectionState.done) {
            return const Center(child: TgProgress());
          }
          final docs = state.data ?? const [];
          final p = TgTheme.of(context);
          return ColoredBox(
            color: p.surface,
            child: ListView(
              padding: EdgeInsets.fromLTRB(
                20,
                18,
                20,
                18 + MediaQuery.viewInsetsOf(context).bottom,
              ),
              children: [
                if (message.sender.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      message.sender,
                      style: Tg.text(14, color: p.secondaryText),
                    ),
                  ),
                if (docs.isEmpty)
                  Text(
                    s('chatBotCardUnsupported'),
                    style: Tg.text(16, color: p.primaryText),
                  ),
                for (final doc in docs)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: _Surface(
                      key: ValueKey(doc.id),
                      doc: doc,
                      s: s,
                      submit: (name, componentId, values) => model.submitA2ui(
                        message,
                        doc.id,
                        name,
                        componentId,
                        values,
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    ),
  );
}

List<A2uiDocument> _readMessage((String?, String) source) {
  final (form, text) = source;
  if (form != null && form.isNotEmpty) {
    final documents = A2uiDocument.read(form);
    if (documents.isNotEmpty) return documents;
  }
  return A2uiDocument.read(text);
}

class _Surface extends StatefulWidget {
  const _Surface({
    required this.doc,
    required this.s,
    required this.submit,
    super.key,
  });
  final A2uiDocument doc;
  final Strings s;
  final Future<void> Function(
    String name,
    String componentId,
    Map<String, Object?> values,
  )
  submit;

  @override
  State<_Surface> createState() => _SurfaceState();
}

class _SurfaceState extends State<_Surface> {
  final _fields = <String, TextEditingController>{};
  final _checks = <String, Object?>{};
  bool _busy = false;
  String? _status;

  A2uiDocument get _doc => widget.doc;
  Object? _value(Object? value) {
    if (A2uiDocument.binding(value) case final path?) {
      if (_fields[path] case final field?) return field.text;
    }
    return _doc.resolve(value, _checks);
  }

  String _text(Object? value) => switch (_value(value)) {
    String s => s,
    num n => n.toString(),
    _ => '',
  };

  Future<void> _submit(String id, Map<String, dynamic> node) async {
    final action = A2uiDocument.action(node);
    if (_busy || action == null) return;
    final args = <String, Object?>{};
    for (final entry in action.context.entries) {
      final value = _value(entry.value);
      if (value is String && value.length > 4096 ||
          (value is num && !value.isFinite) ||
          value is Map ||
          value is List) {
        setState(() => _status = widget.s('chatBotCardInvalid'));
        return;
      }
      args[entry.key] = value;
    }
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      final s = widget.s;
      if (!await confirmTg(
            context,
            s,
            s('chatBotCard'),
            s('chatBotCardConfirm'),
          ) ||
          !mounted) {
        return;
      }
      await widget.submit(action.name, id, args);
      if (mounted) setState(() => _status = s('chatBotCardSent'));
    } on ClientError {
      if (mounted) setState(() => _status = widget.s('chatBotCardFailed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _buildNode(String id, TgPalette p) {
    final node = _doc.components[id]!;
    final variant = node['variant'];
    switch (node['component']) {
      case 'Column':
      case 'Row':
        final children = (node['children'] as List).cast<String>();
        final items = [for (final child in children) _buildNode(child, p)];
        if (node['component'] == 'Row') {
          return Wrap(spacing: 8, runSpacing: 8, children: items);
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: items,
        );
      case 'Card':
        return DecoratedBox(
          decoration: BoxDecoration(
            color: p.groupedSurface,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: _buildNode(node['child'] as String, p),
          ),
        );
      case 'Divider':
        return SizedBox(
          height: .5,
          width: double.infinity,
          child: ColoredBox(color: p.divider),
        );
      case 'TextField':
        final path = A2uiDocument.binding(node['value'])!;
        final controller = _fields.putIfAbsent(
          path,
          () => TextEditingController(text: _text(node['value'])),
        );
        return TgField(
          key: ValueKey(id),
          controller: controller,
          label: _text(node['label']),
          enabled: !_busy,
          maxLines: variant == 'longText' ? 4 : 1,
          keyboardType: variant == 'number'
              ? TextInputType.number
              : TextInputType.text,
        );
      case 'CheckBox':
        final path = A2uiDocument.binding(node['value'])!;
        final checked = _value(node['value']) == true;
        return Semantics(
          checked: checked,
          child: TgButton(
            onPressed: _busy
                ? null
                : () => setState(() => _checks[path] = !checked),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: checked ? p.accentText : null,
                    border: Border.all(color: p.accentText),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: SizedBox.square(
                    dimension: 20,
                    child: checked
                        ? TgIcon('ic_ab_done', size: 16, color: p.surface)
                        : null,
                  ),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    _text(node['label']),
                    style: Tg.text(16, color: p.primaryText),
                  ),
                ),
              ],
            ),
          ),
        );
      case 'Button':
        final filled = variant == 'primary';
        return TgButton(
          filled: filled,
          onPressed: _busy ? null : () => _submit(id, node),
          child: Text(
            _text(_doc.components[node['child']]!['text']),
            textAlign: TextAlign.center,
            style: Tg.text(
              15,
              color: filled ? p.floating.ink : p.accentText,
              weight: FontWeight.w600,
            ),
          ),
        );
      default:
        final size = switch (variant) {
          'h1' => 24.0,
          'h2' => 22.0,
          'h3' || 'h4' || 'h5' => 18.0,
          'caption' => 13.0,
          _ => 16.0,
        };
        return Text(
          _text(node['text']),
          style: Tg.text(
            size,
            color: p.primaryText,
            weight: size >= 18 ? FontWeight.w600 : FontWeight.w400,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        _buildNode('root', p),
        if (_busy)
          const Align(
            alignment: AlignmentDirectional.centerStart,
            child: TgProgress(size: 20),
          ),
        if (_status case final status?)
          Semantics(
            liveRegion: true,
            child: Text(status, style: Tg.text(14, color: p.secondaryText)),
          ),
      ],
    );
  }

  @override
  void dispose() {
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }
}
