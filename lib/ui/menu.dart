import 'dart:math' as math;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'button.dart';
import 'desktop_action_row.dart';
import 'painting/desktop_text.dart';
import 'platform.dart';
import 'theme.dart';

part 'desktop_menu.dart';

/// 同一条操作按平台选用原版图标。
class TgMenuItem {
  const TgMenuItem(this.key, this.title, this.icon, {this.desktopIcon});
  final String key, title, icon;
  final String? desktopIcon;
}

const _rim = 8.0, _rowHeight = 48.0, _minimumWidth = 196.0;

/// 在按钮同侧打开当前平台的弹出菜单。空间不足时限制菜单尺寸。
Future<String?> showTgMenu(
  BuildContext anchorContext,
  List<TgMenuItem> items, {
  required String label,
}) {
  final nav = Navigator.of(anchorContext, rootNavigator: true);
  final overlay = nav.overlay!.context.findRenderObject()! as RenderBox;
  final box = anchorContext.findRenderObject()! as RenderBox;
  final anchor = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
  final direction = Directionality.of(anchorContext);
  final textScaler = MediaQuery.textScalerOf(anchorContext);
  final reduced = MediaQuery.disableAnimationsOf(anchorContext);
  if (items.isEmpty) return Future.value();
  final theme = InheritedTheme.capture(from: anchorContext, to: nav.context);
  if (tgUsesDesktopUi) {
    return nav.push<String>(
      _DesktopMenuRoute(
        label,
        reduced,
        (context, animation, _) => theme.wrap(
          _DesktopMenuOverlay(
            anchor: anchor,
            items: items,
            animation: animation,
          ),
        ),
      ),
    );
  }
  final painter = TextPainter(textDirection: direction, textScaler: textScaler);
  var width = _minimumWidth;
  for (final item in items) {
    painter.text = TextSpan(text: item.title, style: Tg.text(16));
    painter.layout();
    width = math.max(width, painter.width.ceilToDouble() + 18 * 2 + 43);
  }
  painter.dispose();
  return nav.push<String>(
    RawDialogRoute<String>(
      barrierLabel: label,
      barrierColor: const Color(0x00000000),
      transitionDuration: reduced
          ? Duration.zero
          : Duration(milliseconds: 150 + 16 * items.length),
      pageBuilder: (context, animation, _) => theme.wrap(
        LayoutBuilder(
          builder: (context, constraints) {
            final media = MediaQuery.of(context);
            final start = media.padding.left;
            final end = constraints.maxWidth - media.padding.right;
            final topEdge = media.padding.top;
            final bottomEdge =
                constraints.maxHeight -
                math.max(media.padding.bottom, media.viewInsets.bottom);
            final w = math.min(width + 2 * _rim, end - start);
            final h = math.min(
              items.length * _rowHeight + 2 * _rim,
              bottomEdge - topEdge,
            );
            // 空间放不下底图边框时，不显示菜单内容。
            if (w < 32 || h < 32) return const SizedBox.shrink();
            final left =
                (direction == TextDirection.rtl
                        ? anchor.left
                        : anchor.right - w)
                    .clamp(start, end - w)
                    .toDouble();
            final top = anchor.top.clamp(topEdge, bottomEdge - h).toDouble();
            return Stack(
              children: [
                Positioned(
                  left: left,
                  top: top,
                  width: w,
                  height: h,
                  child: _MenuSurface(animation: animation, items: items),
                ),
              ],
            );
          },
        ),
      ),
    ),
  );
}

/// 去掉 Android 标记边后的原图仍按原伸缩区间绘制，不拉伸圆角和阴影。
class _MenuSurface extends StatelessWidget {
  const _MenuSurface({required this.items, required this.animation});
  final List<TgMenuItem> items;
  final Animation<double> animation;

  @override
  Widget build(BuildContext context) {
    final colors = TgTheme.of(context).menu;
    return Stack(
      fit: StackFit.expand,
      children: [
        _MenuMotion(
          animation: animation,
          clip: true,
          child: DecoratedBox(
            decoration: BoxDecoration(
              image: DecorationImage(
                image: const AssetImage(
                  'assets/telegram/popup_fixed_alert2.png',
                ),
                // 乘色只给白色底面上色，保留黑色阴影和透明边缘。
                colorFilter: ColorFilter.mode(colors.fill, BlendMode.modulate),
                centerSlice: const Rect.fromLTRB(16, 14, 48, 18),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(_rim),
          child: ClipRect(
            child: ListView.builder(
              padding: EdgeInsets.zero,
              itemExtent: _rowHeight,
              itemCount: items.length,
              itemBuilder: (context, index) {
                final item = items[index];
                final wave = math.min(4, items.length) / items.length;
                return _MenuMotion(
                  animation: animation,
                  interval: (index / items.length * (1 - wave), wave),
                  child: TgButton(
                    padding: const EdgeInsets.symmetric(horizontal: 18),
                    onPressed: () => Navigator.pop(context, item.key),
                    highlightColor: colors.selector,
                    child: Row(
                      children: [
                        TgIcon(item.icon, color: colors.icon),
                        const SizedBox(width: 19),
                        Expanded(
                          child: Text(
                            item.title,
                            style: Tg.text(16, color: colors.ink),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}

/// 菜单背景从顶部展开，选项按原版的顺序从上方淡入。
class _MenuMotion extends StatelessWidget {
  const _MenuMotion({
    required this.animation,
    required this.child,
    this.interval = (0, 1),
    this.clip = false,
  });
  final Animation<double> animation;
  final Widget child;
  final (double, double) interval;
  final bool clip;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: animation,
    child: child,
    builder: (context, child) {
      final t = Curves.easeInOutSine.transform(animation.value);
      final reverse = animation.status == AnimationStatus.reverse;
      final opacity = reverse
          ? t
          : ((t - interval.$1) / interval.$2).clamp(0.0, 1.0);
      return IgnorePointer(
        ignoring: opacity < 1,
        child: Opacity(
          opacity: opacity,
          child: clip && !reverse
              ? ClipRect(clipper: _MenuReveal(t), child: child)
              : Transform.translate(
                  offset: Offset(0, -(reverse ? 5 : 6) * (1 - opacity)),
                  child: child,
                ),
        ),
      );
    },
  );
}

class _MenuReveal extends CustomClipper<Rect> {
  const _MenuReveal(this.progress);
  final double progress;
  @override
  Rect getClip(Size size) =>
      Rect.fromLTWH(0, 0, size.width, size.height * progress);
  @override
  bool shouldReclip(_MenuReveal oldClipper) => oldClipper.progress != progress;
}
