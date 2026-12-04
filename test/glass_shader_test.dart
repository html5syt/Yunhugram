import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/ui/glass/glass_sampling.dart';
import 'package:yunhugram/ui/glass/glass_surface.dart';

void main() {
  testWidgets('玻璃只在边缘改动采样位置', (tester) async {
    await tester.runAsync(() async {
      const side = 32;
      final source = _image(side, (canvas) {
        canvas.drawColor(const ui.Color(0xff00ff00), ui.BlendMode.src);
        canvas.drawRect(
          const ui.Rect.fromLTWH(0, 0, 32, 8),
          ui.Paint()..color = const ui.Color(0xff0000ff),
        );
      });
      final program = await ui.FragmentProgram.fromAsset(
        'shaders/liquid_glass.frag',
      );
      final shader = program.fragmentShader()
        ..setImageSampler(0, source)
        ..setFloat(2, 1 / side)
        ..setFloat(3, 1 / side)
        ..setFloat(4, 16)
        ..setFloat(5, 16)
        ..setFloat(6, 0)
        ..setFloat(7, 4)
        ..setFloat(8, 1)
        ..setFloat(10, 1)
        ..setFloat(12, .85);
      addTearDown(source.dispose);
      addTearDown(shader.dispose);

      Future<List<int>> sample({required bool lens}) async {
        shader.setFloat(7, lens ? 4 : .1);
        final image = _image(side, (canvas) {
          canvas.drawRect(
            const ui.Rect.fromLTWH(0, 0, 32, 32),
            ui.Paint()..shader = shader,
          );
        });
        try {
          final pixels = (await image.toByteData())!;
          int green(int y) => pixels.getUint8((y * side + 16) * 4 + 1);
          return [green(0), green(16)];
        } finally {
          image.dispose();
        }
      }

      expect(await sample(lens: false), [217, 255]);
      expect(await sample(lens: true), [255, 255]);
      shader.setFloat(12, .08);
      expect((await sample(lens: false)).first, lessThan(32));
    });
  });
  testWidgets('玻璃忽略渐隐，倒序历史在滚动后更新区域取样', (tester) async {
    tester.view.physicalSize = const Size(160, 144);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    const scene = ValueKey('scene');
    await tester.runAsync(
      () => ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag'),
    );
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: scene,
          child: TgGlassScene(
            child: Stack(
              fit: StackFit.expand,
              children: [
                const TgGlassBoxSource(
                  child: ColoredBox(color: Color(0xffffffff)),
                ),
                CustomScrollView(
                  controller: scroll,
                  reverse: true,
                  slivers: const [
                    PinnedHeaderSliver(child: SizedBox(height: 10)),
                    TgGlassSliverSource(
                      sliver: SliverToBoxAdapter(
                        child: Column(
                          children: [
                            SizedBox(
                              height: 70,
                              child: ColoredBox(
                                color: Color(0xff0000ff),
                                child: SizedBox.expand(),
                              ),
                            ),
                            SizedBox(
                              height: 80,
                              child: ColoredBox(
                                color: Color(0xff00ff00),
                                child: SizedBox.expand(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const ColoredBox(color: Color(0xffff0000)),
                const Positioned(
                  left: 14,
                  top: 26,
                  width: 48,
                  height: 28,
                  child: TgGlassSurface(radius: 14, child: SizedBox.expand()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(scene),
    );
    Future<List<int>> center() async => (await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      try {
        final bytes = (await image.toByteData())!;
        final offset = (80 * image.width + 76) * 4;
        return [bytes.getUint8(offset + 1), bytes.getUint8(offset + 2)];
      } finally {
        image.dispose();
      }
    }))!;

    final green = await center();
    expect(green[0] - green[1], greaterThan(30));
    scroll.jumpTo(76);
    await tester.pump();
    final blue = await center();
    expect(blue[1] - blue[0], greaterThan(30));
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}

ui.Image _image(int side, void Function(ui.Canvas) draw) {
  final recorder = ui.PictureRecorder();
  draw(ui.Canvas(recorder));
  final picture = recorder.endRecording();
  try {
    return picture.toImageSync(side, side);
  } finally {
    picture.dispose();
  }
}
