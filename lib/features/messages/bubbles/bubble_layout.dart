import 'dart:math' as math;
import 'package:flutter/painting.dart';
import '../../../ui/desktop/desktop_chat_metrics.dart';
import '../../../ui/painting/desktop_text.dart';
import '../../../ui/painting/text_layout.dart';
import '../../../ui/theme/theme.dart';
import 'bubble_markdown.dart';
import 'bubble_outline.dart';

typedef BubbleData = ({
  String body,
  String? markdown,
  String sender,
  String role,
  bool rolePill,
  String quote,
  bool hasQuoteImage,
  String time,
  bool outgoing,
  bool pending,
  bool group,
  bool dimmed,
  bool joinAbove,
  bool joinBelow,
  ({bool frame, double? aspect, double? fixedWidth})? media,
});

typedef BubbleLayout = ({
  double height,
  Offset text,
  Offset sender,
  Rect? role,
  Rect? quote,
  Rect? media,
  Offset time,
  Path? android,
  RRect? desktop,
  bool right,
  List<BubbleLinkRange> links,
});

const _side = 11.0, _top = 7.0, _bottom = 5.0, _gap = 8.0;

Size? _mediaSize(BubbleData data, double available) {
  final media = data.media;
  if (media == null || available < 1) return null;
  if (!media.frame) {
    return Size(math.min(available, media.fixedWidth ?? 268), 46);
  }
  final ratio = (media.aspect ?? 1.5).clamp(.56, 2.5);
  final width = math.min(available, math.min(340.0, 294 * ratio));
  return Size(width, width / ratio);
}

const _rolePillPadX = 5.5;
const _rolePillPadY = 1.5;

double _roleWidth(
  BubbleData data,
  CellEnvironment env,
  TgTextLayout role,
  double maxText,
  double fontSize,
) {
  if (data.role.isEmpty || data.sender.isEmpty || maxText < 42) return 0;
  final padX = data.rolePill ? _rolePillPadX * 2 : 0.0;
  final maxRole = math.max(12.0, maxText * .44 - 8 - padX);
  role.layout(
    data.role,
    Tg.text(
      fontSize,
      weight: data.rolePill ? FontWeight.w600 : FontWeight.w500,
    ),
    env,
    maxRole,
  );
  return role.width + padX + 8;
}

Rect? _roleBox(
  double width,
  double trailing,
  double y,
  double senderHeight,
  TgTextLayout role,
  TextDirection direction,
  double leading, {
  bool pill = false,
}) {
  if (width == 0) return null;
  final boxW = width - 8;
  final boxH = pill ? role.height + _rolePillPadY * 2 : role.height;
  return Rect.fromLTWH(
    direction == TextDirection.ltr ? trailing - boxW : leading,
    y + (senderHeight - boxH) / 2,
    boxW,
    boxH,
  );
}

/// Android 沿用窄气泡的最大宽度和独立的时间字号。
const double quoteThumbSize = 32.0;
const double quoteThumbGap = 7.0;
const double quoteThumbTotal = quoteThumbSize + quoteThumbGap;

(String, String) _splitQuote(String raw, {bool hasImage = false}) {
  final trimmed = raw.trim();
  for (final sep in const [': ', '：', ':']) {
    final i = trimmed.indexOf(sep);
    if (i > 0 && i < 40) {
      final title = trimmed.substring(0, i).trim();
      final body = trimmed.substring(i + sep.length).trim();
      if (body.isNotEmpty) return (title, body);
      if (hasImage && title.isNotEmpty) return (title, '图片');
    }
  }
  if (hasImage && trimmed.isEmpty) return ('', '图片');
  return ('', trimmed);
}

void _layoutQuote(
  String raw,
  TextStyle baseStyle,
  Color accentColor,
  Color bodyColor,
  Color codeBg,
  CellEnvironment env,
  double maxWidth,
  TgTextLayout quote, {
  bool hasImage = false,
}) {
  final (title, body) = _splitQuote(raw, hasImage: hasImage);
  final bodyStyle = baseStyle.copyWith(color: bodyColor);
  final bodySpan = buildInlineMarkdownSpan(
    body,
    bodyStyle,
    linkColor: accentColor,
    codeBackground: codeBg,
  );
  final span = title.isEmpty
      ? bodySpan
      : TextSpan(
          style: bodyStyle,
          children: [
            TextSpan(
              text: '$title\n',
              style: baseStyle.copyWith(
                color: accentColor,
                fontWeight: FontWeight.w600,
              ),
            ),
            bodySpan,
          ],
        );
  quote.layoutRich(
    '$raw|${accentColor.toARGB32()}|${bodyColor.toARGB32()}|${codeBg.toARGB32()}',
    span,
    baseStyle,
    env,
    maxWidth,
  );
}

