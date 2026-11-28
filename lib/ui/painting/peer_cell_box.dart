import 'dart:math' as math;
import 'package:flutter/rendering.dart';
import '../theme.dart';
import 'avatar_layout.dart';
import 'cell_box.dart';
import 'cell_image.dart';
import 'peer_cell_style.dart';
import 'text_layout.dart';

export 'peer_cell_style.dart';

typedef PeerCellData = ({
  String id,
  String title,
  String subtitle,
  String avatar,
  String time,
  int unread,
  bool selected,
  bool muted,
  bool mentioned,
});

/// 分开处理行的测量、图片和绘制。列表移除该行时停止监听图片。
class RenderPeerCell extends TgCellBox {
  PeerCellData? _data;
  late PeerCellStyle _style;
  late CellEnvironment _env;
  late ImageConfiguration _configuration;
  final _title = TgTextLayout(),
      _subtitle = TgTextLayout(),
      _time = TgTextLayout(),
      _unread = TgTextLayout();
  final _avatar = AvatarLayout();
  final _paint = Paint();
  late final _image = TgCellImage(markNeedsPaint),
      _mute = TgCellImage(markNeedsPaint),
      _mention = TgCellImage(markNeedsPaint);
  double _countWidth = 0, _countHeight = 0;

  void configure(
    PeerCellData data,
    PeerCellStyle style,
    CellEnvironment env,
    ImageConfiguration configuration,
  ) {
    final old = _data;
    final changed = old == null || _style != style || _env != env;
    final imagesChanged =
        old == null ||
        _style != style ||
        _configuration != configuration ||
        old.avatar != data.avatar ||
        old.muted != data.muted ||
        old.mentioned != data.mentioned;
    if (!changed && old == data && !imagesChanged) return;
    _data = data;
    _style = style;
    _env = env;
    _configuration = configuration;
    if (attached && imagesChanged) _bindImages();
    if (changed ||
        old.id != data.id ||
        old.title != data.title ||
        old.subtitle != data.subtitle ||
        old.time != data.time ||
        old.unread != data.unread ||
        old.muted != data.muted ||
        old.mentioned != data.mentioned) {
      markNeedsLayout();
    }
    markNeedsPaint();
    markNeedsSemanticsUpdate();
  }

  void _bindImages() {
    final data = _data!;
    final url = data.avatar;
    final pixels = (_style.avatarSize * (_configuration.devicePixelRatio ?? 1))
        .round();
    _image.bind(
      url.isEmpty
          ? null
          : ResizeImage(
              NetworkImage(
                url.startsWith('https://') || url.startsWith('http://')
                    ? url
                    : 'https://chat-img.jwznb.com/$url',
                headers: const {'Referer': 'http://myapp.jwznb.com'},
              ),
              width: pixels,
              height: pixels,
              policy: ResizeImagePolicy.fit,
            ),
      _configuration,
    );
    _mute.bind(
      data.muted ? const AssetImage('assets/telegram/msg_mute.webp') : null,
      _configuration,
    );
    _mention.bind(
      data.mentioned
          ? const AssetImage('assets/telegram/msg_mention.webp')
          : null,
      _configuration,
    );
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _bindImages();
  }

