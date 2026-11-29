import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:yunhugram/features/messages/gallery/preview.dart';
import 'package:yunhugram/features/messages/gallery/tile.dart';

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
}
