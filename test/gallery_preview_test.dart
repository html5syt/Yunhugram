import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:yunhugram/features/messages/gallery/preview.dart';
import 'package:yunhugram/features/messages/gallery/tile.dart';
import 'package:yunhugram/features/messages/media/photo_zoom.dart';

AssetEntity photo(String id) =>
    AssetEntity(id: id, typeInt: 1, width: 1200, height: 1600);

void main() {
  test('预览与网格按勾选顺序发送，取消再选移到末尾', () {
    final first = photo('1'), second = photo('2'), third = photo('3');
    final chosen = <String, AssetEntity>{};
    for (final item in [first, second, third, first, first]) {
      toggleGallerySelection(chosen, item, 2);
    }
    expect(chosen.values, [second, first]);
  });

  testWidgets('相册缩略图的预览和勾选分别响应点击', (tester) async {
    var previews = 0, selections = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox.square(
            dimension: 100,
            child: GalleryTile(
              asset: photo('1'),
              order: 0,
              label: '照片',
              selectionLabel: '选择',
              onPreview: () => previews++,
              onSelect: () => selections++,
            ),
          ),
        ),
      ),
    );
    final tile = find.byType(GalleryTile);
    await tester.tap(tile);
    await tester.tapAt(tester.getTopRight(tile) + const Offset(-17, 17));
    expect((previews, selections), (1, 1));
  });

  testWidgets('照片放大不翻页，复位后可继续滑动', (tester) async {
    final image = MemoryImage(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAyAAAADIAQAAAAA49Li3AAAAX0lEQVR42u3NMQEAAAwCIPuX1hZ7BgVID0QikUgkEolEIpFIJBKJRCKRSCQSiUQikUgkEolEIpFIJBKJRCKRSCQSiUQikUgkEolEIpFIJBKJRCKRSCQSiUQikUgkX5IBeHjWZI7eCDAAAAAASUVORK5CYII=',
      ),
    );
    final pages = PageController();
    addTearDown(pages.dispose);
    final zoomed = ValueNotifier(false);
    addTearDown(zoomed.dispose);
    final key = GlobalKey();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            width: 400,
            height: 500,
            child: ValueListenableBuilder(
              valueListenable: zoomed,
              builder: (_, locked, child) => PageView(
                controller: pages,
                physics: locked ? const NeverScrollableScrollPhysics() : null,
                children: [
                  ChatPhotoZoom(
                    key: key,
                    image: image,
                    onZoomChanged: (value) => zoomed.value = value,
                  ),
                  const SizedBox.expand(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(() => precacheImage(image, key.currentContext!));
    await tester.pumpAndSettle();

    final viewer = find.byKey(key), photo = find.byType(RawImage);
    final center = tester.getCenter(viewer);
    final focal = center + const Offset(80, 25);
    Future<void> doubleTap() async {
      await tester.tapAt(focal);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(focal);
      await tester.pumpAndSettle();
    }

    await doubleTap();
    expect(zoomed.value, isTrue);
    expect(tester.getCenter(photo), center - const Offset(160, 0));
    await tester.dragFrom(center, const Offset(-300, 0));
    await tester.pumpAndSettle();
    expect(pages.page, 0);
    expect(tester.getCenter(photo), center - const Offset(400, 0));
    await doubleTap();
    expect(zoomed.value, isFalse);

    final left = await tester.startGesture(center - const Offset(25, 0));
    final right = await tester.startGesture(center + const Offset(25, 0));
    await left.moveBy(const Offset(-45, 0));
    await right.moveBy(const Offset(45, 0));
    await left.moveBy(const Offset(-90, 0));
    await right.moveBy(const Offset(90, 0));
    await left.up();
    await right.up();
    await tester.pumpAndSettle();
    expect(zoomed.value, isTrue);
    expect(tester.getBottomRight(photo).dx - tester.getTopLeft(photo).dx, 1200);

    await doubleTap();
    expect(tester.getCenter(photo), center);
    await tester.dragFrom(center, const Offset(-320, 0));
    await tester.pumpAndSettle();
    expect(pages.page, 1);
  });
}
