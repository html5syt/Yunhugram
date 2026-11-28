import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:qr/qr.dart';

import 'qr_bloom.dart';

/// 预计算 Telegram 式连角码点与定位框，绘制时只缩放已经生成的路径。
class QrModules {
  QrModules(String link) {
    // 中心让位给纸飞机，使用高纠错为云湖的长链接保留余量。
    final image = QrImage(
      QrCode.fromData(data: link, errorCorrectLevel: QrErrorCorrectLevel.H),
    );
    final n = image.moduleCount;
    final hole = ((n / 4.65).round() | 1).clamp(3, 11);
    final first = (n - hole) ~/ 2;
    final last = first + hole;
    bool finder(int x, int y) =>
        (y < 7 && (x < 7 || x >= n - 7)) || (x < 7 && y >= n - 7);
    bool ink(int x, int y) =>
        x >= 0 &&
        x < n &&
        y >= 0 &&
        y < n &&
        !finder(x, y) &&
        !(x >= first && x < last && y >= first && y < last) &&
        image.isDark(y, x);

    const round = Radius.circular(.375);
    for (var y = 0; y < n; y++) {
      for (var x = 0; x < n; x++) {
        if (!ink(x, y)) continue;
        final top = ink(x, y - 1), bottom = ink(x, y + 1);
        final left = ink(x - 1, y), right = ink(x + 1, y);
        _path.addRRect(
          RRect.fromRectAndCorners(
            Rect.fromLTWH(x.toDouble(), y.toDouble(), 1, 1),
            topLeft: top || left ? Radius.zero : round,
            topRight: top || right ? Radius.zero : round,
            bottomLeft: bottom || left ? Radius.zero : round,
            bottomRight: bottom || right ? Radius.zero : round,
          ),
        );
      }
    }
    for (final (x, y) in [(0, 0), (n - 7, 0), (0, n - 7)]) {
      final rect = Rect.fromLTWH(x.toDouble(), y.toDouble(), 7, 7);
      _path
        ..addRRect(RRect.fromRectAndRadius(rect, const Radius.circular(1.75)))
        ..addRRect(
          RRect.fromRectAndRadius(
            rect.deflate(1),
            const Radius.circular(1.3125),
          ),
        )
        ..addRRect(
          RRect.fromRectAndRadius(
            rect.deflate(2),
            const Radius.circular(.9375),
          ),
        );
    }
    _makeBloom = () => QrBloom(
      side: n,
      first: first,
      last: last,
      seed: link,
      isDark: image.isDark,
      inFinder: finder,
      path: _path,
    );
    // 白卡实际留白超过四格；这个内边距对应原稿码图的 16px 边距。
    _center = n * .5;
    _grid = n + 2 * math.max(1.85, 4 - n * .12 / .70);
    _logoFraction = hole * .72 / _grid;
  }

  final _path = Path()..fillType = PathFillType.evenOdd;
  late final double _grid, _logoFraction, _center;
  late final QrBloom Function() _makeBloom;
  QrBloom? _bloom;

  double logoRadius(double side) => side * _logoFraction * .5;

  void paint(Canvas canvas, Rect rect, Paint paint, double progress) {
    final unit = rect.width / _grid;
    canvas.save();
    canvas.translate(rect.center.dx, rect.center.dy);
    canvas.scale(unit);
    canvas.translate(-_center, -_center);
    if (progress >= 1) {
      canvas.drawPath(_path, paint);
    } else if (progress > 0) {
      (_bloom ??= _makeBloom()).paint(canvas, progress, paint.color);
    }
    canvas.restore();
  }

  void finishIntro() {
    _bloom?.dispose();
    _bloom = null;
  }
}
