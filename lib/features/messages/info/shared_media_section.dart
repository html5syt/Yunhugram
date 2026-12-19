import 'package:flutter/widgets.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/controls/detail_row.dart';
import '../../../ui/theme/theme.dart';
import '../attachment_kind.dart';
import '../media/page.dart';
import '../media/photo.dart';
import '../message.dart';
import '../video/viewer.dart';
import '../../../ui/toast.dart';

/// 复刻 Telegram 聊天资料页下方的共享媒体分类面板（图片、视频、文件、语音、链接）。
class SharedMediaSection extends StatefulWidget {
  const SharedMediaSection({
    required this.messages,
    required this.strings,
    super.key,
  });

  final List<ChatMessage> messages;
  final Strings strings;

  @override
  State<SharedMediaSection> createState() => _SharedMediaSectionState();
}

class _SharedMediaSectionState extends State<SharedMediaSection> {
  static final _linkPattern = RegExp(r'https?://[^\s<>()]+');
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    final tabs = [
      s('sharedPhotos'),
      s('sharedVideos'),
      s('sharedFiles'),
      s('sharedVoice'),
      s('sharedLinks'),
    ];
    return ColoredBox(
      color: palette.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 44,
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              itemCount: tabs.length,
              itemBuilder: (_, i) {
                final active = i == _tab;
                return TgButton(
                  onPressed: () => setState(() => _tab = i),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        tabs[i],
                        style: Tg.text(
                          14,
                          color: active
                              ? palette.accentText
                              : palette.secondaryText,
                          weight: active ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                      const SizedBox(height: 6),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 160),
                        height: 2.5,
                        width: active ? 24 : 0,
                        decoration: BoxDecoration(
                          color: palette.accentText,
                          borderRadius: BorderRadius.circular(1.5),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
          ColoredBox(color: palette.divider, child: const SizedBox(height: 0.5)),
          _content(context, palette, s),
        ],
      ),
    );
  }

  Widget _content(BuildContext context, TgPalette palette, Strings s) {
    final active = [for (final m in widget.messages) if (!m.recalled) m];
    if (_tab == 0) {
      final photos = [
        for (final m in active)
          if (m.media?.kind == ChatAttachmentKind.image &&
              m.media?.uri != null)
            m,
      ];
      if (photos.isEmpty) return _empty(palette, s);
      return GridView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(2),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 3,
          mainAxisSpacing: 2,
          crossAxisSpacing: 2,
        ),
        itemCount: photos.length,
        itemBuilder: (context, i) {
          final m = photos[i];
          return GestureDetector(
            onTap: () => openChatMedia(
              context,
              s,
              m.media!,
              details: (sender: m.sender, sentAt: m.sentAt),
              gallery: [
                for (final item in photos)
                  (
                    media: item.media!,
                    sender: item.sender,
                    sentAt: item.sentAt,
                  ),
              ],
              initialIndex: i,
            ),
            child: Image(
              image: ResizeImage(
                ChatPhoto(m.media!.uri!),
                width: 240,
                height: 240,
                policy: ResizeImagePolicy.fit,
              ),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => ColoredBox(color: palette.groupedSurface),
            ),
          );
        },
      );
    }
    if (_tab == 1) {
      final videos = [
        for (final m in active)
          if (m.media?.kind == ChatAttachmentKind.video &&
              m.media?.uri != null)
            m,
      ];
      if (videos.isEmpty) return _empty(palette, s);
      return Column(
        children: [
          for (final m in videos)
            TgDetailRow(
              title: m.media!.name.isEmpty
                  ? s('attachmentVideo')
                  : m.media!.name,
              subtitle: '${m.sender}  ${m.time}',
              divider: true,
              onTap: () => openChatVideo(context, s, m.media!),
            ),
        ],
      );
    }
    if (_tab == 2 || _tab == 3) {
      final kind = _tab == 2
          ? ChatAttachmentKind.file
          : ChatAttachmentKind.audio;
      final docs = [
        for (final m in active)
          if (m.media?.kind == kind && m.media?.uri != null) m,
      ];
      if (docs.isEmpty) return _empty(palette, s);
      return Column(
        children: [
          for (final m in docs)
            TgDetailRow(
              title: m.media!.name.isNotEmpty
                  ? m.media!.name
                  : s(kind.label),
              subtitle: kind == ChatAttachmentKind.file && m.media!.bytes > 0
                  ? chatMediaSize(m.media!.bytes)
                  : '${m.sender}  ${m.time}',
              divider: true,
              onTap: () => openChatMedia(
                context,
                s,
                m.media!,
                details: (sender: m.sender, sentAt: m.sentAt),
              ),
            ),
        ],
      );
    }
    final links = <(String, ChatMessage)>[];
    for (final m in active) {
      final raw = m.markdown ?? m.text;
      for (final match in _linkPattern.allMatches(raw)) {
        links.add((match.group(0)!, m));
      }
    }
    if (links.isEmpty) return _empty(palette, s);
    return Column(
      children: [
        for (final (url, m) in links)
          TgDetailRow(
            title: url,
            subtitle: '${m.sender}  ${m.time}',
            divider: true,
            onTap: () async {
              final uri = Uri.tryParse(url);
              if (uri == null) return;
              if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
                  context.mounted) {
                showTgToast(context, s('openChatLinkFailed'), error: true);
              }
            },
          ),
      ],
    );
  }

  Widget _empty(TgPalette palette, Strings s) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 28),
    child: Center(
      child: Text(
        s('sharedEmpty'),
        style: Tg.text(14, color: palette.secondaryText),
      ),
    ),
  );
}
