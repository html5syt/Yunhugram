import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:yunhugram/ui/glass_surface.dart';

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
        ..setFloat(0, 32)
        ..setFloat(1, 32)
        ..setFloat(2, 32)
        ..setFloat(3, 32)
        ..setFloat(4, 16)
        ..setFloat(5, 16)
        ..setFloat(6, 16)
        ..setFloat(7, 16)
        ..setFloat(8, 0)
        ..setFloat(9, 4);
      for (var i = 10; i < 16; i++) {
        shader.setFloat(i, 1);
      }
      addTearDown(source.dispose);
      addTearDown(shader.dispose);

      Future<List<int>> sample({required bool lens}) async {
        shader.setFloat(2, lens ? 32 : 64);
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

      expect(await sample(lens: true), [255, 255]);
      final [edge, middle] = await sample(lens: false);
      expect(edge, inInclusiveRange(193, 195));
      expect(middle, 255);
      for (var i = 10; i < 16; i++) {
        shader.setFloat(i, 37 / 255);
      }
      expect(await sample(lens: true), everyElement(inInclusiveRange(69, 71)));
      expect((await sample(lens: false)).first, inInclusiveRange(27, 29));
    });
  });
  testWidgets('液态玻璃用窗口坐标折射底层内容', (tester) async {
    tester.view.physicalSize = const Size(160, 144);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    const scene = ValueKey('scene');
    await tester.runAsync(
      () => ui.FragmentProgram.fromAsset('shaders/liquid_glass.frag'),
    );
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: RepaintBoundary(
          key: scene,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ColoredBox(color: Color(0xff00ff00)),
              Positioned(
                left: 0,
                right: 0,
                top: 14,
                height: 7,
                child: ColoredBox(color: Color(0xffff0000)),
              ),
              Positioned(
                left: 14,
                top: 17,
                width: 48,
                height: 28,
                child: TgGlassSurface(radius: 14, child: SizedBox.expand()),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final layer = tester.layers.whereType<BackdropFilterLayer>().single;
    expect(layer.filter!.debugShortDescription, 'shader');
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(scene),
    );
    final channels = await tester.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 2);
      try {
        final pixels = (await image.toByteData())!;
        return [
          for (final y in [31, 36, 66])
            [
              for (final channel in [0, 1, 2])
                pixels.getUint8((y * image.width + 76) * 4 + channel),
            ],
        ];
      } finally {
        image.dispose();
      }
    });
    expect(channels![0][0], greaterThan(245));
    expect(channels[0].skip(1), [0, 0]);
    expect(channels[1][1], 255);
    expect(channels[1][0], inInclusiveRange(215, 218));
    expect(channels[2][0], inInclusiveRange(215, 218));
  }, skip: !ui.ImageFilter.isShaderFilterSupported);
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
