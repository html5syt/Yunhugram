part of 'page.dart';

/// 三个等宽入口共用图标与文字基线。
class _ProfileActions extends StatelessWidget {
  const _ProfileActions({
    required this.photo,
    required this.edit,
    required this.settings,
    required this.photoIcon,
    this.onPhoto,
    this.onEdit,
    required this.onSettings,
  });
  final String photo, edit, settings;
  final Widget photoIcon;
  final VoidCallback? onPhoto, onEdit;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 2),
      child: Row(
        children: [
          Expanded(child: _action(palette, photo, photoIcon, onPhoto)),
          const SizedBox(width: 8),
          Expanded(
            child: _action(
              palette,
              edit,
              TgIcon('group_edit_profile', color: palette.accentText),
              onEdit,
              key: const ValueKey('edit_self_profile'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _action(
              palette,
              settings,
              TgIcon('msg_settings', color: palette.accentText),
              onSettings,
              key: const ValueKey('settings'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _action(
    TgPalette palette,
    String text,
    Widget icon,
    VoidCallback? tap, {
    Key? key,
  }) => DecoratedBox(
    decoration: BoxDecoration(
      color: palette.surface,
      borderRadius: BorderRadius.circular(14),
    ),
    child: TgButton(
      key: key,
      label: text,
      radius: 14,
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
      onPressed: tap,
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(dimension: 26, child: Center(child: icon)),
            const SizedBox(height: 4),
            Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Tg.text(13, color: palette.accentText),
            ),
          ],
        ),
      ),
    ),
  );
}

class _ProfileCard extends StatelessWidget {
  const _ProfileCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: Column(children: children),
    ),
  );
}
