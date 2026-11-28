import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'painting/avatar_image.dart';
import 'painting/avatar_layout.dart';
import 'painting/cell_image.dart';
import 'painting/text_layout.dart';
import 'theme.dart';

/// 自绘对象标题和头像。切换配色或收到头像图片时只重绘。
class TgPeerHeading extends LeafRenderObjectWidget {
  const TgPeerHeading({
    required this.id,
    required this.title,
    required this.avatar,
    super.key,
  });

  final String id, title, avatar;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _PeerHeadingBox()..configure(this, context);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) =>
      (renderObject as _PeerHeadingBox).configure(this, context);
}

class _PeerHeadingBox extends RenderBox {
  static const _avatarLeft = 3.0;

  double get _density => _imageConfiguration.devicePixelRatio ?? 1;
  double _dp(double n) => (n * _density).ceil() / _density;
  double get _titleLeft => 2 + _dp(49.66);
  // 原版头像减去两个物理像素，而不是两个逻辑像素。
  double get _avatarSize => _dp(42) - 2 / _density;
  final _title = TgTextLayout.fadingLine();
  final _fallback = AvatarLayout();
  final _paint = Paint();
  late final _image = TgCellImage(markNeedsPaint);
  late ImageConfiguration _imageConfiguration;
  late CellEnvironment _environment;
  late Color _ink;
  String? _id, _titleText, _url;

  void configure(TgPeerHeading widget, BuildContext context) {
    final configuration = createLocalImageConfiguration(context);
    final environment = (
      scale: MediaQuery.textScalerOf(context),
      direction: Directionality.of(context),
      locale: Localizations.maybeLocaleOf(context),
    );
    final ink = TgTheme.of(context).bar.title;
    final first = _id == null;
    final titleChanged = _titleText != widget.title;
    final layoutChanged =
        first ||
        titleChanged ||
        _id != widget.id ||
        environment != _environment ||
        configuration.devicePixelRatio != _imageConfiguration.devicePixelRatio;
    final imageChanged =
        first || _url != widget.avatar || configuration != _imageConfiguration;
    if (!first && _ink != ink) markNeedsPaint();
    _id = widget.id;
    _titleText = widget.title;
    _url = widget.avatar;
    _ink = ink;
    _environment = environment;
    _imageConfiguration = configuration;
    if (layoutChanged) markNeedsLayout();
    if (imageChanged && attached) {
      _bindImage();
      markNeedsPaint();
    }
    if (titleChanged) markNeedsSemanticsUpdate();
  }

  void _bindImage() => _image.bind(
    peerAvatarImage(_url!, _avatarSize, _density),
    _imageConfiguration,
  );

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _bindImage();
  }

  @override
  void detach() {
    _image.unbind();
    super.detach();
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    size = computeDryLayout(constraints);
    _title.layout(
      _titleText!,
      Tg.text(17.5, weight: FontWeight.w500),
      _environment,
      size.width - _titleLeft - 10,
      fadeWidth: _dp(16),
    );
    _fallback.layout(_id!, _titleText!, _avatarSize, _environment);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    final avatar = Rect.fromLTWH(
      offset.dx + _avatarLeft,
      offset.dy + (size.height - _avatarSize) / 2,
      _avatarSize,
      _avatarSize,
    );
    if (!_image.paint(canvas, avatar, oval: true)) {
      _fallback.paint(canvas, avatar, _paint);
    }
    if (size.width > _titleLeft) {
      _title.paint(
        canvas,
        offset + Offset(_titleLeft, (size.height - _title.height) / 2),
        color: _ink,
      );
    }
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    config
      ..isSemanticBoundary = true
      ..isHeader = true
      ..label = _titleText!
      ..textDirection = _environment.direction;
  }

  @override
  void dispose() {
    _title.dispose();
    _fallback.dispose();
    super.dispose();
  }
}
