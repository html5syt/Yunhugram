import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../ui/painting/avatar_layout.dart';
import '../../ui/painting/cell_image.dart';
import '../../ui/painting/text_layout.dart';
import '../../ui/theme.dart';
import 'profile_bar.dart';

/// 直接绘制资料页的头像、名字和云湖号。滚动时复用已排好的文字。
class ProfileHeader extends LeafRenderObjectWidget {
  const ProfileHeader({
    required this.scroll,
    required this.id,
    required this.name,
    required this.subtitle,
    required this.avatarUrl,
    super.key,
  });

  static const foldDistance = 168.0;
  final ScrollController scroll;
  final String id, name, subtitle, avatarUrl;

  @override
  RenderProfileHeader createRenderObject(BuildContext context) {
    final box = RenderProfileHeader();
    updateRenderObject(context, box);
    return box;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderProfileHeader renderObject,
  ) => renderObject.configure(
    scroll,
    (id, name, subtitle),
    avatarUrl,
    (
      scale: MediaQuery.textScalerOf(context),
      direction: Directionality.of(context),
      locale: Localizations.maybeLocaleOf(context),
    ),
    createLocalImageConfiguration(context),
  );
}

class RenderProfileHeader extends RenderBox {
  static const _avatarSize = 96.0, _side = 18.0, _maxNameScale = 1.12;
  static final _avatarRect = Offset.zero & const Size.square(_avatarSize);
  static final _nameStyle = Tg.text(
    17.5,
    color: const Color(0xff222222),
    weight: FontWeight.w500,
  );
  static final _subtitleStyle = Tg.text(13.5, color: const Color(0xff79817e));

  late ScrollController _scroll;
  (String, String, String)? _labels;
  late CellEnvironment _env;
  late String _url;
  late ImageConfiguration _configuration;
  final _avatar = AvatarLayout();
  late final _image = TgCellImage(markNeedsPaint);
  final _paint = Paint();
  final _name = TgTextLayout(), _subtitle = TgTextLayout();

  void configure(
    ScrollController scroll,
    (String, String, String) labels,
    String url,
    CellEnvironment env,
    ImageConfiguration configuration,
  ) {
    final first = _labels == null;
    if (first || _scroll != scroll) {
      if (attached && !first) _scroll.removeListener(_onScroll);
      _scroll = scroll;
      if (attached) _scroll.addListener(_onScroll);
      markNeedsPaint();
    }
    if (first || _url != url || _configuration != configuration) {
      _url = url;
      _configuration = configuration;
      if (attached) _bindImage();
      markNeedsPaint();
    }
    if (first || _labels != labels || _env != env) {
      _labels = labels;
      _env = env;
      markNeedsLayout();
      markNeedsSemanticsUpdate();
    }
  }

