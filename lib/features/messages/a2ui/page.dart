import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/controls/field.dart';
import '../../../ui/controls/selection_marks.dart';
import '../../../ui/controls/slider.dart';
import '../attachment_kind.dart';
import '../bubbles/bubble_markdown.dart';
import '../../../ui/desktop/desktop_box.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/preferences.dart';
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
  final _recognizers = <TapGestureRecognizer>[];

  void _clearRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  TapGestureRecognizer? _linkRecognizer(String href) {
    final uri = parseChatLinkHref(href);
    if (uri == null) return null;
    final r = TapGestureRecognizer()
      ..onTap = () => _openLink(uri);
    _recognizers.add(r);
    return r;
  }

  Future<void> _openLink(Uri uri) async {
    final ask = TgPreferences.readOf(context).confirmBeforeOpenLinks;
    if (ask) {
      final ok = await confirmTg(
        context,
        widget.s,
        widget.s('openChatLink'),
        uri.toString(),
        action: 'openChatLink',
      );
      if (!ok || !mounted) return;
    }
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        mounted) {
      await noticeTg(
        context,
        widget.s,
        widget.s('openChatLinkFailed'),
      );
    }
  }
  final _sliders = <String, double>{};
  final _choices = <String, String>{};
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

  MainAxisAlignment _distribution(Object? raw) => switch (raw) {
    'center' => MainAxisAlignment.center,
    'end' => MainAxisAlignment.end,
    'spaceBetween' => MainAxisAlignment.spaceBetween,
    'spaceAround' => MainAxisAlignment.spaceAround,
    'spaceEvenly' => MainAxisAlignment.spaceEvenly,
    _ => MainAxisAlignment.start,
  };

  CrossAxisAlignment _alignment(Object? raw, CrossAxisAlignment fallback) =>
      switch (raw) {
        'start' => CrossAxisAlignment.start,
        'center' => CrossAxisAlignment.center,
        'end' => CrossAxisAlignment.end,
        'stretch' => CrossAxisAlignment.stretch,
        _ => fallback,
      };

  Widget _buildNode(String id, TgPalette p) {
    final node = _doc.components[id]!;
    final variant = node['variant'];
    switch (node['component']) {
      case 'Column':
      case 'List':
        final children = (node['children'] as List).cast<String>();
        final items = [for (final child in children) _buildNode(child, p)];
        return Column(
          mainAxisAlignment: _distribution(node['distribution']),
          crossAxisAlignment: _alignment(
            node['alignment'],
            CrossAxisAlignment.stretch,
          ),
          spacing: (node['gap'] as num?)?.toDouble().clamp(2.0, 24.0) ?? 10.0,
          children: items,
        );
      case 'Row':
        final children = (node['children'] as List).cast<String>();
        final items = [for (final child in children) _buildNode(child, p)];
        final gap = (node['gap'] as num?)?.toDouble().clamp(2.0, 24.0) ?? 10.0;
        if (node['wrap'] == true || items.length > 4) {
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: items,
          );
        }
        return Row(
          mainAxisAlignment: _distribution(node['distribution']),
          crossAxisAlignment: _alignment(
            node['alignment'],
            CrossAxisAlignment.center,
          ),
          spacing: gap,
          children: [for (final item in items) Flexible(child: item)],
        );
      case 'Card':
        return DecoratedBox(
          decoration: BoxDecoration(
            color: p.groupedSurface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: p.divider.withValues(alpha: 0.7),
              width: 0.75,
            ),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: _buildNode(node['child'] as String, p),
          ),
        );
      case 'Image':
        final rawUrl = _text(node['url'] ?? node['src']).trim();
        final uri = Uri.tryParse(rawUrl);
        if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
          return const SizedBox.shrink();
        }
        final isAvatar = variant == 'avatar';
        final isIcon = variant == 'icon';
        final w = (node['width'] as num?)?.toDouble() ??
            (isAvatar ? 44.0 : (isIcon ? 24.0 : null));
        final h = (node['height'] as num?)?.toDouble() ??
            (isAvatar ? 44.0 : (isIcon ? 24.0 : 180.0));
        final radius = isAvatar ? ((w ?? h) / 2) : (isIcon ? 6.0 : 10.0);
        return ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Image.network(
            rawUrl,
            headers: chatMediaHeaders,
            width: w,
            height: h,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => Container(
              width: w ?? 48,
              height: h,
              color: p.groupedSurface,
            ),
          ),
        );
      case 'Badge':
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: p.accentText.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Text(
                _text(node['text'] ?? node['label']),
                style: Tg.text(
                  12.5,
                  color: p.accentText,
                  weight: FontWeight.w600,
                ),
              ),
            ),
          ),
        );
      case 'Icon':
        final iconName = _text(node['name']);
        return TgIcon(
          iconName.isEmpty ? 'msg_info' : iconName,
          size: 20,
          color: p.accentText,
        );
      case 'Divider':
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: SizedBox(
            height: 0.75,
            width: double.infinity,
            child: ColoredBox(color: p.divider),
          ),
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
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
            onPressed: _busy
                ? null
                : () => setState(() => _checks[path] = !checked),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TgCheckboxMark(checked: checked),
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    _text(node['label']),
                    style: Tg.text(15, color: p.primaryText),
                  ),
                ),
              ],
            ),
          ),
        );
      case 'Slider':
        final path = A2uiDocument.binding(node['value'])!;
        final min = (node['min'] as num?)?.toDouble() ?? 0.0;
        final max = (node['max'] as num?)?.toDouble() ?? 100.0;
        final current =
            (_value(node['value']) as num?)?.toDouble().clamp(min, max) ?? min;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _text(node['label']),
                  style: Tg.text(14, color: p.primaryText),
                ),
                Text(
                  current.round().toString(),
                  style: Tg.text(13, color: p.accentText, weight: FontWeight.w600),
                ),
              ],
            ),
            TgSlider(
              value: current,
              min: min,
              max: max,
              onChanged: _busy
                  ? null
                  : (v) => setState(() => _sliders[path] = v),
            ),
          ],
        );
      case 'ChoicePicker':
        final path = A2uiDocument.binding(node['value'])!;
        final selected = _text(node['value']);
        final rawOpts = node['options'] as List? ?? const [];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 6,
          children: [
            if (_text(node['label']).isNotEmpty)
              Text(
                _text(node['label']),
                style: Tg.text(14, color: p.secondaryText),
              ),
            for (final opt in rawOpts)
              if (opt is Map)
                TgButton(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  onPressed: _busy
                      ? null
                      : () => setState(
                          () => _choices[path] = _text(opt['value'] ?? opt['label']),
                        ),
                  child: Row(
                    children: [
                      TgRadioMark(
                        selected:
                            selected == _text(opt['value'] ?? opt['label']),
                      ),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          _text(opt['label'] ?? opt['value']),
                          style: Tg.text(15, color: p.primaryText),
                        ),
                      ),
                    ],
                  ),
                ),
          ],
        );
      case 'Button':
        final filled = variant == 'primary';
        final danger = variant == 'destructive';
        return TgButton(
          filled: filled,
          radius: 10,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          onPressed: _busy ? null : () => _submit(id, node),
          child: Text(
            _text(_doc.components[node['child']]!['text']),
            textAlign: TextAlign.center,
            style: Tg.text(
              15,
              color: filled
                  ? p.floating.ink
                  : (danger ? p.errorText : p.accentText),
              weight: FontWeight.w600,
            ),
          ),
        );
      default:
        final size = switch (variant) {
          'h1' => 22.0,
          'h2' => 19.0,
          'h3' || 'h4' || 'h5' => 16.5,
          'caption' => 13.0,
          _ => 15.0,
        };
        final color = variant == 'caption' ? p.secondaryText : p.primaryText;
        final baseStyle = Tg.text(
          size,
          color: color,
          weight: size >= 16.5 ? FontWeight.w600 : FontWeight.w400,
        );
        final rawText = _text(node['text']);
        final directHref = _text(node['href'] ?? node['url']).trim();
        final directUri = directHref.isEmpty
            ? null
            : parseChatLinkHref(directHref);
        final textWidget = Text.rich(
          buildInteractiveMarkdownSpan(
            rawText,
            directUri != null
                ? baseStyle.copyWith(
                    color: p.accentText,
                    decoration: TextDecoration.underline,
                    decorationColor: p.accentText,
                  )
                : baseStyle,
            linkColor: p.accentText,
            codeBackground: p.groupedSurface,
            recognizerFor: _linkRecognizer,
          ),
        );
        if (directUri != null) {
          return MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => _openLink(directUri),
              child: textWidget,
            ),
          );
        }
        return textWidget;
    }
  }

  @override
  Widget build(BuildContext context) {
    _clearRecognizers();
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
    _clearRecognizers();
    for (final field in _fields.values) {
      field.dispose();
    }
    super.dispose();
  }
}
