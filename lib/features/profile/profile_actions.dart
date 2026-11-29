part of 'page.dart';

const _profileInset = 14.0;

Widget _profileActionIcon(String name, Color color) => VectorGraphic(
  loader: AssetBytesLoader('assets/telegram/outline_profile_$name.vec'),
  width: 24,
  height: 24,
  colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
);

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
      padding: const EdgeInsets.fromLTRB(_profileInset, 8, _profileInset, 12),
      child: Row(
        children: [
          Expanded(child: _action(palette, photo, photoIcon, onPhoto)),
          const SizedBox(width: _profileInset / 2),
          Expanded(
            child: _action(
              palette,
              edit,
              _profileActionIcon('edit_24', palette.accentText),
              onEdit,
              key: const ValueKey('edit_self_profile'),
            ),
          ),
          const SizedBox(width: _profileInset / 2),
          Expanded(
            child: _action(
              palette,
              settings,
              _profileActionIcon('settings', palette.accentText),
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
      borderRadius: BorderRadius.circular(16),
    ),
    child: TgButton(
      key: key,
      label: text,
      radius: 16,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      onPressed: tap,
      child: ExcludeSemantics(
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 54),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox.square(dimension: 24, child: icon),
              const SizedBox(height: 4),
              Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Tg.text(
                  11,
                  color: palette.accentText,
                  weight: FontWeight.w600,
                ),
              ),
            ],
          ),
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
    padding: const EdgeInsets.fromLTRB(_profileInset, 0, _profileInset, 12),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: ColoredBox(
        color: TgTheme.of(context).surface,
        child: Column(children: children),
      ),
    ),
  );
}