List<BubbleLinkRange> _layoutBubbleBody(
  BubbleData data,
  TextStyle baseStyle,
  CellEnvironment env,
  double maxText,
  TgTextLayout body, {
  required Color linkColor,
  required Color codeBg,
}) {
  if (data.media != null) {
    body.layout('', baseStyle, env, maxText);
    return const [];
  }
  final mdSource = data.markdown;
  if (mdSource != null && mdSource.isNotEmpty) {
    final doc = buildBubbleMarkdownDocument(
      mdSource,
      baseStyle,
      linkColor: linkColor,
      codeBackground: codeBg,
    );
    body.layoutRich(
      'md|$mdSource|${linkColor.toARGB32()}|${codeBg.toARGB32()}',
      doc.span,
      baseStyle,
      env,
      maxText,
    );
    return doc.links;
  }
  final doc = buildPlainTextLinksDocument(
    data.body,
    baseStyle,
    linkColor: linkColor,
  );
  if (doc.links.isNotEmpty) {
    body.layoutRich(
      'txt|${data.body}|${linkColor.toARGB32()}',
      doc.span,
      baseStyle,
      env,
      maxText,
    );
    return doc.links;
  }
  body.layout(data.body, baseStyle, env, maxText);
  return const [];
}

BubbleLayout measureAndroidBubble(
  BubbleData data,
  CellEnvironment env,
  double width,
  TgTextLayout body,
  TgTextLayout sender,
  TgTextLayout time,
  TgTextLayout role,
  TgTextLayout quote, {
  required Color bodyColor,
  required Color linkColor,
  required Color codeBg,
  double textSize = 16.0,
  double cornerRadius = 16.0,
}) {
  final groupAvatarInset = data.group && !data.outgoing ? 42.0 : 0.0;
  final maxText = math.max(
    0.0,
    math.min(width - 40.0 - groupAvatarInset, width * .84 - _side * 2 - groupAvatarInset),
  );
  final hasSender = data.sender.isNotEmpty;
  final roleWidth = _roleWidth(data, env, role, maxText, 12);
  sender.layout(
    data.sender,
    Tg.text(14, weight: FontWeight.w500),
    env,
    maxText - roleWidth,
  );
  final hasQuote = (data.quote.isNotEmpty || data.hasQuoteImage) && maxText > 24;
  final quoteThumbInset = data.hasQuoteImage ? quoteThumbTotal : 0.0;
  if (hasQuote) {
    _layoutQuote(
      data.quote,
      Tg.text(13),
      linkColor,
      bodyColor,
      codeBg,
      env,
      math.max(0, maxText - 16 - quoteThumbInset),
      quote,
      hasImage: data.hasQuoteImage,
    );
  }
  final quoteHeight = hasQuote
      ? math.max(quote.height + 10.0, data.hasQuoteImage ? quoteThumbSize + 8.0 : 0.0)
      : 0.0;
  final quoteWidth = hasQuote
      ? math.min(maxText, quote.width + 16.0 + quoteThumbInset)
      : 0.0;
  time.layout(data.time, Tg.text(12), env, maxText);
  final checkSpace = data.outgoing && data.pending && !data.dimmed ? 16.0 : 0.0;
  final stampWidth = time.width + checkSpace;
  final links = _layoutBubbleBody(data, Tg.text(textSize, color: bodyColor), env, maxText, body, linkColor: linkColor, codeBg: codeBg);
  final media = _mediaSize(data, maxText);
  final lines = media == null ? body.lines : const <LineMetrics>[];
  final lastLine = lines.isEmpty ? 0.0 : lines.last.width;
  // 从右向左书写时，时间另起一行，避免与文字重叠。
  final inline =
      media == null &&
      env.direction == TextDirection.ltr &&
      (lines.isEmpty || lines.last.left < 1) &&
      lastLine + _gap + stampWidth <= maxText;
  final textWidth = math.max(
    math.max(
      math.max(media?.width ?? body.width, sender.width + roleWidth),
      quoteWidth,
    ),
    inline ? lastLine + _gap + stampWidth : stampWidth,
  );
  final isFrame = data.media?.frame == true && media != null;
  final sidePad = isFrame ? 2.0 : _side;
  final topPad = isFrame && !hasSender && !hasQuote ? 2.0 : _top;
  final bottomPad = isFrame ? 2.0 : _bottom;
  final bubbleWidth = math.min(
    width,
    math.max(
      textWidth + sidePad * 2,
      (hasSender ? sender.width + roleWidth : 0.0) + _side * 2,
    ),
  );
  final x = data.outgoing
      ? math.max(0.0, width - bubbleWidth - 12.0)
      : math.min(
          (groupAvatarInset > 0 ? 8.0 + groupAvatarInset : 12.0),
          math.max(0.0, width - bubbleWidth),
        );
  final y = data.joinAbove ? 1.0 : 3.0;
  final quoteY = y + topPad + (hasSender ? sender.height + 4 : 0);
  final textY = quoteY + (hasQuote ? quoteHeight + 5 : 0);
  final mediaRect = media == null
      ? null
      : Rect.fromLTWH(
          x + sidePad,
          textY,
          isFrame ? bubbleWidth - sidePad * 2 : media.width,
          media.height,
        );
  final bodyEnd = textY + (media?.height ?? body.height);
  final timeY = isFrame
      ? bodyEnd - time.height - 6
      : inline
      ? math.max(textY, bodyEnd - time.height + 1)
      : bodyEnd + 1;
  final bottom = math.max(bodyEnd, timeY + time.height) + bottomPad;
  return (
    height: bottom + (data.joinBelow ? 1 : 3),
    text: Offset(x + _side, textY),
    media: mediaRect,
    sender: Offset(
      x + _side + (env.direction == TextDirection.rtl ? roleWidth : 0),
      y + _top,
    ),
    role: _roleBox(
      roleWidth,
      x + bubbleWidth - _side,
      y + _top,
      sender.height,
      role,
      env.direction,
      x + _side,
      pill: data.rolePill,
    ),
    quote: hasQuote
        ? Rect.fromLTWH(x + _side, quoteY, bubbleWidth - _side * 2, quoteHeight)
        : null,
    time: Offset(
      isFrame
          ? mediaRect!.right - stampWidth - 8
          : x + bubbleWidth - _side - stampWidth,
      timeY,
    ),
    android: bubbleOutline(
      Rect.fromLTRB(x, y, x + bubbleWidth, bottom),
      outgoing: data.outgoing,
      joinedAbove: data.joinAbove,
      joinedBelow: data.joinBelow,
      cornerRadius: cornerRadius + 1.0,
    ),
    desktop: null,
    right: false,
    links: links,
  );
}

