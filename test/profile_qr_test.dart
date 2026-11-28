import 'dart:ui' as ui;

import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr/qr.dart';
import 'package:yunhugram/features/profile/qr_image_reader.dart';

void main() {
  test('识别带透明留白的本地分享码', () async {
    const link = 'https://yhfx.jwznb.com/share?key=demo&ts=1754730310';
    final qr = QrImage(
      QrCode.fromData(data: link, errorCorrectLevel: QrErrorCorrectLevel.M),
    );
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final ink = ui.Paint()..color = const ui.Color(0xff000000);
    for (var row = 0; row < qr.moduleCount; row++) {
      for (var column = 0; column < qr.moduleCount; column++) {
        if (qr.isDark(row, column)) {
          canvas.drawRect(
            ui.Rect.fromLTWH(4.0 * (column + 4), 4.0 * (row + 4), 4, 4),
            ink,
          );
        }
      }
    }
    final picture = recorder.endRecording();
    final side = 4 * (qr.moduleCount + 8);
    final image = await picture.toImage(side, side);
    picture.dispose();
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
    image.dispose();
    expect(await readShareQr(XFile.fromData(png.buffer.asUint8List())), link);
  });
}
