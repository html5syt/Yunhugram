import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import 'sticker_grid.dart';
import 'panel.dart';

/// 桌面面板从输入栏右下角展开，不挤占消息列表。
Future<void> showDesktopEmoji(
  BuildContext anchor,
  Strings strings,
  ValueChanged<String> onEdit, {
  CoreClient? client,
  String? selfId,
  ValueChanged<StickerPick>? onPickSticker,
}) {
  final nav = Navigator.of(anchor, rootNavigator: true);
  final overlay = nav.overlay!.context.findRenderObject()! as RenderBox;
  final button = anchor.findRenderObject()! as RenderBox;
  final bounds =
      button.localToGlobal(Offset.zero, ancestor: overlay) & button.size;
  final themes = InheritedTheme.capture(from: anchor, to: nav.context);
  final rtl = Directionality.of(anchor) == TextDirection.rtl;
  final duration = MediaQuery.disableAnimationsOf(anchor)
      ? Duration.zero
      : const Duration(milliseconds: 200);
  return showGeneralDialog<void>(
    context: anchor,
    barrierDismissible: true,
    barrierLabel: strings('emojiPicker'),
    barrierColor: const Color(0x00000000),
    requestFocus: false,
    transitionDuration: duration,
    pageBuilder: (_, _, _) => themes.wrap(
      LayoutBuilder(
        builder: (context, size) {
          const margin = 10.0;
          final width = math.min(345.0, size.maxWidth - 2 * margin);
          final floor = math.min(bounds.top, size.maxHeight - margin);
          if (width <= 0 || floor <= margin + 40) {
            return const SizedBox.shrink();
          }
          final height = ((floor * .75).roundToDouble() - 20)
              .clamp(278.0, 640.0)
              .clamp(0.0, floor - margin);
          final start = (rtl ? bounds.left : bounds.right - width).clamp(
            margin,
            size.maxWidth - width - margin,
          );
          return Stack(
            children: [
              Positioned(
                left: start,
                top: floor - height,
                width: width,
                height: height,
                child: DecoratedBox(
                  decoration: const BoxDecoration(
                    borderRadius: BorderRadius.all(Radius.circular(8)),
                    boxShadow: [
                      BoxShadow(color: Color(0x44000000), blurRadius: 10),
                    ],
                  ),
                  child: ClipRRect(
                    borderRadius: const BorderRadius.all(Radius.circular(8)),
                    child: ChatEmojiPanel(
                      strings: strings,
                      onEdit: onEdit,
                      client: client,
                      selfId: selfId,
                      onPickSticker: onPickSticker == null
                          ? null
                          : (pick) {
                              Navigator.of(context).pop();
                              onPickSticker(pick);
                            },
                      desktop: true,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
    transitionBuilder: (_, animation, _, child) {
      final curve = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curve,
        child: ScaleTransition(
          alignment: rtl ? Alignment.bottomLeft : Alignment.bottomRight,
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curve),
          child: child,
        ),
      );
    },
  );
}
