import 'dart:ui' as ui;
import '../../../ui/controls/editable_text.dart';

import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';

enum AttachSheetTab { gallery, video, file }

/// 对照 Telegram Android 13.3.1 `ChatAttachAlert` 底部悬浮毛玻璃胶囊切换栏与多选发送栏。
class AttachBottomBar extends StatelessWidget {
  const AttachBottomBar({
    required this.strings,
    required this.tab,
    required this.selectedCount,
    required this.exporting,
    required this.onSelectTab,
    required this.onSend,
    required this.onClearSelection,
    this.captionController,
    this.captionFocus,
    super.key,
  });

  final Strings strings;
  final AttachSheetTab tab;
  final int selectedCount;
  final bool exporting;
  final ValueChanged<AttachSheetTab> onSelectTab;
  final VoidCallback onSend;
  final VoidCallback onClearSelection;
  final TextEditingController? captionController;
  final FocusNode? captionFocus;

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final dark = p.brightness == Brightness.dark;
    final glassFill = dark ? const Color(0xd81b2530) : const Color(0xebffffff);
    final border = dark ? const Color(0x26ffffff) : const Color(0x1f000000);

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(30),
          child: BackdropFilter(
            filter: ui.ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: glassFill,
                borderRadius: BorderRadius.circular(30),
                border: Border.all(color: border, width: 0.8),
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x30000000),
                    blurRadius: 16,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: selectedCount > 0 || exporting
                  ? _buildSelectionColumn(p)
                  : SizedBox(height: 60, child: _buildTabsBar(p, dark)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSelectionColumn(TgPalette p) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (captionController != null && captionFocus != null)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: p.groupedSurface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: ValueListenableBuilder<TextEditingValue>(
                valueListenable: captionController!,
                builder: (_, val, _) => Stack(
                  alignment: AlignmentDirectional.centerStart,
                  children: [
                    if (val.text.isEmpty)
                      IgnorePointer(
                        child: Text(
                          strings('addCaption'),
                          style: Tg.text(14, color: p.secondaryText),
                        ),
                      ),
                    TgEditableText(
                      controller: captionController!,
                      focusNode: captionFocus!,
                      maxLines: 3,
                      minLines: 1,
                      style: Tg.text(14, color: p.primaryText),
                      cursorColor: p.accentText,
                      backgroundCursorColor: p.divider,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      SizedBox(height: 58, child: _buildSelectionBar(p)),
    ],
  );

  Widget _buildSelectionBar(TgPalette p) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 10),
    child: Row(
      children: [
        TgButton(
          label: strings('cancel'),
          radius: 22,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          onPressed: exporting ? null : onClearSelection,
          child: Text(
            strings('cancel'),
            style: Tg.text(14, color: p.secondaryText, weight: FontWeight.w500),
          ),
        ),
        Expanded(
          child: Text(
            strings('attachSelectedCount').replaceFirst(
              '{count}',
              '$selectedCount',
            ),
            textAlign: TextAlign.center,
            style: Tg.text(14.5, color: p.primaryText, weight: FontWeight.w600),
          ),
        ),
        if (exporting)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 14),
            child: TgProgress(),
          )
        else
          DecoratedBox(
            decoration: BoxDecoration(
              color: p.accentText,
              borderRadius: BorderRadius.circular(22),
            ),
            child: TgButton(
              key: const ValueKey('attach_sheet_send'),
              label: strings('send'),
              radius: 22,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              onPressed: onSend,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const TgIcon('msg_send', size: 18, color: Color(0xffffffff)),
                  const SizedBox(width: 6),
                  Text(
                    '${strings('send')} ($selectedCount)',
                    style: Tg.text(
                      14,
                      color: const Color(0xffffffff),
                      weight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );

  Widget _buildTabsBar(TgPalette p, bool dark) {
    final items = <(AttachSheetTab, String, String)>[
      (AttachSheetTab.gallery, 'msg_gallery', strings('attachTabGallery')),
      (AttachSheetTab.video, 'msg_video', strings('attachTabVideo')),
      (AttachSheetTab.file, 'msg_input_attach2', strings('attachTabFile')),
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
      child: Row(
        children: [
          for (final (kind, icon, label) in items)
            Expanded(
              child: _TabPill(
                key: ValueKey('attach_tab_${kind.name}'),
                icon: icon,
                label: label,
                active: tab == kind,
                accent: p.accentText,
                muted: p.secondaryText,
                dark: dark,
                onTap: () => onSelectTab(kind),
              ),
            ),
        ],
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.icon,
    required this.label,
    required this.active,
    required this.accent,
    required this.muted,
    required this.dark,
    required this.onTap,
    super.key,
  });

  final String icon, label;
  final bool active, dark;
  final Color accent, muted;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = active ? accent : muted;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: active
            ? accent.withValues(alpha: dark ? 0.22 : 0.12)
            : const Color(0x00000000),
        borderRadius: BorderRadius.circular(25),
      ),
      child: TgButton(
        label: label,
        radius: 25,
        padding: EdgeInsets.zero,
        onPressed: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            TgIcon(icon, size: 22, color: fg),
            const SizedBox(height: 2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Tg.text(
                11,
                color: fg,
                weight: active ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
