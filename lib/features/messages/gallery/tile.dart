import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';
import 'package:photo_manager/photo_manager.dart';

import '../../../ui/theme.dart';

/// 缩略图、时长和选中序号共用一个绘制层，滚出缓存范围即释放图片。
class GalleryTile extends StatefulWidget {
  const GalleryTile({
    required this.asset,
    required this.order,
    required this.label,
    required this.onTap,
    super.key,
  });

  final AssetEntity asset;
  final String label;
  final int order;
  final VoidCallback? onTap;

  @override
  State<GalleryTile> createState() => _GalleryTileState();
}

class _GalleryTileState extends State<GalleryTile> {
  ui.Image? _thumb;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final bytes = await widget.asset.thumbnailDataWithSize(
        const ThumbnailSize.square(360),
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
    return Semantics(
      button: true,
      selected: selected,
      label: widget.label,
      onTap: widget.onTap,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: widget.onTap,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: selected ? 1 : 0),
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          builder: (_, amount, _) => CustomPaint(
            painter: _TilePainter(
              _thumb,
              widget.order,
              amount,
              duration,
              p.panel.surface,
              p.divider,
              p.floating.fill,
            ),
          ),
        ),
      ),
    );
  }
}

class _TilePainter extends CustomPainter {
  const _TilePainter(
    this.image,
    this.order,
    this.progress,
    this.duration,
    this.background,
    this.placeholder,
    this.selected,
  );

  final ui.Image? image;
  final int order;
  final double progress;
  final int? duration;
  final Color background, placeholder, selected;

  @override
  void paint(Canvas canvas, Size size) {
    final box = Offset.zero & size;
    final photo = box.deflate(size.shortestSide * .073 * progress);
    final paint = Paint()..color = background;
    canvas.drawRect(box, paint);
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
    final center = Offset(box.right - 17, 17);
    canvas.drawCircle(
      center,
      11,
      paint..color = Color.lerp(const Color(0x66000000), selected, progress)!,
    );
    canvas.drawCircle(
      center,
      10.5,
      paint
        ..color = white
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2,
    );
    if (order > 0) {
      final label = _text('$order', 12);
      label.paint(canvas, center - Offset(label.width / 2, label.height / 2));
      label.dispose();
    }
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
      old.selected != selected;
}
