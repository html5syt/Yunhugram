import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/semantics.dart' show SemanticsProperties;
import 'package:flutter/widgets.dart';

import 'data.dart';

/// 每行仅用一层画布，按需读取包含可见表情的图集页。
class ChatEmojiRow extends StatefulWidget {
  const ChatEmojiRow({
    required this.data,
    required this.ids,
    required this.cell,
    required this.glyph,
    required this.onTap,
    this.onHold,
    super.key,
  });

  final ChatEmojiData data;
  final List<int> ids;
  final double cell, glyph;
  final ValueChanged<int> onTap;
  final void Function(int, Offset)? onHold;

  @override
  State<ChatEmojiRow> createState() => _ChatEmojiRowState();
}

class _ChatEmojiRowState extends State<ChatEmojiRow> {
  final _subscriptions = <int, (ImageStream, ImageStreamListener)>{};
  final _images = <int, ImageInfo>{};
  var _revision = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void didUpdateWidget(covariant ChatEmojiRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(widget.ids, oldWidget.ids)) _load();
  }

  void _load() {
    final pages = {for (final id in widget.ids) id ~/ emojiAtlasSize};
    for (final page in _subscriptions.keys.toList()) {
      if (pages.contains(page)) continue;
      final (stream, listener) = _subscriptions.remove(page)!;
      stream.removeListener(listener);
      _images.remove(page)?.dispose();
    }
    final configuration = createLocalImageConfiguration(context);
    for (final page in pages) {
      if (_subscriptions.containsKey(page)) continue;
      final stream = ExactAssetImage(
        '$emojiAssetRoot/$page.webp',
      ).resolve(configuration);
      final listener = ImageStreamListener((info, synchronous) {
        void update() {
          _images[page]?.dispose();
          _images[page] = info;
          _revision++;
        }

        if (synchronous) {
          update();
        } else {
          setState(update);
        }
      });
      _subscriptions[page] = (stream, listener);
      stream.addListener(listener);
    }
  }

  int? _hit(Offset point) {
    final i = point.dx ~/ widget.cell;
    return i >= 0 && i < widget.ids.length && point.dx >= 0
        ? widget.ids[i]
        : null;
  }

  @override
  void dispose() {
    for (final (stream, listener) in _subscriptions.values) {
      stream.removeListener(listener);
    }
    for (final image in _images.values) {
      image.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTapUp: (details) {
      if (_hit(details.localPosition) case final id?) widget.onTap(id);
    },
    onLongPressStart: widget.onHold == null
        ? null
        : (details) {
            if (_hit(details.localPosition) case final id?) {
              widget.onHold!(id, details.globalPosition);
            }
          },
    excludeFromSemantics: true,
    child: CustomPaint(
      size: Size(widget.cell * widget.ids.length, widget.cell),
      painter: _EmojiPainter(widget, _images, _revision),
    ),
  );
}

class _EmojiPainter extends CustomPainter {
  const _EmojiPainter(this.row, this.images, this.revision);
  final ChatEmojiRow row;
  final Map<int, ImageInfo> images;
  final int revision;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..filterQuality = FilterQuality.low;
    final edge = (row.cell - row.glyph) / 2;
    for (var i = 0; i < row.ids.length; i++) {
      final id = row.ids[i];
      final ui.Image? image = images[id ~/ emojiAtlasSize]?.image;
      if (image == null) continue;
      final index = id % emojiAtlasSize;
      canvas.drawImageRect(
        image,
        Rect.fromLTWH((index % 8) * 64.0, (index ~/ 8) * 64.0, 64, 64),
        Rect.fromLTWH(i * row.cell + edge, edge, row.glyph, row.glyph),
        paint,
      );
    }
  }

  @override
  SemanticsBuilderCallback get semanticsBuilder =>
      (_) => [
        for (var i = 0; i < row.ids.length; i++)
          CustomPainterSemantics(
            rect: Rect.fromLTWH(i * row.cell, 0, row.cell, row.cell),
            properties: SemanticsProperties(
              label: row.data.symbols[row.ids[i]],
              textDirection: TextDirection.ltr,
              button: true,
              onTap: () => row.onTap(row.ids[i]),
            ),
          ),
      ];

  @override
  bool shouldRepaint(covariant _EmojiPainter oldDelegate) =>
      revision != oldDelegate.revision ||
      row.cell != oldDelegate.row.cell ||
      row.glyph != oldDelegate.row.glyph ||
      !listEquals(row.ids, oldDelegate.row.ids);

  @override
  bool shouldRebuildSemantics(covariant _EmojiPainter oldDelegate) =>
      shouldRepaint(oldDelegate) || row.onTap != oldDelegate.row.onTap;
}
