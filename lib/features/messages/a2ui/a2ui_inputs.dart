import 'package:flutter/widgets.dart';

import '../../../ui/button.dart';
import '../../../ui/controls/field.dart';
import '../../../ui/controls/selection_marks.dart';
import '../../../ui/controls/slider.dart';
import '../../../ui/theme/theme.dart';
import 'a2ui_resolver.dart';

typedef A2uiDataChanged = void Function(String path, Object? value);

/// 按解析后的 JSON 组件节点绘制 A2UI 表单输入项，统一复用 Telegram 自绘控件。
class A2uiInputBuilder {
  A2uiInputBuilder({
    required this.fields,
    required this.busy,
    required this.onDataChanged,
  });

  final Map<String, TextEditingController> fields;
  final bool busy;
  final A2uiDataChanged onDataChanged;

  static String asText(Object? value) => switch (value) {
    String s => s,
    num n => n.toString(),
    bool b => b ? 'true' : 'false',
    _ => '',
  };

  Widget buildTextField(A2uiResolvedNode node, TgPalette p) {
    final path = node.bindings['value'] ?? '/__field/${node.id}';
    final resolvedText = asText(node.props['value']);
    final controller = fields.putIfAbsent(
      path,
      () => TextEditingController(text: resolvedText),
    );
    if (controller.text != resolvedText && !controller.selection.isValid) {
      controller.text = resolvedText;
    }
    final variant = asText(node.props['variant']);
    final rawLabel = asText(node.props['label']);
    final placeholder = asText(node.props['placeholder']);
    final label = rawLabel.isNotEmpty ? rawLabel : placeholder;
    final field = TgField(
      key: ValueKey('a2ui_field_${node.id}'),
      controller: controller,
      label: label,
      enabled: !busy,
      maxLines: variant == 'longText' ? 4 : 1,
      keyboardType: variant == 'number'
          ? TextInputType.number
          : TextInputType.text,
    );
    return _wrapWithChecks(
      node,
      p,
      _FieldSyncListener(
        controller: controller,
        onChanged: (text) => onDataChanged(path, text),
        child: field,
      ),
    );
  }

  Widget buildDateTimeInput(A2uiResolvedNode node, TgPalette p) {
    final path = node.bindings['value'] ?? '/__dt/${node.id}';
    final resolvedText = asText(node.props['value']);
    final controller = fields.putIfAbsent(
      path,
      () => TextEditingController(text: resolvedText),
    );
    final enableDate = node.props['enableDate'] != false;
    final enableTime = node.props['enableTime'] == true;
    final hint = switch ((enableDate, enableTime)) {
      (true, true) => 'YYYY-MM-DD HH:mm',
      (false, true) => 'HH:mm',
      _ => 'YYYY-MM-DD',
    };
    final rawLabel = asText(node.props['label']);
    final label = rawLabel.isEmpty ? hint : '$rawLabel ($hint)';
    final field = TgField(
      key: ValueKey('a2ui_dt_${node.id}'),
      controller: controller,
      label: label,
      enabled: !busy,
    );
    return _wrapWithChecks(
      node,
      p,
      _FieldSyncListener(
        controller: controller,
        onChanged: (text) => onDataChanged(path, text),
        child: field,
      ),
    );
  }

