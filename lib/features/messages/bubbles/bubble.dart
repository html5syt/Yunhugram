import 'package:flutter/widgets.dart';
import '../../../l10n/strings.dart';
import '../../../ui/theme/theme.dart';
import 'desktop_bubble_tail.dart';
import '../attachment_kind.dart';
import 'inline_action.dart';
import '../media/viewer_transition.dart';
import '../message.dart';
import 'render_bubble.dart';
import '../wallpaper/wallpaper.dart';

/// 同一个绘制对象负责文字、时间和气泡，不为它们创建子控件。
class MessageBubble extends LeafRenderObjectWidget {
  const MessageBubble({
    required this.data,
    required this.strings,
    required this.group,
    this.desktop = false,
    this.desktopTime,
    this.tail,
    this.senderRole = '',
    this.onRole,
    this.actions = const [],
    this.onAction,
    this.onMedia,
    this.joinAbove = false,
    this.joinBelow = false,
    super.key,
  });

  final ChatMessage data;
  final Strings strings;
  final bool group, joinAbove, joinBelow, desktop;
  final String? desktopTime;
  final String senderRole;
  final VoidCallback? onRole;
  final ValueChanged<MediaOriginReader?>? onMedia;
  final List<List<InlineAction>> actions;
  final Future<void> Function(InlineAction)? onAction;
  final DesktopBubbleTail? tail;

  void _configure(BuildContext context, RenderMessageBubble box) {
    final palette = TgTheme.of(context);
    final desktopColors = desktop
        ? palette.desktopBubbles(data.outgoing)
        : null;
    final colors =
        desktopColors?.bubble ??
        (data.outgoing ? palette.chat.outgoing : palette.chat.incoming);
    box.configureColors(
      colors,
      sender: desktop
          ? palette.desktopSenderColor(data.senderId)
          : palette.accentText,
      dimmed: desktop ? colors.time : palette.secondaryText,
      shadow: desktopColors?.shadow,
      surface: colors.gradient == null
          ? null
          : ChatWallpaper.gradientOf(context),
    );
    box.configureRole(onRole);
    if (actions.isNotEmpty || box.hasKeyboard) {
      box.configureKeyboard(
        actions,
        onAction,
        reduceMotion: MediaQuery.disableAnimationsOf(context),
        background: desktop
            ? palette.desktopDateBackground
            : const Color(0x58000000),
        wallpaper: desktop ? null : ChatWallpaper.gradientOf(context),
      );
    }
    final media = data.media;
    final card =
        !data.recalled &&
            media?.uri != null &&
            (media!.kind == ChatAttachmentKind.image ||
                media.kind == ChatAttachmentKind.file)
        ? media
        : null;
    box.configureMedia(
      card,
      palette.accentText,
      onMedia,
      card == null
          ? const ImageConfiguration()
          : createLocalImageConfiguration(context),
    );
    box.configure(
      (
        body: data.recalled
            ? strings('recalled')
            : data.a2ui != null
            ? strings('chatBotCard')
            : media != null
            ? (media.name.isNotEmpty ? media.name : strings(media.kind.label))
            : !data.supported
            ? strings('messageUnsupported')
            : data.text,
        media: card == null
            ? null
            : (
                photo: card.kind == ChatAttachmentKind.image,
                aspect: card.aspect,
              ),
        sender: group && !data.outgoing && !joinAbove ? data.sender : '',
        role: joinAbove ? '' : senderRole,
        time: desktopTime ?? data.time,
        group: group,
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
      desktop: desktop,
      tail: joinBelow ? null : tail,
    );
  }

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
