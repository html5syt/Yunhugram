import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import '../../l10n/strings.dart';
import '../../ui/theme/theme.dart';
import 'challenge.dart';

/// 自绘图像拼图的缩放布局；提交和键盘调整都使用同一实际位移。
class SliderPuzzle extends StatefulWidget {
  const SliderPuzzle({
    required this.challenge,
    required this.x,
    required this.onChanged,
    required this.strings,
    super.key,
  });
  final Challenge challenge;
  final double x;
  final ValueChanged<double> onChanged;
  final Strings strings;

  @override
  State<SliderPuzzle> createState() => _SliderPuzzleState();
}

class _SliderPuzzleState extends State<SliderPuzzle> {
  static const _thumbExtent = 48.0;
  double? _grabOffset;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final palette = TgTheme.of(context);
      final c = widget.challenge;
      final x = widget.x;
      final onChanged = widget.onChanged;
      final strings = widget.strings;
      final width = constraints.maxWidth;
      final scale = width / c.width;
      final maximum = c.width - c.tileWidth;
      final travel = width - _thumbExtent;
      final thumbLeft = travel > 0 && maximum > 0 ? x / maximum * travel : 0.0;
      final next = (x + maximum * .05).clamp(0.0, maximum);
      final previous = (x - maximum * .05).clamp(0.0, maximum);
      String percent(double value) =>
          '${maximum > 0 ? (value / maximum * 100).round() : 0}%';
      return Column(
        children: [
          SizedBox(
            height: c.height * scale,
            width: width,
            child: Stack(
              children: [
                Positioned.fill(
                  child: Image.memory(
                    c.background,
                    fit: BoxFit.fill,
                    excludeFromSemantics: true,
                  ),
                ),
                Positioned(
                  left: x * scale,
                  top: c.tileY * scale,
                  width: c.tileWidth * scale,
                  height: c.tileHeight * scale,
                  child: Image.memory(
                    c.tile!,
                    fit: BoxFit.fill,
                    excludeFromSemantics: true,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Semantics(
            label: strings('slide'),
            slider: true,
            value: percent(x),
            increasedValue: x < maximum ? percent(next) : null,
            decreasedValue: x > 0 ? percent(previous) : null,
            onIncrease: x < maximum ? () => onChanged(next) : null,
            onDecrease: x > 0 ? () => onChanged(previous) : null,
            child: GestureDetector(
              dragStartBehavior: DragStartBehavior.down,
              onHorizontalDragDown: (event) {
                final offset = event.localPosition.dx - thumbLeft;
                _grabOffset = offset >= 0 && offset <= _thumbExtent
                    ? offset
                    : null;
              },
              onHorizontalDragUpdate: (event) {
                if (_grabOffset case final grab? when travel > 0) {
                  // 指针相对滑轨取坐标；滑块的行程和拼图的行程不同。
                  onChanged(c.rawX(event.localPosition.dx - grab, travel));
                }
              },
              onHorizontalDragEnd: (_) => _grabOffset = null,
              onHorizontalDragCancel: () => _grabOffset = null,
              child: SizedBox(
                height: _thumbExtent,
                width: width,
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: palette.panel.recessed,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Center(
                          child: Text(
                            strings('slide'),
                            style: Tg.text(13, color: palette.panel.hint),
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: thumbLeft,
                      child: SizedBox.square(
                        dimension: _thumbExtent,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: palette.floating.fill,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Center(
                            child: TgIcon(
                              'msg_arrowright',
                              color: palette.floating.ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}
