import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../l10n/strings.dart';
import '../../ui/avatar.dart';
import '../../ui/theme/theme.dart';

/// 共用资料头像与身份信息；移动端对照 Telegram Android `ProfileActivity` 支持三段式展开与收起动画。
class ProfileHeading extends StatelessWidget {
  const ProfileHeading({
    required this.user,
    required this.strings,
    this.scroll,
    this.expand,
    this.onAvatarTap,
    this.enableHero = true,
    super.key,
  });

  static const expandedHeight = 212.0;
  static const _avatarSize = 138.0;
  static const _collapsedAvatarSize = 24.0;

  /// 计算全宽方形展开态的目标高度（竖屏下近似正方形，宽屏上限 390）。
  static double fullExpandHeight(double width) =>
      math.max(Tg.barHeight + expandedHeight, math.min(width, 390.0));

  final Map<String, dynamic> user;
  final Strings strings;
  final ScrollController? scroll;
  final Animation<double>? expand;
  final VoidCallback? onAvatarTap;
  final bool enableHero;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final name = (user['name'] as String?) ?? '';
    final id = (user['id'] as String?) ?? '';
    final avatarUrl = (user['avatarUrl'] as String?) ?? '';
    final customSub = user['subtitle'] as String?;
    final idLabel = (user['idLabel'] as String?) ?? strings('accountId');
    final subtitleText = (customSub != null && customSub.isNotEmpty)
        ? customSub
        : '$idLabel $id';
    final isVip = user['isVip'] == true;

    if (scroll case final motion?) {
      return _MobileProfileHeading(
        id: id,
        name: name,
        avatarUrl: avatarUrl,
        subtitleText: subtitleText,
        isVip: isVip,
        strings: strings,
        scroll: motion,
        expand: expand,
        onAvatarTap: onAvatarTap,
        enableHero: enableHero,
      );
    }

    return ColoredBox(
      color: palette.surface,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(23, 28, 23, 18),
        child: Column(
          children: [
            RepaintBoundary(
              child: TgAvatar(
                id: id,
                name: name,
                url: avatarUrl,
                size: _avatarSize,
              ),
            ),
            const SizedBox(height: 10),
            Row(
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
                if (isVip)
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
            ),
            const SizedBox(height: 4),
            Text(
              subtitleText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Tg.text(13.5, color: palette.secondaryText),
            ),
          ],
        ),
      ),
    );
  }
}

double _openFraction(ScrollController scroll) => scroll.positions.isEmpty
    ? 1.0
    : (1.0 - scroll.positions.first.pixels / ProfileHeading.expandedHeight)
          .clamp(0.0, 1.0);

/// 移动端三段式头像动画：收起进顶栏（含粘滞缩隐）、圆形正常态、全宽方形展开态及贝塞尔文字轨迹。
class _MobileProfileHeading extends StatefulWidget {
  const _MobileProfileHeading({
    required this.id,
    required this.name,
    required this.avatarUrl,
    required this.subtitleText,
    required this.isVip,
    required this.strings,
    required this.scroll,
    this.expand,
    this.onAvatarTap,
    this.enableHero = true,
  });

  final String id, name, avatarUrl, subtitleText;
  final bool isVip;
  final Strings strings;
  final ScrollController scroll;
  final Animation<double>? expand;
  final VoidCallback? onAvatarTap;
  final bool enableHero;

  @override
  State<_MobileProfileHeading> createState() => _MobileProfileHeadingState();
}

class _MobileProfileHeadingState extends State<_MobileProfileHeading> {
  late Listenable _repaint;

  @override
  void initState() {
    super.initState();
    _repaint = _merge();
  }

