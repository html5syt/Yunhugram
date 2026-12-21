import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/theme/preferences.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import '../info/group_roles.dart';
import '../media/viewer_transition.dart';
import '../media/bubble_content.dart';
import '../media/voice_bubble.dart';
import '../message.dart';
import '../voice/voice_playback.dart';
import '../wallpaper/wallpaper.dart';
import 'bubble_tooltip.dart';
import 'desktop_bubble_tail.dart';
import 'inline_action.dart';
import 'render_bubble.dart';

/// 单个自绘节点负责文字、媒体、语音波形、时间与气泡，不为列表项创建额外子控件。
class MessageBubble extends LeafRenderObjectWidget {
  const MessageBubble({
    required this.data,
    required this.strings,
    required this.group,
    this.desktop = false,
    this.desktopTime,
    this.tail,
    this.senderRole = '',
    this.senderRoleKind = GroupRoleKind.none,
    this.senderRoleColor,
    this.roleTooltip = '',
    this.timeTooltip = '',
    this.onRole,
    this.onTapEdited,
    this.onHoverTip,
    this.actions = const [],
    this.onAction,
    this.onMedia,
    this.voicePlayback,
    this.onVoiceSeek,
    this.onContextMenu,
    this.onQuickReply,
    this.onQuoteTap,
    this.quoteImageOverride,
    this.onOpenLink,
    this.selectionMode = false,
    this.selected = false,
    this.onToggleSelect,
    this.highlightPulse = 0,
    this.joinAbove = false,
    this.joinBelow = false,
    this.forceAlignLeft = false,
    super.key,
  });

