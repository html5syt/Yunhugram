import 'dart:math' as math;

import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/theme/theme.dart';
import 'data.dart';
import 'overlays.dart';
import 'preferences.dart';
import 'row.dart';

/// 计算当前宽度下每行展示的表情列数。
int emojiGridColumns(double width, {required bool desktop, required bool tablet}) =>
    math.max(1, desktop ? (width - 10) ~/ 34 : width ~/ (tablet ? 60 : 45));

/// 构建整行表情网格列表，每行由单个自绘组件完成渲染。
Widget buildEmojiRowsSliver({
  required ChatEmojiData data,
  required ChatEmojiPreferences prefs,
  required List<int> ids,
  required int columns,
  required double cell,
  required bool desktop,
  required bool tablet,
  required ValueChanged<int> onTap,
  required void Function(int base, Offset point) onHold,
  bool useSavedTone = true,
}) => SliverPadding(
  padding: const EdgeInsets.symmetric(horizontal: 5),
  sliver: SliverFixedExtentList.builder(
    itemExtent: cell,
    itemCount: (ids.length + columns - 1) ~/ columns,
    itemBuilder: (context, row) {
      final base = ids.sublist(
        row * columns,
        math.min((row + 1) * columns, ids.length),
      );
      final variant = {
        for (final id in base) (useSavedTone ? prefs.toneFor(id) : id): id,
      };
      return ChatEmojiRow(
        data: data,
        ids: variant.keys.toList(growable: false),
        cell: cell,
        glyph: math.min(
          cell,
          desktop
              ? 26
              : tablet
              ? 40
              : 32,
        ),
        onTap: onTap,
        onHold: (id, point) => onHold(variant[id] ?? id, point),
      );
    },
  ),
);

/// 表情分类浏览网格，同时回传各分组起始滚动位置以便顶部或底部标签联动。
class EmojiCategoryGrid extends StatelessWidget {
  const EmojiCategoryGrid({
    required this.data,
    required this.prefs,
    required this.recentSnapshot,
    required this.labels,
    required this.strings,
    required this.controller,
    required this.width,
    required this.desktop,
    required this.tablet,
    required this.searchActive,
    required this.searchHeight,
    required this.ink,
    required this.onStartsComputed,
    required this.onTap,
    required this.onHold,
    super.key,
  });

  final ChatEmojiData data;
  final ChatEmojiPreferences prefs;
  final List<int> recentSnapshot;
  final List<String> labels;
  final Strings strings;
  final ScrollController controller;
  final double width;
  final bool desktop;
  final bool tablet;
  final bool searchActive;
  final double searchHeight;
  final Color ink;
  final ValueChanged<List<double>> onStartsComputed;
  final ValueChanged<int> onTap;
  final void Function(int base, Offset point) onHold;

  @override
  Widget build(BuildContext context) {
    final columns = emojiGridColumns(width, desktop: desktop, tablet: tablet);
    final cell = math.max(1.0, (width - 10) / columns);
    final sections = [
      [
        ...recentSnapshot,
        ...data.recent.where((id) => !recentSnapshot.contains(id)),
      ].take(ChatEmojiPreferences.recentLimit).toList(),
      ...data.groups,
    ];
    final starts = <double>[];
    const headerHeight = 30.0;
    var height = searchActive ? 0.0 : searchHeight;
    for (final section in sections) {
      starts.add(height);
      height +=
          headerHeight + ((section.length + columns - 1) ~/ columns) * cell;
    }
    onStartsComputed(starts);
    return CustomScrollView(
      controller: controller,
      scrollCacheExtent: ScrollCacheExtent.pixels(cell * 2),
      slivers: [
        if (!searchActive)
          SliverToBoxAdapter(child: SizedBox(height: searchHeight)),
        for (var group = 0; group < sections.length; group++) ...[
          SliverToBoxAdapter(
            child: SizedBox(
              height: headerHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    strings(labels[group]),
                    style: Tg.text(14, color: ink),
                  ),
                ),
              ),
            ),
          ),
          buildEmojiRowsSliver(
            data: data,
            prefs: prefs,
            ids: sections[group],
            columns: columns,
            cell: cell,
            desktop: desktop,
            tablet: tablet,
            onTap: onTap,
            onHold: onHold,
          ),
        ],
        SliverToBoxAdapter(
          child: SizedBox(
            height: desktop ? 0 : MediaQuery.paddingOf(context).bottom,
          ),
        ),
      ],
    );
  }
}

/// 表情搜索结果网格，无匹配项时展示空状态。
class EmojiSearchResultsGrid extends StatelessWidget {
  const EmojiSearchResultsGrid({
    required this.data,
    required this.prefs,
    required this.ids,
    required this.strings,
    required this.controller,
    required this.width,
    required this.desktop,
    required this.tablet,
    required this.searchActive,
    required this.searchHeight,
    required this.ink,
    required this.onTap,
    required this.onHold,
    this.useSavedTone = true,
    super.key,
  });

  final ChatEmojiData data;
  final ChatEmojiPreferences prefs;
  final List<int> ids;
  final Strings strings;
  final ScrollController controller;
  final double width;
  final bool desktop;
  final bool tablet;
  final bool searchActive;
  final double searchHeight;
  final Color ink;
  final ValueChanged<int> onTap;
  final void Function(int base, Offset point) onHold;
  final bool useSavedTone;

  @override
  Widget build(BuildContext context) {
    final columns = emojiGridColumns(width, desktop: desktop, tablet: tablet);
    final cell = math.max(1.0, (width - 10) / columns);
    return CustomScrollView(
      controller: controller,
      scrollCacheExtent: ScrollCacheExtent.pixels(cell * 2),
      slivers: [
        if (!searchActive)
          SliverToBoxAdapter(child: SizedBox(height: searchHeight)),
        if (ids.isNotEmpty)
          buildEmojiRowsSliver(
            data: data,
            prefs: prefs,
            ids: ids,
            columns: columns,
            cell: cell,
            desktop: desktop,
            tablet: tablet,
            onTap: onTap,
            onHold: onHold,
            useSavedTone: useSavedTone,
          )
        else
          SliverFillRemaining(
            child: EmojiSearchEmpty(
              desktop: desktop,
              strings: strings,
              ink: ink,
            ),
          ),
      ],
    );
  }
}
