import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../ui/button.dart';
import '../../../ui/theme/theme.dart';
import 'bot_command.dart';

/// 解析输入框中位于开头且正在键入的 `/` 指令关键字，未触发时返回空。
String? activeSlashCommandQuery(TextEditingValue value) {
  final text = value.text;
  if (!text.startsWith('/')) return null;
  final caret = value.selection.baseOffset;
  if (value.selection.isValid && (!value.selection.isCollapsed || caret < 1)) {
    return null;
  }
  if (text.contains('\n') || text.contains(' ')) return null;
  return text.substring(1).trim().toLowerCase();
}

/// 在输入栏上方展示的 Telegram 风格 `/` 指令候选面板，桌面横竖屏与移动端共用。
class ChatSlashCommandBar extends StatefulWidget {
  const ChatSlashCommandBar({
    required this.controller,
    required this.commands,
    required this.desktop,
    required this.onPick,
    this.loadFailed = false,
    this.onRequestLoad,
    super.key,
  });

  final TextEditingController controller;
  final List<ChatBotCommand>? commands;
  final bool desktop;
  final bool loadFailed;
  final ValueChanged<ChatBotCommand> onPick;
  final VoidCallback? onRequestLoad;

  @override
  State<ChatSlashCommandBar> createState() => _ChatSlashCommandBarState();
}

class _ChatSlashCommandBarState extends State<ChatSlashCommandBar> {
  String? _query;
  bool _requestedLoad = false;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onTextChanged);
    _syncQuery(notify: false);
  }

  @override
  void didUpdateWidget(covariant ChatSlashCommandBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTextChanged);
      widget.controller.addListener(_onTextChanged);
      _syncQuery(notify: false);
    }
    if (oldWidget.commands != widget.commands && widget.commands != null) {
      _requestedLoad = false;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTextChanged);
    super.dispose();
  }

  void _onTextChanged() => _syncQuery(notify: true);

  void _syncQuery({required bool notify}) {
    final next = activeSlashCommandQuery(widget.controller.value);
    if (next != null &&
        (widget.commands == null || widget.loadFailed) &&
        !_requestedLoad) {
      _requestedLoad = true;
      widget.onRequestLoad?.call();
    }
    if (next == _query) return;
    if (notify && mounted) {
      setState(() => _query = next);
    } else {
      _query = next;
    }
  }

  @override
  Widget build(BuildContext context) {
    final query = _query;
    final all = widget.commands;
    if (query == null || all == null || all.isEmpty) {
      return const SizedBox.shrink();
    }
    final filtered = query.isEmpty
        ? all
        : [
            for (final c in all)
              if (c.name.toLowerCase().contains(query) ||
                  c.label.toLowerCase().contains(query) ||
                  c.subtitle.toLowerCase().contains(query))
                c,
          ];
    if (filtered.isEmpty) return const SizedBox.shrink();

    final p = TgTheme.of(context);
    const rowH = 44.0;
    final maxH = math.min(filtered.length * rowH + 8, widget.desktop ? 228.0 : 204.0);
    final surface = p.panel.surface;
    final radius = widget.desktop
        ? const BorderRadius.vertical(top: Radius.circular(10))
        : BorderRadius.circular(16);

    return Padding(
      padding: widget.desktop
          ? EdgeInsets.zero
          : const EdgeInsets.fromLTRB(8, 0, 8, 6),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: surface,
          borderRadius: radius,
          border: Border.all(color: p.divider, width: 0.6),
          boxShadow: const [
            BoxShadow(
              color: Color(0x22000000),
              blurRadius: 12,
              offset: Offset(0, -2),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: SizedBox(
            height: maxH,
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 4),
              itemCount: filtered.length,
              itemExtent: rowH,
              itemBuilder: (_, index) {
                final cmd = filtered[index];
                return TgButton(
                  label: cmd.label,
                  radius: 0,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  onPressed: () => widget.onPick(cmd),
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          cmd.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Tg.text(
                            14.5,
                            color: p.accentText,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: Text(
                          cmd.subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: Tg.text(13, color: p.secondaryText),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