  void _bindImage() => _image.bind(
    tgAvatarProvider(_url, _avatarSize, _configuration),
    _configuration,
  );

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _scroll.addListener(_onScroll);
    _bindImage();
  }

  @override
  void detach() {
    _scroll.removeListener(_onScroll);
    _image.unbind();
    super.detach();
  }

  void _onScroll() {
    markNeedsPaint();
    if (owner?.semanticsOwner != null) markNeedsSemanticsUpdate();
  }

  @override
  bool get isRepaintBoundary => true;

  @override
  Size computeDryLayout(BoxConstraints constraints) => constraints.biggest;

  @override
  void performLayout() {
    size = computeDryLayout(constraints);
    final (id, name, subtitle) = _labels!;
    final width = size.width - 2 * _side;
    _avatar.layout(id, name, _avatarSize, _env);
    _name.layout(name, _nameStyle, _env, width / _maxNameScale);
    _subtitle.layout(subtitle, _subtitleStyle, _env, width);
  }

  double get _expanded {
    final offset = _scroll.hasClients ? _scroll.offset : 0.0;
    return 1 - (offset / ProfileHeader.foldDistance).clamp(0.0, 1.0);
  }

  Rect get avatarBounds => _avatarBounds(_expanded);

  Rect _avatarBounds(double expanded) {
    final diameter = lerpDouble(24, _avatarSize, expanded)!;
    // 圆形挖孔尚未实现，先使用原版不带挖孔的头像位置。
    final top = lerpDouble(-29, Tg.barHeight - 21, expanded)!.ceilToDouble();
    return Rect.fromLTWH((size.width - diameter) / 2, top, diameter, diameter);
  }

  ({Rect name, Rect subtitle, double nameScale}) _textGeometry(
    double expanded,
    double avatarSize,
  ) {
    final top =
        (Tg.barHeight / 2 * (1 + expanded) - 21).floorToDouble() +
        (avatarSize + 8) * expanded;
    final scale = lerpDouble(1, _maxNameScale, expanded)!;
    final nameTop = top + 2 + 7 * expanded;
    final subtitleTop = math.max(
      top + 24 + 11 * expanded,
      nameTop + _name.height * scale,
    );
    final collapsedWidth = math.max(
      0.0,
      size.width - 2 * ProfileBar.titleInset,
    );
    final expandedWidth = math.max(0.0, size.width - 2 * _side);
    final progress = Curves.easeIn.transform(expanded);
    final nameWidth = lerpDouble(
      collapsedWidth,
      expandedWidth / _maxNameScale,
      progress,
    )!;
    final subtitleWidth = lerpDouble(collapsedWidth, expandedWidth, progress)!;
    return (
      name: _textBounds(
        _name,
        nameTop,
        scale,
        math.min(expandedWidth, nameWidth * scale),
      ),
      subtitle: _textBounds(_subtitle, subtitleTop, 1, subtitleWidth),
      nameScale: scale,
    );
  }

  Rect _textBounds(
    TgTextLayout text,
    double top,
    double scale,
    double maxWidth,
  ) {
    final width = math.min(text.width * scale, maxWidth);
    return Rect.fromLTWH(
      (size.width - width) / 2,
      top,
      width,
      text.height * scale,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final expanded = _expanded;
    final avatar = _avatarBounds(expanded);
    final canvas = context.canvas;
    canvas.save();
    canvas.translate(offset.dx, offset.dy);
    canvas.clipRect(Offset.zero & size);
    if (avatar.bottom > 0) {
      canvas.save();
      canvas.translate(avatar.left, avatar.top);
      canvas.scale(avatar.width / _avatarSize);
      if (!_image.paint(canvas, _avatarRect, oval: true)) {
        _avatar.paint(canvas, _avatarRect, _paint);
      }
      canvas.restore();
    }
    final text = _textGeometry(expanded, avatar.width);
    _paintText(canvas, _name, text.name, text.nameScale);
    _paintText(canvas, _subtitle, text.subtitle, 1);
    canvas.restore();
  }

  // 当前只按宽度裁切，尚未实现原版的文字边缘渐隐。
  void _paintText(Canvas canvas, TgTextLayout text, Rect bounds, double scale) {
    final fullWidth = text.width * scale;
    if (bounds.isEmpty) return;
    canvas.save();
    if (bounds.width < fullWidth) canvas.clipRect(bounds);
    final x = _env.direction == TextDirection.rtl
        ? bounds.right - fullWidth
        : bounds.left;
    canvas.translate(x, bounds.top);
    canvas.scale(scale);
    text.paint(canvas, Offset.zero);
    canvas.restore();
  }

  @override
  Rect get semanticBounds {
    final expanded = _expanded;
    final text = _textGeometry(expanded, _avatarBounds(expanded).width);
    return text.name.expandToInclude(text.subtitle);
  }

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    final (_, name, subtitle) = _labels!;
    config
      ..isSemanticBoundary = true
      ..textDirection = _env.direction
      ..label = '$name, $subtitle';
  }

  @override
  void dispose() {
    _name.dispose();
    _subtitle.dispose();
    _avatar.dispose();
    super.dispose();
  }
}