  final ChatMessage data;
  final Strings strings;
  final bool group, joinAbove, joinBelow, desktop, forceAlignLeft;
  final String? desktopTime;
  final String senderRole;
  final GroupRoleKind senderRoleKind;
  final Color? senderRoleColor;
  final String roleTooltip;
  final String timeTooltip;
  final VoidCallback? onRole;
  final VoidCallback? onTapEdited;
  final ValueChanged<BubbleHoverTarget?>? onHoverTip;
  final ValueChanged<MediaOriginReader?>? onMedia;
  final VoicePlaybackState? voicePlayback;
  final ValueChanged<double>? onVoiceSeek;
  final ValueChanged<Offset>? onContextMenu;
  final VoidCallback? onQuickReply, onQuoteTap, onToggleSelect;
  final Uri? quoteImageOverride;
  final ValueChanged<String>? onOpenLink;
  final bool selectionMode, selected;
  final int highlightPulse;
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
    box.configureRole(
      onRole,
      kind: joinAbove ? GroupRoleKind.none : senderRoleKind,
      customColor: senderRoleColor,
      accent: palette.accentText,
    );
    box.configureEditedTap(onTapEdited);
    box.configureHoverTooltips(
      roleTooltip: joinAbove ? '' : roleTooltip,
      timeTooltip: timeTooltip,
      onHoverTip: onHoverTip,
    );
    box.configureContextMenu(onContextMenu);
    final reduced = MediaQuery.disableAnimationsOf(context);
    box.configureQuoteTap(onQuoteTap);
    box.configureOpenLink(onOpenLink);
    box.configureSelection(
      selectionMode: selectionMode,
      selected: selected,
      onToggle: onToggleSelect,
    );
    box.configureHighlight(highlightPulse, reduceMotion: reduced);
    final allowReply =
        !desktop || TgPreferences.of(context).doubleClickReply;
    box.configureSwipeReply(
      allowReply ? onQuickReply : null,
      desktop: desktop,
      reduceMotion: reduced,
    );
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
    final prefs = TgPreferences.of(context);
    final preserveRecalled = data.recalled && prefs.antiRecall;
    final hideRecalledBody = data.recalled && !preserveRecalled;
    final effectiveQuoteImage = data.quoteImage ?? quoteImageOverride;
    box.configureQuoteImage(
      hideRecalledBody ? null : effectiveQuoteImage,
      createLocalImageConfiguration(context),
    );
    final media = data.media;
    final card =
        !hideRecalledBody &&
            media != null &&
            (media.uri != null ||
                data.uploadId != null ||
                media.kind == ChatAttachmentKind.audio)
        ? media
        : null;
    final isA2ui = data.a2ui != null;
    final A2uiBubbleCard? a2uiCard =
        !hideRecalledBody && card == null && (isA2ui || data.html != null)
        ? (
            title: strings(isA2ui ? 'fullScreenViewA2ui' : 'fullScreenViewHtml'),
            subtitle: '',
          )
        : null;
    box.configureRecalledMark(
      marked: preserveRecalled,
      borderColor: palette.errorText,
    );
    box.configureMedia(
      card,
      palette.accentText,
      onMedia,
      card == null
          ? const ImageConfiguration()
          : createLocalImageConfiguration(context),
      dark: palette.brightness == Brightness.dark,
      reduceMotion: reduced,
      uploadId: hideRecalledBody ? null : data.uploadId,
      a2uiCard: a2uiCard,
      voicePlayback: card?.kind == ChatAttachmentKind.audio
          ? voicePlayback
          : null,
      onVoiceSeek: card?.kind == ChatAttachmentKind.audio ? onVoiceSeek : null,
    );
    final baseTime = desktopTime ?? data.time;
    final timeLabel = preserveRecalled
        ? '${strings('recalledTag')} $baseTime'
        : data.edited && !data.recalled
        ? '${strings('edited')} $baseTime'
        : baseTime;
    box.configure(
      (
        body: hideRecalledBody
            ? strings('recalled')
            : a2uiCard != null
            ? a2uiCard.title
            : media != null
            ? (media.name.isNotEmpty ? media.name : strings(media.kind.label))
            : !data.supported
            ? strings('messageUnsupported')
            : (data.text.isEmpty && preserveRecalled
                  ? strings('recalled')
                  : data.text),
        markdown: hideRecalledBody ? null : data.markdown,
        media: card != null
            ? (
                frame:
                    card.kind == ChatAttachmentKind.image ||
                    card.kind == ChatAttachmentKind.video,
                aspect: card.aspect,
                fixedWidth: card.kind == ChatAttachmentKind.audio
                    ? BubbleVoicePainter.preferredWidth(card.seconds, 238)
                    : null,
              )
            : a2uiCard != null
            ? (frame: false, aspect: null, fixedWidth: 204.0)
            : null,
        sender: group && !data.outgoing && !joinAbove ? data.sender : '',
        role: joinAbove ? '' : senderRole,
        rolePill: !joinAbove &&
            (senderRoleKind == GroupRoleKind.owner ||
                senderRoleKind == GroupRoleKind.admin),
        quote: hideRecalledBody ? '' : data.quoteText,
        hasQuoteImage: !hideRecalledBody && effectiveQuoteImage != null,
        time: timeLabel,
        group: group,
        outgoing: data.outgoing,
        pending: data.pending,
        dimmed: hideRecalledBody || !data.supported,
        joinAbove: joinAbove,
        joinBelow: joinBelow,
      ),
      (
        scale: MediaQuery.textScalerOf(context),
        direction: Directionality.of(context),
        locale: Localizations.maybeLocaleOf(context),
      ),
      desktop: desktop,
      textSize: prefs.messageTextSize,
      cornerRadius: prefs.bubbleRadius,
      alignLeftWide: prefs.alignMessagesLeftWide,
      forceAlignLeft: forceAlignLeft,
      tail: joinBelow ? null : tail,
    );
  }

  @override
  RenderMessageBubble createRenderObject(BuildContext context) {
    final palette = TgTheme.of(context);
    final desktopColors = desktop
        ? palette.desktopBubbles(data.outgoing)
        : null;
    final colors =
        desktopColors?.bubble ??
        (data.outgoing ? palette.chat.outgoing : palette.chat.incoming);
    final wallpaper = ChatWallpaper.gradientOf(context);
    final hasSurface = colors.gradient != null && wallpaper != null;
    final hasKeyboardWallpaper =
        actions.isNotEmpty && !desktop && wallpaper != null;
    final box = RenderMessageBubble(
      repaintBoundary: !hasSurface && !hasKeyboardWallpaper,
    );
    _configure(context, box);
    box.finishInitialConfigure();
    return box;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderMessageBubble renderObject,
  ) => _configure(context, renderObject);
}
