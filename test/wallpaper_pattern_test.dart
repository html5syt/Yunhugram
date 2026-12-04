import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/features/messages/wallpaper/desktop_wallpaper_pattern.dart';
import 'package:yunhugram/features/messages/wallpaper/wallpaper_edge_fade.dart';
import 'package:yunhugram/features/messages/wallpaper/wallpaper_pattern.dart';

void main() {
  testWidgets('上下边缘取样纯渐变，沿相反方向使用原版四个色标', (tester) async {
    await tester.runAsync(() async {
      final atlas = await _raster(128, 82, (canvas) {
        for (final (x, upper, lower) in [(1.0, 200, 100), (63.0, 120, 60)]) {
          for (final (y, red) in [(1.0, upper), (41.0, lower)]) {
            canvas.drawRect(
              ui.Rect.fromLTWH(x, y, 60, 40),
              ui.Paint()..color = ui.Color.fromARGB(255, red, 0, 0),
            );
          }
        }
      });
      addTearDown(atlas.dispose);
      final program = await ui.FragmentProgram.fromAsset(
        WallpaperEdgeFade.asset,
      );
      const bounds = ui.Rect.fromLTWH(2, 0, 60, 80);
      for (final edge in WallpaperFadeEdge.values) {
        final fade = WallpaperEdgeFade(program, edge);
        addTearDown(fade.dispose);
        final topEdge = edge == WallpaperFadeEdge.top;
        for (final (top, progress, upper, lower) in [
          (8, 0.0, 200, 100),
          (12, .5, 160, 80),
        ]) {
          final image = await _raster(64, 80, (canvas) {
            fade.paint(
              canvas,
              ui.Rect.fromLTWH(2, top.toDouble(), 60, 64),
              bounds,
              atlas,
              (const ui.Offset(1, 1), const ui.Offset(63, 1), progress),
            );
          });
          try {
            final pixels = (await image.toByteData())!;
            int sample(int y, int component) =>
                pixels.getUint8((y * 64 + 20) * 4 + component);
            expect(sample(top - 1, 3), 0);
            expect(sample(top + 64, 3), 0);
            for (final (i, alpha) in [0, 85, 157, 207].indexed) {
              final distance = i * 16;
              final y = topEdge ? top + 63 - distance : top + distance;
              final color = y < 40 ? upper : lower;
              expect(sample(y, 3), closeTo(alpha, 3));
              expect(sample(y, 0), closeTo(color * alpha / 255, 3));
            }
            expect(sample(topEdge ? top + 5 : top + 58, 3), 207);
          } finally {
            image.dispose();
          }
        }
      }
    });
  });

  testWidgets('壁纸用同一覆盖矩形取渐变和图案，只在图案内混合柔光', (tester) async {
    await tester.runAsync(() async {
      // 双倍宽的图案在方形壁纸里居中裁切，从左到右检查透明、半透明和不透明。
      final mask = await _raster(16, 8, (canvas) {
        canvas.drawRect(
          const ui.Rect.fromLTWH(7, 0, 2, 8),
          ui.Paint()..color = const ui.Color(0x80000000),
        );
        canvas.drawRect(const ui.Rect.fromLTWH(9, 0, 7, 8), ui.Paint());
      });
      final atlas = await _raster(372, 656, (canvas) {
        for (final (y, top, bottom) in [(1.0, 180, 140), (329.0, 160, 120)]) {
          for (final (x, delta) in [(1.0, 0), (63.0, -40)]) {
            for (final (dy, value) in [(0.0, top), (40.0, bottom)]) {
              canvas.drawRect(
                ui.Rect.fromLTWH(x, y + dy, 60, 40),
                ui.Paint()..color = ui.Color.fromARGB(255, value + delta, 0, 0),
              );
            }
          }
        }
      });
      final program = await ui.FragmentProgram.fromAsset(
        WallpaperPattern.asset,
      );
      final pattern = WallpaperPattern(program, mask);
      addTearDown(pattern.dispose);
      addTearDown(atlas.dispose);
      for (final (progress, intensity, expected) in [
        (0.0, 0.0, [180, 170, 160, 140, 130, 120]),
        (.5, 0.0, [160, 150, 140, 120, 110, 100]),
        (.5, .57, [0, 46, 91, 0, 34, 68]),
      ]) {
        final image = await _raster(12, 12, (canvas) {
          pattern.paint(
            canvas,
            const ui.Rect.fromLTWH(2, 2, 8, 8),
            atlas,
            const ui.Offset(1, 1),
            const ui.Offset(63, 1),
            progress,
            negativeIntensity: intensity,
          );
        });
        try {
          final pixels = (await image.toByteData())!;
          expect([
            for (final y in [3, 8])
              for (final x in [3, 5, 8]) pixels.getUint8((y * 12 + x) * 4),
          ], expected);
          expect(pixels.getUint8(3), 0);
        } finally {
          image.dispose();
        }
      }
    });
  });

  testWidgets('桌面图案按高度横向重复，换相时交叉渐变', (tester) async {
    await tester.runAsync(() async {
      final atlas = await _raster(778, 514, (canvas) {
        canvas.drawColor(const ui.Color(0xffb4b4b4), ui.BlendMode.src);
        canvas.drawRect(
          const ui.Rect.fromLTWH(580, 0, 66, 66),
          ui.Paint()..color = const ui.Color(0xff646464),
        );
      });
      addTearDown(atlas.dispose);
      final mask = await _raster(4, 8, (canvas) {
        canvas.drawRect(const ui.Rect.fromLTWH(0, 0, 2, 8), ui.Paint());
      });
      addTearDown(mask.dispose);
      final program = await ui.FragmentProgram.fromAsset(
        DesktopWallpaperPattern.asset,
      );
      final drawing = DesktopWallpaperPattern(program, atlas, mask);
      addTearDown(drawing.dispose);
      final image = await _raster(23, 18, (canvas) {
        drawing.paint(canvas, const ui.Size(23, 18), 1, 1, .5);
      });
      addTearDown(image.dispose);
      final pixels = (await image.toByteData())!;
      // 8 像素宽的中间一格从 x=8 开始，左半是黑色柔光。
      for (final (x, expected) in [
        (1, 112),
        (5, 140),
        (9, 112),
        (13, 140),
        (17, 112),
      ]) {
        expect(pixels.getUint8((9 * 23 + x) * 4), closeTo(expected, 2));
      }
    });
  });
}

Future<ui.Image> _raster(
  int width,
  int height,
  void Function(ui.Canvas) draw,
) async {
  final recorder = ui.PictureRecorder();
  draw(ui.Canvas(recorder));
  final picture = recorder.endRecording();
  try {
    return await picture.toImage(width, height);
  } finally {
    picture.dispose();
  }
}
