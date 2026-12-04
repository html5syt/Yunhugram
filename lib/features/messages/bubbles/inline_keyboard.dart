import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui show Image, instantiateImageCodec;

import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import '../../../ui/desktop/desktop_chat_metrics.dart';
import '../../../ui/painting/desktop_text.dart';
import '../../../ui/painting/text_layout.dart';
import '../../../ui/theme/theme.dart';
import 'inline_action.dart';
import '../wallpaper/wallpaper_gradient.dart';

/// 在气泡的画布绘制按钮，只在有操作的消息中创建。
class InlineKeyboard {
  InlineKeyboard(this.owner, this.rows);

  final RenderBox owner;
  final List<List<InlineAction>> rows;
  final _cells = <_ButtonCell>[];
  final _paint = Paint();
  Ticker? _ticker;
  Duration get _now => SchedulerBinding.instance.currentSystemFrameTimeStamp;
  Future<void> Function(InlineAction)? activate;
  Color background = const Color(0x58000000);
  WallpaperGradient? wallpaper;
  bool reduceMotion = false;
  bool _disposed = false;
  _ButtonCell? _animated, _pending;
  bool _holding = false;
  double _initial = 0, _progress = 0;
  Duration _started = Duration.zero;

  static const _top = 2.5, _row = 44.0, _rowGap = 4.0, _gap = 5.0;
  static const _small = Radius.circular(6.75), _outer = Radius.circular(17);
  static const _ink = Color(0xffffffff);
  static final _icons = <InlineActionKind, ui.Image>{};
  static final _loads = <InlineActionKind, Future<void>>{};
  static final _desktopStyle = tgDesktopText(13, _ink, semibold: true);

  double get height => _top + rows.length * (_row + _rowGap) - _rowGap;
  bool matches(List<List<InlineAction>> other) {
    if (rows.length != other.length) return false;
    for (var i = 0; i < rows.length; i++) {
      if (rows[i].length != other[i].length) return false;
      for (var j = 0; j < rows[i].length; j++) {
        if (rows[i][j] != other[i][j]) return false;
      }
    }
    return true;
  }

  /// 短消息也留出按钮标题所需的宽度；整排按钮仍等宽。
  void layout(
    Rect bubble,
    double top,
    CellEnvironment env, {
    required bool right,
    required bool desktop,
  }) {
    final style = desktop
        ? _desktopStyle
        : Tg.text(15, color: _ink, weight: FontWeight.w500);
    final inset = desktop ? 0.0 : 2.0;
    final leftLimit = right ? 0.0 : bubble.left + inset;
    final rightLimit = right
        ? bubble.right - inset
        : owner.constraints.maxWidth - 8;
    final maxWidth = math.max(
      0.0,
      math.min(
        rightLimit - leftLimit,
        desktop
            ? TgDesktopChatMetrics.messageMaxWidth
            : owner.constraints.maxWidth * .84,
      ),
    );
    var keyboardWidth = (bubble.width - 2 * inset).clamp(0.0, maxWidth);
    var index = 0;
    for (final row in rows) {
      var widest = 0.0;
      for (final action in row) {
        if (index == _cells.length) {
          _cells.add(_ButtonCell(action));
          _loadIcon(action.kind);
        }
        final cell = _cells[index++];
        cell.preferred.layout(action.label, style, env, maxWidth);
        widest = math.max(widest, cell.preferred.width + _padding(action));
      }
      keyboardWidth = math.min(
        maxWidth,
        math.max(keyboardWidth, widest * row.length + _gap * (row.length - 1)),
      );
    }
    final start = right ? rightLimit - keyboardWidth : leftLimit;
    index = 0;
    for (var r = 0; r < rows.length; r++) {
      final count = rows[r].length;
      final gap = math.min(_gap, keyboardWidth / (2 * count));
      final width = (keyboardWidth - (count - 1) * gap) / count;
      for (var c = 0; c < count; c++) {
        final cell = _cells[index++];
        final column = env.direction == TextDirection.rtl ? count - c - 1 : c;
        final rect = Rect.fromLTWH(
          start + column * (width + gap),
          top + _top + r * (_row + _rowGap),
          width,
          _row,
        );
        cell.shape = RRect.fromRectAndCorners(
          rect,
          topLeft: _small,
          topRight: _small,
          bottomLeft: r == rows.length - 1 && column == 0 ? _outer : _small,
          bottomRight: r == rows.length - 1 && column == count - 1
              ? _outer
              : _small,
        );
        cell.text.layout(
          cell.action.label,
          style,
          env,
          width - _padding(cell.action),
        );
      }
    }
  }

  double _padding(InlineAction action) => switch (action.kind) {
    InlineActionKind.copy => 32,
    InlineActionKind.link || InlineActionKind.report => 36,
    _ => 20,
  };

  void _loadIcon(InlineActionKind kind) {
    final name = switch (kind) {
      InlineActionKind.copy => 'menu_copy_s',
      InlineActionKind.link => 'bot_link',
      _ => null,
    };
    if (name == null || _icons.containsKey(kind)) return;
    unawaited(
      _loads
          .putIfAbsent(kind, () async {
            final bytes = await rootBundle.load('assets/telegram/$name.webp');
            final codec = await ui.instantiateImageCodec(
              bytes.buffer.asUint8List(
                bytes.offsetInBytes,
                bytes.lengthInBytes,
              ),
            );
            try {
              _icons[kind] = (await codec.getNextFrame()).image;
            } finally {
              codec.dispose();
            }
          })
          .then(
            (_) {
              if (!_disposed) owner.markNeedsPaint();
            },
            onError: (Object _, StackTrace _) {
              // 图标不可用时仍可读到按钮文字。
            },
          ),
    );
  }

