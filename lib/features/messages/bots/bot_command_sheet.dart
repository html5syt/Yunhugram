import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../ui/painting/text_layout.dart';
import '../../../ui/controls/row_interaction.dart';
import '../../../ui/platform.dart';
import '../../../ui/theme/theme.dart';
import 'bot_command.dart';

/// 指令列表以聊天区域为边界，不覆盖桌面会话列表。
Future<ChatBotCommand?> showBotCommands(
  BuildContext context,
  List<ChatBotCommand> commands,
  String label, {
  GlobalKey? anchorKey,
}) {
  final navigator = Navigator.of(context);
  final root = navigator.overlay!.context.findRenderObject()! as RenderBox;
  final chat = context.findRenderObject()! as RenderBox;
  final bounds = chat.localToGlobal(Offset.zero, ancestor: root) & chat.size;
  double? anchorTop;
  final anchorBox = anchorKey?.currentContext?.findRenderObject();
  if (anchorBox is RenderBox && anchorBox.hasSize && anchorBox.attached) {
    anchorTop = anchorBox.localToGlobal(Offset.zero, ancestor: root).dy;
  }
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  final reduce = MediaQuery.disableAnimationsOf(context);
  return navigator.push(
    PageRouteBuilder<ChatBotCommand>(
      opaque: false,
      barrierDismissible: true,
      barrierLabel: label,
      transitionDuration: Duration(milliseconds: reduce ? 0 : 320),
      reverseTransitionDuration: Duration(milliseconds: reduce ? 0 : 150),
      pageBuilder: (route, animation, _) => themes.wrap(
        LayoutBuilder(
          builder: (context, constraints) {
            final media = MediaQuery.of(context);
            final width = constraints.maxWidth;
            final height = constraints.maxHeight;
            final scale = media.textScaler;
            final rowHeight = math.max(38.0, scale.scale(16) * 1.25 + 16);
            final bottom = anchorTop != null
                ? math.max(0.0, height - anchorTop)
                : (math.max(
                    height - bounds.bottom,
                    math.max(media.padding.bottom, media.viewInsets.bottom),
                  ) +
                  48);
            final available = math.max(
              0.0,
              height - math.max(bounds.top, media.padding.top) - bottom,
            );
            if (available < 24) return const SizedBox.shrink();
            final listHeight = math.min(
              available,
              24 + commands.length * rowHeight,
            );
            final desktop = tgIsDesktopLayout(context);
            final sideMargin = desktop ? 0.0 : 8.0;
            final bottomGap = desktop ? 0.0 : 6.0;
            return Stack(
              children: [
                Positioned(
                  left: (bounds.left + sideMargin).clamp(0, width).toDouble(),
                  right: (width - bounds.right + sideMargin)
                      .clamp(0, width)
                      .toDouble(),
                  bottom: bottom + bottomGap,
                  height: math.max(24.0, listHeight - bottomGap),
                  child: AnimatedBuilder(
                    animation: animation,
                    child: _CommandSurface(
                      commands: commands,
                      rowHeight: rowHeight,
                      desktop: desktop,
                      onSelect: (command) => Navigator.pop(route, command),
                    ),
                    builder: (_, child) {
                      final t = animation.value;
                      // Android 首次弹出用张力 0.8 的回弹，收起用默认缓动。
                      final overshoot = t - 1;
                      final p = animation.status == AnimationStatus.reverse
                          ? Curves.easeOutCubic.transform(t)
                          : overshoot * overshoot * (1.8 * overshoot + .8) + 1;
                      return FractionalTranslation(
                        translation: Offset(0, 1 - p),
                        child: child,
                      );
                    },
                  ),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

class _CommandSurface extends StatelessWidget {
  const _CommandSurface({
    required this.commands,
    required this.rowHeight,
    required this.desktop,
    required this.onSelect,
  });
  final List<ChatBotCommand> commands;
  final double rowHeight;
  final bool desktop;
  final ValueChanged<ChatBotCommand> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final radius = desktop
        ? const BorderRadius.vertical(top: Radius.circular(14))
        : BorderRadius.circular(18);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: const [
          BoxShadow(
            color: Color(0x24000000),
            blurRadius: 14,
            offset: Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: ColoredBox(
          color: p.panel.surface,
        child: Column(
          children: [
            SizedBox(
              height: 24,
              child: Center(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: p.divider,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const SizedBox(width: 24, height: 4),
                ),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemExtent: rowHeight,
                padding: EdgeInsets.zero,
                itemCount: commands.length,
                itemBuilder: (_, index) {
                  final command = commands[index];
                  return _CommandRow(command, () => onSelect(command));
                },
              ),
            ),
          ],
        ),
      ),
      ),
    );
  }
}

class _CommandRow extends StatefulWidget {
  const _CommandRow(this.command, this.onTap);
  final ChatBotCommand command;
  final VoidCallback onTap;
  @override
  State<_CommandRow> createState() => _CommandRowState();
}

class _CommandRowState extends State<_CommandRow> {
  final _primary = TgTextLayout(), _secondary = TgTextLayout();
  final _pressed = ValueNotifier(false);
  @override
  void dispose() {
    _primary.dispose();
    _secondary.dispose();
    _pressed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TgRowInteraction(
    label: widget.command.label,
    value: widget.command.subtitle,
    onTap: widget.onTap,
    highlight: _pressed,
    child: CustomPaint(
      painter: _CommandPainter(
        widget.command,
        _primary,
        _secondary,
        _pressed,
        TgTheme.of(context),
        (
          scale: MediaQuery.textScalerOf(context),
          direction: Directionality.of(context),
          locale: Localizations.maybeLocaleOf(context),
        ),
      ),
    ),
  );
}

class _CommandPainter extends CustomPainter {
  _CommandPainter(
    this.command,
    this.primary,
    this.secondary,
    this.pressed,
    this.palette,
    this.env,
  ) : super(repaint: pressed);
  final ChatBotCommand command;
  final TgTextLayout primary, secondary;
  final ValueNotifier<bool> pressed;
  final TgPalette palette;
  final CellEnvironment env;

  @override
  void paint(Canvas canvas, Size size) {
    if (pressed.value) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = palette.accentText.withAlpha(24),
      );
    }
    final width = math.max(0.0, size.width - 40);
    secondary.layout(
      command.label,
      Tg.text(14, color: palette.panel.hint),
      env,
      width * .45,
    );
    primary.layout(
      command.subtitle,
      Tg.text(16, color: palette.panel.ink),
      env,
      width - secondary.width,
    );
    final rtl = env.direction == TextDirection.rtl;
    primary.paint(
      canvas,
      Offset(
        rtl ? size.width - 16 - primary.width : 16,
        (size.height - primary.height) / 2,
      ),
    );
    secondary.paint(
      canvas,
      Offset(
        rtl ? 16 : size.width - 16 - secondary.width,
        (size.height - secondary.height) / 2,
      ),
    );
  }

  @override
  bool shouldRepaint(_CommandPainter old) =>
      old.command != command || old.palette != palette || old.env != env;
}
