import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/theme/theme.dart';

/// 共用资料头像与身份信息；移动端滚动时只更新绘制位置。
class ProfileHeading extends StatelessWidget {
  const ProfileHeading({
    required this.user,
    required this.strings,
    this.scroll,
    super.key,
  });
  static const expandedHeight = 212.0;
  static const _avatarSize = 138.0;
  final Map<String, dynamic> user;
  final Strings strings;
  final ScrollController? scroll;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final name = user['name'] as String;
    final id = user['id'] as String;
    final avatar = RepaintBoundary(
      child: TgAvatar(
        id: id,
        name: name,
        url: user['avatarUrl'] as String,
        size: _avatarSize,
      ),
    );
    final title = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Text(
            name,
            key: const ValueKey('profile_name'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Tg.text(
              19.6,
              color: palette.primaryText,
              weight: FontWeight.w700,
            ),
          ),
        ),
        if (user['isVip'] == true)
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 5),
            child: Semantics(
              label: strings('membership'),
              child: TgIcon(
                'msg_premium_prolfilestar',
                size: 20,
                color: palette.accentText,
              ),
            ),
          ),
      ],
    );
    final subtitle = Text(
      '${strings('accountId')} $id',
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: Tg.text(13.5, color: palette.secondaryText),
    );
    if (scroll case final motion?) {
      return IgnorePointer(
        child: CustomPaint(
          painter: _HeadingSurface(motion, palette.surface),
          child: _HeadingFlow(
            scroll: motion,
            children: [avatar, title, subtitle],
          ),
        ),
      );
    }
    return ColoredBox(
      color: palette.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(23, 4, 23, 18),
        child: Column(
          children: [
            avatar,
            const SizedBox(height: 10),
            title,
            const SizedBox(height: 4),
            subtitle,
          ],
        ),
      ),
    );
  }
}

double _openFraction(ScrollController scroll) => !scroll.hasClients
    ? 1
    : (1 - scroll.offset / ProfileHeading.expandedHeight).clamp(0.0, 1.0);

class _HeadingSurface extends CustomPainter {
  _HeadingSurface(this.scroll, this.color) : super(repaint: scroll);
  final ScrollController scroll;
  final Color color;
  final _paint = Paint();

  @override
  void paint(Canvas canvas, Size size) => canvas.drawRect(
    Rect.fromLTWH(
      0,
      0,
      size.width,
      Tg.barHeight + _openFraction(scroll) * ProfileHeading.expandedHeight,
    ),
    _paint..color = color,
  );

  @override
  bool shouldRepaint(_HeadingSurface oldDelegate) =>
      oldDelegate.scroll != scroll || oldDelegate.color != color;
}

/// 仅在文字进入顶栏时重新排版，展开时长昵称使用完整宽度。
class _HeadingFlow extends StatefulWidget {
  const _HeadingFlow({required this.scroll, required this.children});
  final ScrollController scroll;
  final List<Widget> children;

  @override
  State<_HeadingFlow> createState() => _HeadingFlowState();
}

class _HeadingFlowState extends State<_HeadingFlow> {
  late bool _compact = _isCompact;
  bool get _isCompact => _openFraction(widget.scroll) < .52;

  @override
  void initState() {
    super.initState();
    widget.scroll.addListener(_updateWidth);
  }

  @override
  void didUpdateWidget(covariant _HeadingFlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scroll == widget.scroll) return;
    oldWidget.scroll.removeListener(_updateWidth);
    widget.scroll.addListener(_updateWidth);
    _compact = _isCompact;
  }

  @override
  void dispose() {
    widget.scroll.removeListener(_updateWidth);
    super.dispose();
  }

  void _updateWidth() {
    final compact = _isCompact;
    if (compact != _compact) setState(() => _compact = compact);
  }

  @override
  Widget build(BuildContext context) => Flow(
    delegate: _HeadingMotion(widget.scroll, compact: _compact),
    children: widget.children,
  );
}

class _HeadingMotion extends FlowDelegate {
  _HeadingMotion(this.scroll, {required this.compact}) : super(repaint: scroll);
  final ScrollController scroll;
  final bool compact;

  @override
  Size getSize(BoxConstraints constraints) =>
      Size(constraints.maxWidth, Tg.barHeight + ProfileHeading.expandedHeight);

  @override
  BoxConstraints getConstraintsForChild(int index, BoxConstraints constraints) {
    if (index == 0) return const BoxConstraints();
    final width = constraints.maxWidth;
    // 标题居中，两侧预留二维码、设置和更多按钮的位置。
    final edge = compact
        ? (width < 280 ? width * .32 : 100.0)
        : (width < 44 ? 0.0 : 22.0);
    return BoxConstraints(maxWidth: width - 2 * edge);
  }

  @override
  void paintChildren(FlowPaintingContext context) {
    final open = _openFraction(scroll);
    final avatarProgress = (open * 3 - 2).clamp(0.0, 1.0);
    final avatarSize = 24 + 72 * open + 42 * avatarProgress;
    const hiddenAvatarTop = -29 - 12;
    final avatarTop =
        hiddenAvatarTop + (Tg.barHeight - 21 - hiddenAvatarTop) * open;
    final avatar = avatarTop + avatarSize / 2;
    final avatarBase = Tg.barHeight / 2 - 21 + Tg.barHeight / 2 * open;
    final textBase = avatarBase + (avatarSize + 8) * open;
    _paintAt(context, 0, avatar, avatarSize / ProfileHeading._avatarSize);
    _paintAt(context, 1, textBase + 15 + 7 * open, (1 + .12 * open) / 1.12);
    _paintAt(context, 2, textBase + 34 + 11 * open, 1);
  }

  void _paintAt(
    FlowPaintingContext context,
    int index,
    double y,
    double scale,
  ) {
    final size = context.getChildSize(index)!;
    context.paintChild(
      index,
      transform: Matrix4.diagonal3Values(scale, scale, 1)
        ..setTranslationRaw(
          (context.size.width - size.width * scale) / 2,
          y - size.height * scale / 2,
          0,
        ),
    );
  }

  @override
  bool shouldRepaint(_HeadingMotion oldDelegate) =>
      oldDelegate.scroll != scroll;
}
