import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../core/deep_link.dart';
import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../bubbles/bubble_markdown.dart';
import '../media/photo.dart';
import 'a2ui_inputs.dart';
import 'a2ui_painters.dart';
import 'a2ui_resolver.dart';

/// 基于 A2UI 渲染器输出的 JSON 组件树，使用聊天同款自绘与 Telegram 风格控件渲染完整卡片。
class A2uiSurfaceView extends StatefulWidget {
  const A2uiSurfaceView({
    required this.surface,
    required this.s,
    required this.submit,
    super.key,
  });

  final A2uiSurfaceModel surface;
  final Strings s;
  final Future<void> Function(
    String name,
    String componentId,
    Map<String, Object?> values,
  )
  submit;

  @override
  State<A2uiSurfaceView> createState() => _A2uiSurfaceViewState();
}

class _A2uiSurfaceViewState extends State<A2uiSurfaceView> {
  final _fields = <String, TextEditingController>{};
  final _tabIndex = <String, int>{};
  final _recognizers = <TapGestureRecognizer>[];
  bool _busy = false;
  String? _status;

  void _clearRecognizers() {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();
  }

  TapGestureRecognizer? _linkRecognizer(String href) {
    final uri = parseChatLinkHref(href);
    if (uri == null) return null;
    final r = TapGestureRecognizer()..onTap = () => _openLink(uri);
    _recognizers.add(r);
    return r;
  }

  Future<void> _openLink(Uri uri) => openChatLink(context, widget.s, uri);

  void _onDataChanged(String path, Object? value) {
    if (!mounted) return;
    setState(() {
      widget.surface.dataModel.set(path, value);
    });
  }

