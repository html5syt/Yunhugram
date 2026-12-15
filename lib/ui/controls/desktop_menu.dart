part of 'menu.dart';

const _desktopMenuPadding = 5.0;
const _desktopMenuRadius = BorderRadius.all(Radius.circular(8));
const _desktopMenuTrailing = 17.0;

class _DesktopMenuRoute extends RawDialogRoute<String> {
  _DesktopMenuRoute(String label, this.reducedMotion, RoutePageBuilder page)
    : super(
        barrierLabel: label,
        barrierColor: const Color(0x00000000),
        transitionDuration: reducedMotion
            ? Duration.zero
            : const Duration(milliseconds: 200),
        pageBuilder: page,
      );

  final bool reducedMotion;

  @override
  Duration get reverseTransitionDuration =>
      reducedMotion ? Duration.zero : const Duration(milliseconds: 150);
}

/// 菜单边缘紧贴顶栏；窗口下方空间不足时改为向上展开。
class _DesktopMenuOverlay extends StatelessWidget {
  const _DesktopMenuOverlay({
    required this.anchor,
    required this.items,
    required this.animation,
    this.atPointer = false,
  });

  final Rect anchor;
  final List<TgMenuItem> items;
  final Animation<double> animation;
  final bool atPointer;

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    final rtl = direction == TextDirection.rtl;
    final scale = MediaQuery.textScalerOf(context);
    final media = MediaQuery.of(context);
    final rowExtent = TgDesktopActionRow.scaledHeight(scale);
    final separators = items.skip(1).where((item) => item.groupStart).length;
    final wantedHeight =
        items.length * rowExtent + separators * 9.0 + 2 * _desktopMenuPadding;
    final painter = TextPainter(
      textDirection: direction,
      textScaler: scale,
      locale: Localizations.maybeLocaleOf(context),
      maxLines: 1,
    );
    final labelStyle = tgDesktopText(
      TgDesktopActionRow.fontSize,
      const Color(0xff000000),
    );
    var wantedWidth = 156.0;
    for (final item in items) {
      painter
        ..text = TextSpan(text: item.title, style: labelStyle)
        ..layout();
      const leading = TgDesktopActionRow.textInset;
      wantedWidth = math.max(
        wantedWidth,
        leading + painter.width.ceilToDouble() + _desktopMenuTrailing,
      );
    }
    painter.dispose();
    return LayoutBuilder(
      builder: (context, constraints) {
        final start = media.padding.left;
        final end = constraints.maxWidth - media.padding.right;
        final top = media.padding.top;
        final bottom = constraints.maxHeight - media.padding.bottom;
        final width = math.min(math.min(wantedWidth, 300.0), end - start);
        final height = math.min(wantedHeight, bottom - top);
        if (width <= 0 || height <= 2 * _desktopMenuPadding) {
          return const SizedBox.shrink();
        }
        final x = atPointer
            ? (anchor.left + width <= end ? anchor.left : anchor.left - width)
            : (rtl ? anchor.left + 6 : anchor.right - 6 - width);
        final preferredY = atPointer ? anchor.top : anchor.top + 45;
        final opensUp = preferredY + height > bottom && anchor.top > top;
        final y = opensUp ? anchor.top - height : preferredY;
        return Stack(
          children: [
            Positioned(
              left: x.clamp(start, end - width).toDouble(),
              top: y.clamp(top, bottom - height).toDouble(),
              width: width,
              height: height,
              child: FadeTransition(
                opacity: animation,
                child: ClipRect(
                  clipper: _DesktopMenuReveal(animation, rtl, opensUp),
                  child: RepaintBoundary(
                    child: _DesktopMenuSurface(items: items),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 只改变显示范围，不逐帧改变菜单或文字的尺寸。
class _DesktopMenuReveal extends CustomClipper<Rect> {
  _DesktopMenuReveal(this.animation, this.rtl, this.opensUp)
    : super(reclip: animation);

  final Animation<double> animation;
  final bool rtl, opensUp;
  double _opened = 0;

  @override
  Rect getClip(Size size) {
    if (animation.status != AnimationStatus.reverse) _opened = animation.value;
    final width = size.width * (0.5 + 0.5 * math.min(_opened / 0.6, 1));
    final height = size.height * (0.3 + 0.7 * math.min(_opened / 0.9, 1));
    final left = rtl ? 0.0 : size.width - width;
    final top = opensUp ? size.height - height : 0.0;
    final rect = Rect.fromLTWH(left, top, width, height);
    const shadow = 12.0;
    return Rect.fromLTRB(
      rect.left - (rect.left == 0 ? shadow : 0),
      rect.top - (rect.top == 0 ? shadow : 0),
      rect.right + (rect.right >= size.width ? shadow : 0),
      rect.bottom + (rect.bottom >= size.height ? shadow : 0),
    );
  }

  @override
  bool shouldReclip(_DesktopMenuReveal oldClipper) =>
      animation != oldClipper.animation ||
      rtl != oldClipper.rtl ||
      opensUp != oldClipper.opensUp;
}

/// 桌面操作行共用光标、焦点和朗读；方向键只移动当前焦点。
class _DesktopMenuSurface extends StatefulWidget {
  const _DesktopMenuSurface({required this.items});
  final List<TgMenuItem> items;

  @override
  State<_DesktopMenuSurface> createState() => _DesktopMenuSurfaceState();
}

class _DesktopMenuSurfaceState extends State<_DesktopMenuSurface> {
  late final _nodes = [for (final _ in widget.items) FocusNode()];

  void _move(int delta) {
    final current = _nodes.indexWhere((node) => node.hasFocus);
    final index = current < 0
        ? (delta == 1 ? 0 : _nodes.length - 1)
        : (current + delta) % _nodes.length;
    final node = _nodes[index]..requestFocus();
    Scrollable.ensureVisible(node.context!, duration: Duration.zero);
  }

  @override
  void dispose() {
    for (final node in _nodes) {
      node.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final colors = palette.desktopMenu;
    final dark = palette.brightness == Brightness.dark;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.arrowDown): () => _move(1),
        const SingleActivator(LogicalKeyboardKey.arrowUp): () => _move(-1),
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.pop(context),
      },
      child: Focus(
        autofocus: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.fill,
            borderRadius: _desktopMenuRadius,
            border: Border.all(
              color: dark
                  ? const Color(0x1fffffff)
                  : const Color(0x14000000),
              width: 0.75,
            ),
            boxShadow: const [
              BoxShadow(
                color: Color(0x38000000),
                offset: Offset(0, 3),
                blurRadius: 12,
              ),
              BoxShadow(
                color: Color(0x1c000000),
                offset: Offset(0, 1),
                blurRadius: 3,
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: _desktopMenuRadius,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(
                vertical: _desktopMenuPadding,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (index, item) in widget.items.indexed) ...[
                    if (index > 0 && item.groupStart)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: ColoredBox(
                          color: palette.divider,
                          child: const SizedBox(height: 1),
                        ),
                      ),
                    TgDesktopActionRow(
                      title: item.title,
                      glyph:
                          item.glyph ??
                          tgMenuGlyphForIcon(item.icon, key: item.key),
                      icon:
                          (item.glyph ??
                                  tgMenuGlyphForIcon(
                                    item.icon,
                                    key: item.key,
                                  )) !=
                              null
                          ? null
                          : AssetImage(
                              item.desktopIcon == null
                                  ? 'assets/telegram/${item.icon}.webp'
                                  : item.desktopIcon!.contains('.')
                                  ? 'assets/telegram/${item.desktopIcon}'
                                  : 'assets/telegram/${item.desktopIcon}.png',
                            ),
                      ink: item.destructive
                          ? TgTheme.of(context).errorText
                          : colors.ink,
                      hotInk: item.destructive
                          ? TgTheme.of(context).errorText
                          : colors.hotInk,
                      iconColor: item.destructive
                          ? TgTheme.of(context).errorText
                          : colors.icon,
                      hotIconColor: item.destructive
                          ? TgTheme.of(context).errorText
                          : colors.hotIcon,
                      hover: colors.hover,
                      trailingInset: _desktopMenuTrailing,
                      focusNode: _nodes[index],
                      onTap: () => Navigator.pop(context, item.key),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
