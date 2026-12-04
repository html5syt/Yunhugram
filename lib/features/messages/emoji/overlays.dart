import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/painting/desktop_text.dart';
import '../../../ui/theme/theme.dart';
import 'data.dart';
import 'row.dart';

/// 长按支持肤色的表情时，在按压点上方弹出肤色选择浮层。
Future<int?> showEmojiTonePicker({
  required BuildContext context,
  required Strings strings,
  required ChatEmojiData data,
  required int base,
  required Offset point,
}) {
  final variants = data.tones[base];
  if (variants == null) return Future.value();
  final palette = TgTheme.of(context);
  final size = MediaQuery.sizeOf(context);
  final cell = math.min(39.0, (size.width - 16) / (1 + variants.length));
  final width = cell * (1 + variants.length);
  final left = (point.dx - width / 2)
      .clamp(8.0, math.max(8.0, size.width - width - 8))
      .toDouble();
  final top = math.max<double>(
    MediaQuery.paddingOf(context).top,
    point.dy - cell - 22,
  );
  return showGeneralDialog<int>(
    context: context,
    barrierLabel: strings('back'),
    barrierColor: const Color(0x00000000),
    barrierDismissible: true,
    transitionDuration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Tg.duration,
    pageBuilder: (context, _, _) => Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: palette.panel.surface,
              borderRadius: BorderRadius.circular(14),
              boxShadow: const [
                BoxShadow(color: Color(0x30000000), blurRadius: 8),
              ],
            ),
            child: ChatEmojiRow(
              data: data,
              ids: [base, ...variants],
              cell: cell,
              glyph: math.min(cell, 32),
              onTap: (id) => Navigator.pop(context, id),
            ),
          ),
        ),
      ],
    ),
    transitionBuilder: (_, animation, _, child) =>
        FadeTransition(opacity: animation, child: child),
  );
}

/// 表情搜索无结果时的空状态视图，移动端右下角保留提示切换按钮。
class EmojiSearchEmpty extends StatefulWidget {
  const EmojiSearchEmpty({
    required this.desktop,
    required this.strings,
    required this.ink,
    super.key,
  });

  final bool desktop;
  final Strings strings;
  final Color ink;

  @override
  State<EmojiSearchEmpty> createState() => _EmojiSearchEmptyState();
}

class _EmojiSearchEmptyState extends State<EmojiSearchEmpty> {
  bool _showHelp = false;

  @override
  Widget build(BuildContext context) {
    final text = widget.strings(
      _showHelp ? 'emojiSearchHelp' : 'emojiNoResults',
    );
    final style = widget.desktop
        ? tgDesktopText(13, widget.ink)
        : Tg.text(16, color: widget.ink);
    if (widget.desktop) {
      return LayoutBuilder(
        builder: (context, bounds) {
          final top = math.max(0.0, bounds.maxHeight / 3 - 70);
          return Stack(
            children: [
              Positioned(
                top: top,
                left: 0,
                right: 0,
                child: Center(
                  child: TgIcon(
                    'desktop_emoji_empty',
                    size: 140,
                    color: widget.ink,
                  ),
                ),
              ),
              Positioned(
                top: math.min(top + 122, math.max(0.0, bounds.maxHeight - 28)),
                left: 0,
                right: 0,
                child: Text(text, style: style, textAlign: TextAlign.center),
              ),
            ],
          );
        },
      );
    }
    return Stack(
      children: [
        Align(
          alignment: Alignment.topCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Text(text, style: style, textAlign: TextAlign.center),
          ),
        ),
        PositionedDirectional(
          end: 0,
          bottom: 0,
          child: SizedBox.square(
            dimension: 48,
            child: TgButton(
              label: widget.strings('emojiSearchHelp'),
              padding: EdgeInsets.zero,
              onPressed: () => setState(() => _showHelp = !_showHelp),
              child: Center(
                child: TgIcon('msg_emoji_question', color: widget.ink),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
