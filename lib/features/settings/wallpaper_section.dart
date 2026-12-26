import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/button.dart';
import '../../ui/controls/selection_marks.dart';
import '../../ui/desktop/desktop_box.dart';
import '../../ui/dialogs.dart';
import '../../ui/platform.dart';
import '../../ui/theme/theme.dart';
import '../../ui/toast.dart';
import '../messages/attachment_kind.dart';
import 'card.dart';
import 'row.dart';

/// 复刻 Telegram Desktop 聊天设置中的「聊天壁纸」卡片（缩略图预览、从壁纸库/文件选择与宽屏消息左对齐）。
class ChatWallpaperSettingsSection extends StatefulWidget {
  const ChatWallpaperSettingsSection({
    required this.app,
    required this.strings,
    super.key,
  });

  final AppController app;
  final Strings strings;

  @override
  State<ChatWallpaperSettingsSection> createState() =>
      _ChatWallpaperSettingsSectionState();
}

class _ChatWallpaperSettingsSectionState
    extends State<ChatWallpaperSettingsSection> {
  static const _presets = <String>[
    'https://chat-img.jwznb.com/background1.webp',
    'https://chat-img.jwznb.com/background2.webp',
    'https://chat-img.jwznb.com/background3.webp',
    'https://chat-img.jwznb.com/background4.webp',
    'https://chat-img.jwznb.com/background5.webp',
    'https://chat-img.jwznb.com/background6.webp',
    'https://chat-img.jwznb.com/background7.webp',
    'https://chat-img.jwznb.com/background8.webp',
    'https://chat-img.jwznb.com/background9.webp',
  ];

  bool _busy = false;

  Future<void> _applyUrl(String url) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.app.updatePreferences(chatWallpaperUrl: url);
      if (widget.app.client != null) {
        try {
          final res = await widget.app.client!.request('setChatBackground', {
            'chatId': 'all',
            'url': url,
          });
          final synced = (res['url'] as String?) ?? url;
          if (synced != url) {
            await widget.app.updatePreferences(chatWallpaperUrl: synced);
          }
          if (mounted) {
            showTgToast(context, widget.strings('wallpaperUpdated'));
          }
        } on ClientError {
          if (mounted) {
            showTgToast(context, widget.strings('wallpaperSyncFailed'));
          }
        }
      } else if (mounted) {
        showTgToast(context, widget.strings('wallpaperUpdated'));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseFromFile() async {
    if (_busy) return;
    final picked = await openFile(
      acceptedTypeGroups: const [
        XTypeGroup(label: 'Images', extensions: ['jpg', 'jpeg', 'png', 'webp']),
      ],
    );
    if (picked == null || picked.path.isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      await widget.app.updatePreferences(chatWallpaperUrl: picked.path);
      if (widget.app.client != null) {
        try {
          final res = await widget.app.client!.request('setChatBackground', {
            'chatId': 'all',
            'path': picked.path,
          });
          final cloudUrl = (res['url'] as String?) ?? '';
          if (cloudUrl.isNotEmpty) {
            await widget.app.updatePreferences(chatWallpaperUrl: cloudUrl);
          }
          if (mounted) {
            showTgToast(context, widget.strings('wallpaperUpdated'));
          }
        } on ClientError {
          if (mounted) {
            showTgToast(context, widget.strings('wallpaperSyncFailed'));
          }
        }
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openGallery() async {
    final s = widget.strings;
    final cloudUrls = <String>{..._presets};
    if (widget.app.client != null) {
      try {
        final data = await widget.app.client!.request('getChatBackgrounds');
        final rows = data['list'];
        if (rows is List) {
          for (final item in rows) {
            if (item is Map) {
              final url = (item['imgUrl'] as String?) ?? '';
              if (url.isNotEmpty) cloudUrls.add(url);
            }
          }
        }
      } catch (_) {}
    }
    if (!mounted) return;
    final current = widget.app.preferences.chatWallpaperUrl;
    final items = cloudUrls.toList();
    Widget buildBody(BuildContext dialogContext) {
      final palette = TgTheme.of(dialogContext);
      return SizedBox(
        width: 390,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                s('chatWallpaperSection'),
                style: Tg.text(16, color: palette.primaryText, weight: FontWeight.w600),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 290,
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                    childAspectRatio: 0.72,
                  ),
                  itemCount: items.length + 1,
                  itemBuilder: (_, index) {
                    if (index == 0) {
                      return _GalleryTile(
                        selected: current.isEmpty,
                        onTap: () {
                          Navigator.pop(dialogContext);
                          unawaited(_applyUrl(''));
                        },
                        child: ColoredBox(
                          color: palette.isAmoledNight
                              ? const Color(0xff000000)
                              : palette.brightness == Brightness.dark
                              ? const Color(0xff0e1621)
                              : const Color(0xff87b489),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(6),
                              child: Text(
                                s('resetDefaultWallpaper'),
                                textAlign: TextAlign.center,
                                style: Tg.text(
                                  11.5,
                                  color: const Color(0xffffffff),
                                  weight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                    }
                    final url = items[index - 1];
                    return _GalleryTile(
                      selected: current == url,
                      onTap: () {
                        Navigator.pop(dialogContext);
                        unawaited(_applyUrl(url));
                      },
                      child: Image.network(
                        url,
                        headers: chatMediaHeaders,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => ColoredBox(color: palette.groupedSurface),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TgTextButton(
                  s('close'),
                  textColor: palette.accentText,
                  onPressed: () => Navigator.pop(dialogContext),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (tgIsDesktopLayout(context)) {
      await showTgDesktopBox<void>(
        context,
        buildBody,
        maxWidth: 400,
        shrinkWrap: true,
        label: s('chatWallpaperSection'),
      );
    } else {
      await showTgPanel<void>(context, buildBody, label: s('chatWallpaperSection'));
    }
  }

  Widget _thumbnail(TgPalette palette, String source) {
    final fallback = ColoredBox(
      color: palette.isAmoledNight
          ? const Color(0xff000000)
          : palette.brightness == Brightness.dark
          ? const Color(0xff0e1621)
          : const Color(0xff87b489),
    );
    Widget inner = fallback;
    if (source.isNotEmpty) {
      inner = source.startsWith('http://') || source.startsWith('https://')
          ? Image.network(
              source,
              headers: chatMediaHeaders,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
            )
          : Image.file(
              File(source),
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback,
            );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(10),
      child: SizedBox(
        width: 78,
        height: 78,
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: palette.divider, width: 0.6),
            borderRadius: BorderRadius.circular(10),
          ),
          child: inner,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    final prefs = widget.app.preferences;
    return SettingsSectionCard(
      header: s('chatWallpaperSection'),
      dividerIndent: 18,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
          child: Row(
            children: [
              _thumbnail(palette, prefs.chatWallpaperUrl),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TgButton(
                      onPressed: _busy ? null : _openGallery,
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
                      child: Text(
                        s('chooseFromGallery'),
                        style: Tg.text(14, color: palette.accentText, weight: FontWeight.w500),
                      ),
                    ),
                    TgButton(
                      onPressed: _busy ? null : _chooseFromFile,
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
                      child: Text(
                        s('chooseFromFile'),
                        style: Tg.text(14, color: palette.accentText, weight: FontWeight.w500),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        SettingsRow(
          leading: TgCheckboxMark(checked: prefs.alignMessagesLeftWide),
          title: s('alignMessagesLeftWide'),
          onTap: () => widget.app.updatePreferences(
            alignMessagesLeftWide: !prefs.alignMessagesLeftWide,
          ),
        ),
      ],
    );
  }
}

class _GalleryTile extends StatelessWidget {
  const _GalleryTile({
    required this.selected,
    required this.onTap,
    required this.child,
  });

  final bool selected;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    return GestureDetector(
      onTap: onTap,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: selected ? palette.accentText : palette.divider,
            width: selected ? 2.5 : 0.6,
          ),
        ),
        child: Padding(
          padding: EdgeInsets.all(selected ? 2 : 0),
          child: ClipRRect(borderRadius: BorderRadius.circular(8), child: child),
        ),
      ),
    );
  }
}
