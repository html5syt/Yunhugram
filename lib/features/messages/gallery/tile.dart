import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../../ui/theme/theme.dart';
import '../media/viewer_transition.dart';
import 'selection_mark.dart';
import 'thumbnail_size.dart';

/// 预览关闭时从当前项目查找已挂载的网格项。
class GalleryTileKey extends GlobalObjectKey<_GalleryTileState> {
  const GalleryTileKey(AssetEntity super.value);

  MediaTransitionOrigin? readOrigin() => currentState?._origin();
}

/// 缩略图、时长和选中序号共用一个绘制层，滚出缓存范围即释放图片。
class GalleryTile extends StatefulWidget {
  const GalleryTile({
    required this.asset,
    required this.order,
    required this.label,
    required this.onPreview,
    required this.onSelect,
    required this.selectionLabel,
    super.key,
  });

  final AssetEntity asset;
  final String label, selectionLabel;
  final int order;
  final VoidCallback? onPreview, onSelect;

  @override
  State<GalleryTile> createState() => _GalleryTileState();
}

class _GalleryTileState extends State<GalleryTile> {
  ui.Image? _thumb;
  final _hidden = ValueNotifier(false);
  double _selectionAmount = 0;

  MediaTransitionOrigin? _origin() {
    final thumb = _thumb;
    final box = context.findRenderObject();
    if (thumb == null || box is! RenderBox || !box.hasSize || !box.attached) {
      return null;
    }
    return mediaTransitionOrigin(
      box,
      _photoBounds(box.size, _selectionAmount),
      thumb,
      setHidden: (value) {
        if (mounted) _hidden.value = value;
      },
    );
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final bytes = await widget.asset.thumbnailDataWithSize(
        galleryThumbnailSize(widget.asset, 360),
      );
      if (!mounted || bytes == null) return;
      final image = await decodeImageFromList(bytes);
      if (mounted) {
        setState(() => _thumb = image);
      } else {
        image.dispose();
      }
    } on Exception {
      // 单张缩略图不可读时保留底色。
    }
  }

  @override
  void dispose() {
    _hidden.dispose();
    _thumb?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = TgTheme.of(context);
    final selected = widget.order > 0;
    final duration = widget.asset.type == AssetType.video
        ? widget.asset.duration
        : null;
    return Stack(
      fit: StackFit.expand,
      children: [
        Semantics(
          button: true,
          label: widget.label,
          onTap: widget.onPreview,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            excludeFromSemantics: true,
            onTap: widget.onPreview,
            child: TweenAnimationBuilder<double>(
              tween: Tween(end: selected ? 1 : 0),
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              builder: (_, amount, _) {
                _selectionAmount = amount;
                return CustomPaint(
                  painter: _TilePainter(
                    _hidden,
                    _thumb,
                    widget.order,
                    amount,
                    duration,
                    p.panel.surface,
                    p.divider,
                    p.floating.fill,
                    Directionality.of(context),
                  ),
                );
              },
            ),
          ),
        ),
        PositionedDirectional(
          top: 0,
          end: 0,
          width: 40,
          height: 40,
          child: Semantics(
            button: true,
            selected: selected,
            label: widget.selectionLabel,
            onTap: widget.onSelect,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: widget.onSelect,
            ),
          ),
        ),
      ],
    );
  }
}

class _TilePainter extends CustomPainter {
  _TilePainter(
    this.hidden,
    this.image,
    this.order,
    this.progress,
    this.duration,
    this.background,
    this.placeholder,
    this.selected,
    this.direction,
  ) : super(repaint: hidden);

  final ValueNotifier<bool> hidden;
  final ui.Image? image;
  final int order;
  final double progress;
  final int? duration;
  final Color background, placeholder, selected;
  final TextDirection direction;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final photo = _photoBounds(size, progress);
    final paint = Paint()..color = background;
    canvas.drawRect(box, paint);
    if (hidden.value) return;
    if (image case final img?) {
      paintImage(
        canvas: canvas,
        rect: photo,
        image: img,
        fit: BoxFit.cover,
        filterQuality: FilterQuality.low,
      );
    } else {
      canvas.drawRect(photo, paint..color = placeholder);
    }
    const white = Color(0xffffffff);
    if (duration case final length?) {
      final durationText =
          '${length ~/ 60}:${(length % 60).toString().padLeft(2, '0')}';
      final label = _text(durationText, 12);
      final badge = Rect.fromLTWH(
        photo.left + 3,
        photo.bottom - 21,
        label.width + 14,
        18,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(badge, const Radius.circular(4)),
        paint..color = const Color(0x99000000),
      );
      canvas.drawPath(
        Path()
          ..moveTo(badge.left + 4, badge.top + 5)
          ..relativeLineTo(5, 4)
          ..relativeLineTo(-5, 4)
          ..close(),
        paint..color = white,
      );
      label.paint(
        canvas,
        Offset(badge.left + 11, badge.center.dy - label.height / 2),
      );
      label.dispose();
    }
    final center = Offset(
      direction == TextDirection.rtl ? 17 : box.right - 17,
      17,
    );
    paintGallerySelection(canvas, center, 11, order, progress, selected, paint);
  }

  TextPainter _text(String text, double size) => TextPainter(
    text: TextSpan(
      text: text,
      style: Tg.text(
        size,
        color: const Color(0xffffffff),
        weight: FontWeight.w600,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();

  @override
  bool shouldRepaint(_TilePainter old) =>
      old.image != image ||
      old.order != order ||
      old.progress != progress ||
      old.duration != duration ||
      old.background != background ||
      old.placeholder != placeholder ||
      old.selected != selected ||
      old.direction != direction;
}

Rect _photoBounds(Size size, double progress) =>
    (Offset.zero & size).deflate(size.shortestSide * .073 * progress);