  Future<void> _triggerAction(A2uiResolvedNode node) async {
    final action = node.action;
    if (_busy || action == null) return;
    if (action.openUrl case final rawUrl?) {
      final uri = parseChatLinkHref(rawUrl);
      if (uri != null) {
        await _openLink(uri);
      }
      return;
    }
    final eventName = action.eventName;
    if (eventName == null || eventName.isEmpty) return;

    final args = <String, Object?>{};
    for (final entry in action.context.entries) {
      final value = entry.value;
      if (value is String && value.length > 4096 ||
          (value is num && !value.isFinite) ||
          value is Map) {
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
      await widget.submit(eventName, node.componentId, args);
      if (mounted) setState(() => _status = s('chatBotCardSent'));
    } on ClientError {
      if (mounted) setState(() => _status = widget.s('chatBotCardFailed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openModal(A2uiResolvedNode content) async {
    await showTgPanel<void>(
      context,
      (ctx) {
        final p = TgTheme.of(ctx);
        return Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              _renderNode(content, p),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TgButton(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  onPressed: () => Navigator.of(ctx).pop(),
                  child: Text(
                    widget.s('close'),
                    style: Tg.text(
                      14.5,
                      color: p.accentText,
                      weight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
      label: widget.s('chatBotCard'),
    );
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

  static String _mapIconName(String raw) => switch (raw.trim().toLowerCase()) {
    'check' || 'checkcircle' || 'done' => 'msg_select',
    'warning' || 'error' || 'report' => 'msg_report',
    'search' => 'msg_search',
    'share' => 'msg_share',
    'send' => 'msg_send',
    'link' => 'msg_link',
    'star' || 'favorite' => 'msg_star',
    'calendar' || 'event' => 'msg_calendar',
    'delete' || 'trash' => 'msg_delete',
    'edit' => 'msg_edit',
    'download' => 'msg_download',
    'copy' => 'msg_copy',
    '' => 'msg_info',
    _ => raw.startsWith('msg_') ? raw : 'msg_info',
  };

  Widget _renderNode(A2uiResolvedNode node, TgPalette p) {
    final variant = A2uiInputBuilder.asText(node.props['variant']);
    final inputs = A2uiInputBuilder(
      fields: _fields,
      busy: _busy,
      onDataChanged: _onDataChanged,
    );

    switch (node.type) {
      case 'Column':
      case 'List':
        final gap =
            (node.props['gap'] as num?)?.toDouble().clamp(2.0, 24.0) ?? 10.0;
        return Column(
          mainAxisAlignment: _distribution(node.props['distribution']),
          crossAxisAlignment: _alignment(
            node.props['alignment'],
            CrossAxisAlignment.stretch,
          ),
          spacing: gap,
          children: [for (final c in node.children) _renderNode(c, p)],
        );

      case 'Row':
        final gap =
            (node.props['gap'] as num?)?.toDouble().clamp(2.0, 24.0) ?? 10.0;
        final items = [for (final c in node.children) _renderNode(c, p)];
        if (node.props['wrap'] == true || items.length > 4) {
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: items,
          );
        }
        return Row(
          mainAxisAlignment: _distribution(node.props['distribution']),
          crossAxisAlignment: _alignment(
            node.props['alignment'],
            CrossAxisAlignment.center,
          ),
          spacing: gap,
          children: [
            for (var i = 0; i < node.children.length; i++)
              Flexible(
                flex: ((node.children[i].props['weight'] as num?)?.round() ?? 1)
                    .clamp(1, 12),
                child: items[i],
              ),
          ],
        );

      case 'Card':
        if (node.child == null) return const SizedBox.shrink();
        return A2uiCardBox(child: _renderNode(node.child!, p));

      case 'Tabs':
        if (node.tabs.isEmpty) return const SizedBox.shrink();
        final current = (_tabIndex[node.id] ?? 0).clamp(
          0,
          node.tabs.length - 1,
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 10,
          children: [
            A2uiTabStrip(
              titles: [for (final t in node.tabs) t.title],
              selectedIndex: current,
              onSelect: (index) => setState(() => _tabIndex[node.id] = index),
            ),
            _renderNode(node.tabs[current].child, p),
          ],
        );

      case 'Modal':
        final trigger = node.modalTrigger;
        final content = node.modalContent;
        if (trigger == null || content == null) return const SizedBox.shrink();
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _openModal(content),
          child: _renderNode(trigger, p),
        );

      case 'Image':
        final rawUrl = A2uiInputBuilder.asText(
          node.props['url'] ?? node.props['src'],
        ).trim();
        final uri = Uri.tryParse(rawUrl);
        if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
          return const SizedBox.shrink();
        }
        final isAvatar = variant == 'avatar';
        final isIcon = variant == 'icon';
        final w = (node.props['width'] as num?)?.toDouble() ??
            (isAvatar ? 44.0 : (isIcon ? 24.0 : null));
        final h = (node.props['height'] as num?)?.toDouble() ??
            (isAvatar ? 44.0 : (isIcon ? 24.0 : 180.0));
        final radius = isAvatar ? ((w ?? h) / 2) : (isIcon ? 6.0 : 10.0);
        return ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Image(
            image: ChatPhoto(uri),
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
        return A2uiBadgePill(
          text: A2uiInputBuilder.asText(
            node.props['text'] ?? node.props['label'],
          ),
        );

      case 'Icon':
        return TgIcon(
          _mapIconName(A2uiInputBuilder.asText(node.props['name'])),
          size: 20,
          color: p.accentText,
        );

      case 'Divider':
        return A2uiHairlineDivider(
          vertical: A2uiInputBuilder.asText(node.props['axis']) == 'vertical',
        );

      case 'Video':
      case 'AudioPlayer':
        final isAudio = node.type == 'AudioPlayer';
        final rawUrl = A2uiInputBuilder.asText(node.props['url']).trim();
        final uri = rawUrl.isEmpty ? null : parseChatLinkHref(rawUrl);
        final desc = A2uiInputBuilder.asText(
          node.props['description'] ?? node.props['label'],
        ).trim();
        return A2uiMediaTile(
          isAudio: isAudio,
          title: desc.isNotEmpty
              ? desc
              : (isAudio ? '音频内容' : '视频内容'),
          subtitle: rawUrl,
          onOpen: uri == null ? null : () => _openLink(uri),
        );

      case 'TextField':
        return inputs.buildTextField(node, p);
      case 'DateTimeInput':
        return inputs.buildDateTimeInput(node, p);
      case 'CheckBox':
        return inputs.buildCheckBox(node, p);
      case 'Slider':
        return inputs.buildSlider(node, p);
      case 'ChoicePicker':
        return inputs.buildChoicePicker(node, p);

      case 'Button':
        final filled = variant == 'primary';
        final danger = variant == 'destructive';
        final childLabel = node.child?.type == 'Text'
            ? A2uiInputBuilder.asText(node.child!.props['text'])
            : A2uiInputBuilder.asText(node.props['label']);
        final buttonChild = (node.child != null && node.child!.type != 'Text')
            ? _renderNode(node.child!, p)
            : Text(
                childLabel,
                textAlign: TextAlign.center,
                style: Tg.text(
                  15,
                  color: filled
                      ? p.floating.ink
                      : (danger ? p.errorText : p.accentText),
                  weight: FontWeight.w600,
                ),
              );
        return TgButton(
          filled: filled,
          radius: 10,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          onPressed: (_busy || node.action == null)
              ? null
              : () => _triggerAction(node),
          child: buttonChild,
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
        final rawText = A2uiInputBuilder.asText(node.props['text']);
        final directHref = A2uiInputBuilder.asText(
          node.props['href'] ?? node.props['url'],
        ).trim();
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
    final tree = widget.surface.resolveTree();
    if (tree == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        _renderNode(tree, p),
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