  Widget buildCheckBox(A2uiResolvedNode node, TgPalette p) {
    final path = node.bindings['value'] ?? '/__check/${node.id}';
    final checked = node.props['value'] == true;
    final label = asText(node.props['label']);
    return _wrapWithChecks(
      node,
      p,
      Semantics(
        checked: checked,
        child: TgButton(
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
          onPressed: busy ? null : () => onDataChanged(path, !checked),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TgCheckboxMark(checked: checked),
              const SizedBox(width: 10),
              Flexible(
                child: Text(label, style: Tg.text(15, color: p.primaryText)),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget buildSlider(A2uiResolvedNode node, TgPalette p) {
    final path = node.bindings['value'] ?? '/__slider/${node.id}';
    final min = (node.props['min'] as num?)?.toDouble() ?? 0.0;
    final max = (node.props['max'] as num?)?.toDouble() ?? 100.0;
    final safeMax = max > min ? max : min + 1.0;
    final current =
        (node.props['value'] as num?)?.toDouble().clamp(min, safeMax) ?? min;
    final label = asText(node.props['label']);
    return _wrapWithChecks(
      node,
      p,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(label, style: Tg.text(14, color: p.primaryText)),
              ),
              Text(
                current.round().toString(),
                style: Tg.text(
                  13,
                  color: p.accentText,
                  weight: FontWeight.w600,
                ),
              ),
            ],
          ),
          TgSlider(
            value: current,
            min: min,
            max: safeMax,
            onChanged: busy ? null : (v) => onDataChanged(path, v),
          ),
        ],
      ),
    );
  }

  Widget buildChoicePicker(A2uiResolvedNode node, TgPalette p) {
    final path = node.bindings['value'] ?? '/__choice/${node.id}';
    final variant = asText(node.props['variant']);
    final isMulti =
        variant == 'multipleSelection' || node.props['value'] is List;
    final rawValue = node.props['value'];
    final selectedSet = <String>{
      if (rawValue is List)
        for (final item in rawValue) asText(item)
      else if (rawValue != null && asText(rawValue).isNotEmpty)
        asText(rawValue),
    };
    final label = asText(node.props['label']);
    final rawOpts = node.props['options'] as List? ?? const [];

    return _wrapWithChecks(
      node,
      p,
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 6,
        children: [
          if (label.isNotEmpty)
            Text(label, style: Tg.text(14, color: p.secondaryText)),
          for (final opt in rawOpts)
            if (opt is Map)
              Builder(
                builder: (_) {
                  final optVal = asText(opt['value'] ?? opt['label']);
                  final optLabel = asText(opt['label'] ?? opt['value']);
                  final isSelected = selectedSet.contains(optVal);
                  return TgButton(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    onPressed: busy
                        ? null
                        : () {
                            if (isMulti) {
                              final next = Set<String>.from(selectedSet);
                              if (!next.remove(optVal)) next.add(optVal);
                              onDataChanged(path, next.toList(growable: false));
                            } else {
                              onDataChanged(path, optVal);
                            }
                          },
                    child: Row(
                      children: [
                        if (isMulti)
                          TgCheckboxMark(checked: isSelected)
                        else
                          TgRadioMark(selected: isSelected),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            optLabel,
                            style: Tg.text(15, color: p.primaryText),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
        ],
      ),
    );
  }

  Widget _wrapWithChecks(A2uiResolvedNode node, TgPalette p, Widget child) {
    final errors = [
      for (final c in node.checks)
        if (!c.passed && c.message.isNotEmpty) c.message,
    ];
    if (errors.isEmpty) return child;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 4,
      children: [
        child,
        for (final msg in errors)
          Text(msg, style: Tg.text(12.5, color: p.errorText)),
      ],
    );
  }
}

class _FieldSyncListener extends StatefulWidget {
  const _FieldSyncListener({
    required this.controller,
    required this.onChanged,
    required this.child,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final Widget child;

  @override
  State<_FieldSyncListener> createState() => _FieldSyncListenerState();
}

class _FieldSyncListenerState extends State<_FieldSyncListener> {
  String _lastText = '';

  @override
  void initState() {
    super.initState();
    _lastText = widget.controller.text;
    widget.controller.addListener(_onText);
  }

  @override
  void didUpdateWidget(covariant _FieldSyncListener oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onText);
      _lastText = widget.controller.text;
      widget.controller.addListener(_onText);
    }
  }

  void _onText() {
    final next = widget.controller.text;
    if (next == _lastText) return;
    _lastText = next;
    widget.onChanged(next);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onText);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