final _desktopText = tgDesktopText(13, const Color(0xff000000));
final _desktopName = tgDesktopText(13, const Color(0xff000000), semibold: true);

/// 桌面时间占据正文末行的预留区，放不下时只补足时间所需的高度。
BubbleLayout measureDesktopBubble(
  BubbleData data,
  CellEnvironment env,
  double width,
  TgTextLayout body,
  TgTextLayout sender,
  TgTextLayout time,
  TgTextLayout role,
  TgTextLayout quote, {
  required Color bodyColor,
  required Color linkColor,
  required Color codeBg,
  double textSize = 16.0,
  double cornerRadius = 16.0,
  bool alignLeftWide = false,
  bool forceAlignLeft = false,
}) {
  const pad = 11.0, vertical = 8.0, dateDx = 2.0, dateDy = 5.0;
  const maxWidth = TgDesktopChatMetrics.messageMaxWidth;
  const left = TgDesktopChatMetrics.messageLeft;
  const avatarSkip = TgDesktopChatMetrics.avatarSkip;
  // 遵循 Telegram Desktop 样式：右侧发出消息贴近右边距（16px），不再多留头像位宽。
  const rightEdgeMargin = left;
  final wide = forceAlignLeft || (alignLeftWide && width >= TgDesktopChatMetrics.wideThreshold);
  final right = data.outgoing && !wide;
  final hasAvatar = wide || TgDesktopChatMetrics.usesAvatar(
    width,
    group: data.group,
    outgoing: data.outgoing,
    alignLeftWide: alignLeftWide,
  );
  final available = math.max(0.0, width - left - (left + avatarSkip));
  final maxText = math.max(0.0, math.min(available, maxWidth) - 2 * pad);
  final roleWidth = _roleWidth(data, env, role, maxText, 11);
  sender.layout(data.sender, _desktopName, env, maxText - roleWidth);
  final hasQuote = (data.quote.isNotEmpty || data.hasQuoteImage) && maxText > 24;
  final quoteThumbInset = data.hasQuoteImage ? quoteThumbTotal : 0.0;
  if (hasQuote) {
    _layoutQuote(
      data.quote,
      _desktopText,
      linkColor,
      bodyColor,
      codeBg,
      env,
      math.max(0, maxText - 16 - quoteThumbInset),
      quote,
      hasImage: data.hasQuoteImage,
    );
  }
  final quoteHeight = hasQuote
      ? math.max(quote.height + 8.0, data.hasQuoteImage ? quoteThumbSize + 8.0 : 0.0)
      : 0.0;
  final quoteWidth = hasQuote
      ? math.min(maxText, quote.width + 16.0 + quoteThumbInset)
      : 0.0;
  time.layout(data.time, _desktopText, env, maxText);
  final checkSpace = data.outgoing && data.pending && !data.dimmed ? 16.0 : 0.0;
  final stampWidth = time.width + checkSpace;
  final links = _layoutBubbleBody(data, tgDesktopText(math.max(11.0, textSize - 3.0), bodyColor), env, maxText, body, linkColor: linkColor, codeBg: codeBg);
  final media = _mediaSize(data, maxText);
  final lines = media == null ? body.lines : const <LineMetrics>[];
  final lastLine = lines.isEmpty ? 0.0 : lines.last.width;
  final skip = 12.0 + stampWidth - dateDx;
  final inline =
      media == null &&
      env.direction == TextDirection.ltr &&
      (lines.isEmpty || lines.last.left < 1) &&
      lastLine + skip <= maxText;
  final contentWidth = math.max(
    math.max(
      math.max(media?.width ?? body.width, sender.width + roleWidth),
      quoteWidth,
    ),
    inline ? lastLine + skip : stampWidth,
  );
  final isFrame = data.media?.frame == true && media != null;
  final sidePad = isFrame ? 2.0 : pad;
  final topPad = isFrame && data.sender.isEmpty && !hasQuote ? 2.0 : vertical;
  final bottomPad = isFrame ? 2.0 : vertical;
  final bubbleWidth = math.min(
    available,
    math.max(
      contentWidth.ceil() + 2 * sidePad,
      (data.sender.isEmpty ? 0.0 : sender.width + roleWidth) + 2 * pad,
    ),
  );
  final x = right
      ? math.max(left, width - rightEdgeMargin - bubbleWidth)
      : left + (hasAvatar ? avatarSkip : 0);
  final y = TgDesktopChatMetrics.messageTop(data.joinAbove);
  final quoteY = y + topPad + (data.sender.isEmpty ? 0.0 : sender.height + 4);
  final textY = quoteY + (hasQuote ? quoteHeight + 5 : 0);
  final mediaRect = media == null
      ? null
      : Rect.fromLTWH(
          x + sidePad,
          textY,
          isFrame ? bubbleWidth - sidePad * 2 : media.width,
          media.height,
        );
  final bodyEnd = textY + (media?.height ?? body.height);
  final extra = inline || isFrame
      ? 0.0
      : math.max(0.0, time.height - dateDy);
  final bottom = bodyEnd + extra + bottomPad;
  final large = Radius.circular(cornerRadius), small = Radius.circular(math.min(6.0, cornerRadius));
  final top = data.joinAbove ? small : large;
  final lower = data.joinBelow ? small : Radius.zero;
  return (
    height: bottom + TgDesktopChatMetrics.messageBottom,
    text: Offset(x + pad, textY),
    media: mediaRect,
    sender: Offset(
      x + pad + (env.direction == TextDirection.rtl ? roleWidth : 0),
      y + vertical,
    ),
    role: _roleBox(
      roleWidth,
      x + bubbleWidth - pad,
      y + vertical,
      sender.height,
      role,
      env.direction,
      x + pad,
      pill: data.rolePill,
    ),
    quote: hasQuote
        ? Rect.fromLTWH(x + pad, quoteY, bubbleWidth - pad * 2, quoteHeight)
        : null,
    time: Offset(
      isFrame
          ? mediaRect!.right - stampWidth - 8
          : x + bubbleWidth - pad + dateDx - stampWidth,
      isFrame
          ? bodyEnd - time.height - 6
          : bottom - vertical + dateDy - time.height,
    ),
    android: null,
    desktop: RRect.fromRectAndCorners(
      Rect.fromLTRB(x, y, x + bubbleWidth, bottom),
      topLeft: right ? large : top,
      topRight: right ? top : large,
      bottomLeft: right ? large : lower,
      bottomRight: right ? lower : large,
    ).scaleRadii(),
    right: right,
    links: links,
  );
}