  @override
  void didUpdateWidget(_MobileProfileHeading oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scroll != widget.scroll ||
        oldWidget.expand != widget.expand) {
      _repaint = _merge();
    }
  }

  Listenable _merge() => widget.expand == null
      ? widget.scroll
      : Listenable.merge([widget.scroll, widget.expand!]);

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final fullHeight = ProfileHeading.fullExpandHeight(width);
        final baseHeight = Tg.barHeight + ProfileHeading.expandedHeight;
        final cachePx = (math.max(width, ProfileHeading._avatarSize) * dpr)
            .round()
            .clamp(256, 1440);
        final morphing = _MorphingAvatarImage(
          id: widget.id,
          name: widget.name,
          url: widget.avatarUrl,
          cachePixels: cachePx,
        );
        final avatarVisual = widget.enableHero
            ? Hero(tag: 'peer_profile_avatar_${widget.id}', child: morphing)
            : morphing;

        return AnimatedBuilder(
          animation: _repaint,
          builder: (context, _) {
            final expand = (widget.expand?.value ?? 0.0).clamp(0.0, 1.0);
            final open = expand > 0.001 ? 1.0 : _openFraction(widget.scroll);
            final pullUp = (1.0 - open).clamp(0.0, 1.0);
            final currentHeight = expand > 0.001
                ? ui.lerpDouble(baseHeight, fullHeight, expand)!
                : Tg.barHeight + open * ProfileHeading.expandedHeight;

            // 1. 头像几何：收起时按 ProfileGooeyView 缩放至 24dp 并渐隐进顶边；展开时由圆变形为全宽方形。
            final avatarProgress = (open * 3 - 2).clamp(0.0, 1.0);
            final circleSize =
                ProfileHeading._collapsedAvatarSize +
                72 * open +
                42 * avatarProgress;
            const hiddenTop = -41.0;
            final circleTop =
                hiddenTop + (Tg.barHeight - 21 - hiddenTop) * open;
            final circleLeft = (width - circleSize) / 2;

            final avatarW = ui.lerpDouble(circleSize, width, expand)!;
            final avatarH = ui.lerpDouble(circleSize, fullHeight, expand)!;
            final avatarX = ui.lerpDouble(circleLeft, 0.0, expand)!;
            final avatarY = ui.lerpDouble(circleTop, 0.0, expand)!;
            final avatarRadius = ui.lerpDouble(circleSize / 2, 0.0, expand)!;

            // 收起末端（pullUp > 0.65）模拟 ProfileGooeyView 融隐效果与轻微纵向拉扯。
            final gooeyOpacity = expand > 0.001
                ? 1.0
                : (1.0 - ((pullUp - 0.68) / 0.32).clamp(0.0, 1.0));
            final gooeyStretchY = expand > 0.001
                ? 1.0
                : 1.0 + 0.12 * math.sin(pullUp * math.pi);

            // 2. 名称与副标题位置：对照 ProfileActivity.java:6483-6498 的二次贝塞尔曲线轨迹。
            final compact = expand < 0.05 && open < 0.52;
            final edgeInset = compact
                ? (width < 280 ? width * .32 : 100.0)
                : (width < 44 ? 0.0 : 22.0);
            final textMaxW = math.max(
              40.0,
              ui.lerpDouble(width - 2 * edgeInset, width - 36.0, expand)!,
            );

            final avatarBase = Tg.barHeight / 2 - 21 + Tg.barHeight / 2 * open;
            final textBase = avatarBase + (circleSize + 8) * open;
            final startNameCenterY = textBase + 15 + 7 * open;
            final startSubCenterY = textBase + 34 + 11 * open;

            final endNameCenterY = fullHeight - 44.0;
            final endSubCenterY = fullHeight - 20.0;

            // 二次贝塞尔控制点偏移：kx = 8dp, ky = -24dp（ProfileActivity.java:6483-6484）
            final inv = 1.0 - expand;
            final nameCenterY =
                inv * inv * startNameCenterY +
                2 * inv * expand *
                    ((startNameCenterY + endNameCenterY) / 2 - 24.0) +
                expand * expand * endNameCenterY;
            final subCenterY =
                inv * inv * startSubCenterY +
                2 * inv * expand *
                    ((startSubCenterY + endSubCenterY) / 2 - 24.0) +
                expand * expand * endSubCenterY;

            // 水平对齐从居中（0.0）沿贝塞尔曲线平滑过渡至左下（-1.0 / RTL +1.0）
            final targetAlignX = rtl ? 1.0 : -1.0;
            final alignX =
                2 * inv * expand * (targetAlignX * 0.45) +
                expand * expand * targetAlignX;

            final nameScale = expand > 0.001
                ? ui.lerpDouble(1.0, 1.22, expand)!
                : (1.0 + 0.12 * open) / 1.12;
            final nameColor = Color.lerp(
              palette.primaryText,
              const Color(0xffffffff),
              expand,
            )!;
            final subColor = Color.lerp(
              palette.secondaryText,
              const Color(0xb3ffffff),
              expand,
            )!;
            final vipColor = Color.lerp(
              palette.accentText,
              const Color(0xffffffff),
              expand,
            )!;

            final avatarBox = ClipRRect(
              borderRadius: BorderRadius.circular(avatarRadius),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  avatarVisual,
                  if (expand > 0.01) ...[
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: 92,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [
                              Color.fromRGBO(0, 0, 0, 0.44 * expand),
                              const Color(0x00000000),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      bottom: 0,
                      left: 0,
                      right: 0,
                      height: 124,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.bottomCenter,
                            end: Alignment.topCenter,
                            colors: [
                              Color.fromRGBO(0, 0, 0, 0.58 * expand),
                              const Color(0x00000000),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );

            return SizedBox(
              width: width,
              height: currentHeight,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned.fill(child: ColoredBox(color: palette.surface)),
                  if (gooeyOpacity > 0.01)
                    Positioned(
                      left: avatarX,
                      top: avatarY,
                      width: avatarW,
                      height: avatarH,
                      child: Opacity(
                        opacity: gooeyOpacity,
                        child: Transform.scale(
                          scaleX: 1.0,
                          scaleY: gooeyStretchY,
                          child: widget.onAvatarTap != null &&
                                  (open >= 0.85 || expand > 0.1)
                              ? GestureDetector(
                                  key: const ValueKey('profile_avatar_target'),
                                  behavior: HitTestBehavior.opaque,
                                  onTap: widget.onAvatarTap,
                                  child: avatarBox,
                                )
                              : IgnorePointer(child: avatarBox),
                        ),
                      ),
                    ),
                  // 标题与副标题不拦截手势，保持头像点击与列表滚动顺畅。
                  Positioned(
                    left: 18 * expand,
                    right: 18 * expand,
                    top: nameCenterY - 14,
                    height: 28,
                    child: IgnorePointer(
                      child: Align(
                        alignment: Alignment(alignX, 0),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: textMaxW),
                          child: Transform.scale(
                            scale: nameScale,
                            alignment: Alignment(alignX, 0),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
                                    widget.name,
                                    key: const ValueKey('profile_name'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Tg.text(
                                      19.6,
                                      color: nameColor,
                                      weight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                if (widget.isVip)
                                  Padding(
                                    padding: const EdgeInsetsDirectional.only(
                                      start: 5,
                                    ),
                                    child: Semantics(
                                      label: widget.strings('membership'),
                                      child: TgIcon(
                                        'msg_premium_prolfilestar',
                                        size: 20,
                                        color: vipColor,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 18 * expand,
                    right: 18 * expand,
                    top: subCenterY - 10,
                    height: 20,
                    child: IgnorePointer(
                      child: Align(
                        alignment: Alignment(alignX, 0),
                        child: ConstrainedBox(
                          constraints: BoxConstraints(maxWidth: textMaxW),
                          child: Text(
                            widget.subtitleText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Tg.text(13.5, color: subColor),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _MorphingAvatarImage extends StatelessWidget {
  const _MorphingAvatarImage({
    required this.id,
    required this.name,
    required this.url,
    required this.cachePixels,
  });

  final String id, name, url;
  final int cachePixels;

  Widget _fallback() => ColoredBox(
    color: TgAvatar.colorFor(id),
    child: Center(
      child: LayoutBuilder(
        builder: (_, constraints) {
          final dim = math.min(constraints.maxWidth, constraints.maxHeight);
          return Text(
            name.isEmpty
                ? ''
                : String.fromCharCode(name.runes.first).toUpperCase(),
            style: Tg.text(
              (dim * 0.36).clamp(14.0, 96.0),
              color: Tg.background,
              weight: FontWeight.w500,
            ),
          );
        },
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return _fallback();
    return Image.network(
      TgAvatar.resolveUrl(url),
      headers: const {'Referer': 'http://myapp.jwznb.com'},
      fit: BoxFit.cover,
      cacheWidth: cachePixels,
      errorBuilder: (_, _, _) => _fallback(),
      loadingBuilder: (_, child, progress) =>
          progress == null ? child : _fallback(),
    );
  }
}