  @override
  void detach() {
    _image.unbind();
    _mute.unbind();
    _mention.unbind();
    super.detach();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.constrain(
    Size(constraints.maxWidth, _style.extent(_env.scale)),
  );

  @override
  void performLayout() {
    size = computeDryLayout(constraints);
    final data = _data!, style = _style;
    final width = size.width - style.textX - style.trailing;
    _avatar.layout(data.id, data.title, style.avatarSize, _env);
    _time.layout(data.time, Tg.text(13, color: Tg.date), _env, width);
    _unread.layout(
      data.unread == 0 ? '' : '${data.unread}',
      Tg.text(
        style == PeerCellStyle.desktop ? 12 : 13,
        color: Tg.background,
        weight: FontWeight.w500,
      ),
      _env,
      width,
    );
    _countHeight = math.max(style.badgeHeight, _unread.height + 3);
    _countWidth = data.unread > 0
        ? math.max(8, _unread.width.ceilToDouble()) + style.badgePadding * 2
        : 0;
    _title.layout(
      data.title,
      Tg.text(style.titleSize, weight: FontWeight.w500),
      _env,
      width - (_time.width > 0 ? _time.width + 7 : 0) - (data.muted ? 18 : 0),
    );
    _subtitle.layout(
      data.subtitle,
      Tg.text(style.subtitleSize, color: Tg.muted),
      _env,
      width -
          (_countWidth > 0 ? _countWidth + 7 : 0) -
          (data.mentioned ? _countHeight + 5 : 0),
    );
  }

  double _x(double start, double width) =>
      _env.direction == TextDirection.ltr ? start : size.width - start - width;

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas, data = _data!, style = _style;
    final extra = style.extra(_env.scale);
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.clipRect(Offset.zero & size);
    if (data.selected) {
      canvas.drawRect(Offset.zero & size, _paint..color = Tg.selected);
    }
    final rect = Rect.fromLTWH(
      _x(style.avatarX, style.avatarSize),
      style.avatarY + extra,
      style.avatarSize,
      style.avatarSize,
    );
    if (!_image.paint(canvas, rect, oval: true)) {
      _avatar.paint(canvas, rect, _paint);
    }
    final titleY = style == PeerCellStyle.contact && data.subtitle.isEmpty
        ? 19 + extra
        : style.titleY;
    _title.paint(canvas, Offset(_x(style.textX, _title.width), titleY));
    _subtitle.paint(
      canvas,
      Offset(_x(style.textX, _subtitle.width), style.subtitleY + extra),
    );
    _time.paint(
      canvas,
      Offset(
        _x(size.width - style.trailing - _time.width, _time.width),
        style.timeY,
      ),
    );
    if (data.muted) {
      _mute.paint(
        canvas,
        Rect.fromLTWH(
          _x(style.textX + _title.width + 4, 14),
          titleY + 2,
          14,
          14,
        ),
        tint: Tg.date,
      );
    }
    _paintBadges(canvas, data, style.badgeY + extra);
    if (style.dividerX != 0) {
      final pixel = 1 / (_configuration.devicePixelRatio ?? 1);
      final width = math.max(0.0, size.width - style.dividerX);
      canvas.drawRect(
        Rect.fromLTWH(
          _x(style.dividerX, width),
          size.height - pixel,
          width,
          pixel,
        ),
        _paint..color = Tg.divider,
      );
    }
    canvas.restore();
  }

  void _paintBadges(Canvas canvas, PeerCellData data, double y) {
    var edge = size.width - _style.trailing;
    if (data.unread > 0) {
      edge -= _countWidth;
      final rect = Rect.fromLTWH(
        _x(edge, _countWidth),
        y,
        _countWidth,
        _countHeight,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(_countHeight / 2)),
        _paint..color = data.muted ? Tg.unreadMuted : Tg.blue,
      );
      _unread.paint(
        canvas,
        rect.center - Offset(_unread.width / 2, _unread.height / 2),
      );
      edge -= 5;
    }
    if (data.mentioned) {
      final rect = Rect.fromLTWH(
        _x(edge - _countHeight, _countHeight),
        y,
        _countHeight,
        _countHeight,
      );
      canvas.drawCircle(rect.center, _countHeight / 2, _paint..color = Tg.blue);
      _mention.paint(
        canvas,
        Rect.fromCenter(center: rect.center, width: 16, height: 16),
        tint: Tg.background,
      );
    }
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    final data = _data!;
    config.textDirection = _env.direction;
    config.label = [
      data.title,
      if (data.subtitle.isNotEmpty) data.subtitle,
      if (data.time.isNotEmpty) data.time,
      if (data.unread > 0) '${data.unread}',
    ].join(', ');
    config.isSelected = data.selected;
  }

  @override
  void dispose() {
    _avatar.dispose();
    _title.dispose();
    _subtitle.dispose();
    _time.dispose();
    _unread.dispose();
    super.dispose();
  }
}