  void paint(Canvas canvas) {
    for (final cell in _cells) {
      if (cell.shape.width <= 0) continue;
      final rect = cell.shape.outerRect;
      canvas.save();
      canvas.clipRect(rect);
      if (_animated == cell && _progress != 0) {
        final scale = 1 - .04 * _progress;
        canvas.translate(rect.center.dx, rect.center.dy);
        canvas.scale(scale);
        canvas.translate(-rect.center.dx, -rect.center.dy);
      }
      if (wallpaper?.paintLabel(
            canvas,
            owner,
            Offset.zero,
            cell.shape,
            floating: false,
          ) !=
          true) {
        canvas.drawRRect(cell.shape, _paint..color = background);
      }
      final icon = _icons[cell.action.kind];
      final copy =
          cell.action.kind == InlineActionKind.copy &&
          icon != null &&
          rect.width >= 36;
      final textX = rect.center.dx - cell.text.width / 2 + (copy ? 8.0 : 0.0);
      if (rect.width > _padding(cell.action)) {
        cell.text.paint(
          canvas,
          Offset(textX, rect.center.dy - cell.text.height / 2),
        );
      }
      if (icon != null && rect.width >= 36) {
        final h = copy ? 13.0 : 12.0;
        final w = h * icon.width / icon.height;
        final target = copy
            ? Rect.fromLTWH(textX - w - 4, rect.center.dy - h / 2, w, h)
            : Rect.fromLTWH(rect.right - w - 3, rect.top + 3, w, h);
        canvas.drawImageRect(
          icon,
          Rect.fromLTWH(0, 0, icon.width.toDouble(), icon.height.toDouble()),
          target,
          _paint..colorFilter = const ColorFilter.mode(_ink, BlendMode.srcIn),
        );
        _paint.colorFilter = null;
      }
      if (_pending == cell && rect.width >= 32) {
        canvas.drawArc(
          Rect.fromLTWH(rect.right - 14, rect.top + 5, 8, 8),
          reduceMotion ? 0 : (_now.inMilliseconds % 800) * math.pi / 400,
          math.pi * 1.4,
          false,
          _paint
            ..color = _ink
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
        _paint.style = PaintingStyle.fill;
      }
      canvas.restore();
    }
  }

  int indexAt(Offset position) =>
      _cells.indexWhere((cell) => cell.shape.outerRect.contains(position));

  void press(int index) {
    if (index < 0 || reduceMotion) return;
    _initial = _animated == _cells[index] ? _progress : 0;
    _animated = _cells[index];
    _holding = true;
    _started = _now;
    _wake();
  }

  void release() {
    if (!_holding) return;
    _holding = false;
    _initial = _progress;
    _started = _now;
    _wake();
  }

  void _wake() {
    owner.markNeedsPaint();
    if (owner.attached && !reduceMotion) {
      final ticker = _ticker ??= Ticker(_tick);
      if (!ticker.isActive) ticker.start();
    }
  }

  void _tick(Duration _) {
    if (_animated != null) {
      final elapsed = (_now - _started).inMilliseconds;
      final t = (elapsed / (_holding ? 100 : 350)).clamp(0.0, 1.0);
      final u = t - 1;
      final overshoot = u * u * (3 * u + 2) + 1;
      _progress = _holding
          ? _initial + (1 - _initial) * t
          : _initial * (1 - overshoot);
      if (!_holding && t == 1) _animated = null;
      if (t == 1 && _pending == null) _ticker?.stop();
    } else if (_pending == null) {
      _ticker?.stop();
    }
    owner.markNeedsPaint();
  }

  void tap(int index) {
    final run = activate;
    if (run == null ||
        _pending != null ||
        index < 0 ||
        index >= _cells.length) {
      return;
    }
    final cell = _cells[index];
    if (cell.action.kind != InlineActionKind.report) {
      unawaited(run(cell.action));
      return;
    }
    _pending = cell;
    _wake();
    owner.markNeedsSemanticsUpdate();
    unawaited(
      run(cell.action).whenComplete(() {
        if (_disposed) return;
        _pending = null;
        owner.markNeedsPaint();
        owner.markNeedsSemanticsUpdate();
      }),
    );
  }

  List<SemanticsNode> semantics(TextDirection direction) => [
    for (var i = _cells.length - 1; i >= 0; i--)
      _cells[i].semantics(direction, _pending == null ? _tapAt(i) : null),
  ];
  VoidCallback _tapAt(int index) =>
      () => tap(index);

  void attach() {
    if (_pending != null) _wake();
  }

  void detach() {
    _ticker?.stop();
    _animated = null;
    _holding = false;
    _progress = 0;
  }

  void dispose() {
    _disposed = true;
    _ticker?.dispose();
    for (final cell in _cells) {
      cell.preferred.dispose();
      cell.text.dispose();
    }
  }
}

class _ButtonCell {
  _ButtonCell(this.action);
  final InlineAction action;
  final preferred = TgTextLayout(), text = TgTextLayout();
  late RRect shape;
  SemanticsNode? _node;

  SemanticsNode semantics(TextDirection direction, VoidCallback? tap) =>
      (_node ??= SemanticsNode())
        ..rect = shape.outerRect
        ..updateWith(
          config: SemanticsConfiguration()
            ..label = action.label
            ..textDirection = direction
            ..isButton = true
            ..isEnabled = tap != null
            ..onTap = tap,
        );
}
