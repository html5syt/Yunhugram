import 'package:flutter/widgets.dart';
import '../../l10n/strings.dart';
import 'message.dart';
import 'render_bubble.dart';

/// 同一个绘制对象负责文字、时间和气泡，不为它们创建子控件。
class MessageBubble extends LeafRenderObjectWidget {
  const MessageBubble({
    required this.data,
    required this.strings,
    required this.group,
    this.joinAbove = false,
    this.joinBelow = false,
    super.key,
  });

  final ChatMessage data;
  final Strings strings;
  final bool group, joinAbove, joinBelow;

  void _configure(BuildContext context, RenderMessageBubble box) =>
      box.configure(
        (
          body: data.recalled
              ? strings('recalled')
              : !data.supported
              ? strings('messageUnsupported')
              : data.text,
          sender: group && !data.outgoing && !joinAbove ? data.sender : '',
          time: data.time,
          outgoing: data.outgoing,
          dimmed: data.recalled || !data.supported,
          joinAbove: joinAbove,
          joinBelow: joinBelow,
        ),
        (
          scale: MediaQuery.textScalerOf(context),
          direction: Directionality.of(context),
          locale: Localizations.maybeLocaleOf(context),
        ),
      );

  @override
  RenderMessageBubble createRenderObject(BuildContext context) {
    final box = RenderMessageBubble();
    _configure(context, box);
    return box;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMessageBubble renderObject,
  ) => _configure(context, renderObject);
}
