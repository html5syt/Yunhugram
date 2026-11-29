import 'dart:math' as math;

import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/theme.dart';
import 'data.dart';
import 'preferences.dart';
import 'row.dart';
import 'tabs.dart';

/// 使用原版分类、分页图集和输入栏按键，不在消息中嵌入图片。
class ChatEmojiPanel extends StatefulWidget {
  const ChatEmojiPanel({
    required this.strings,
    required this.onEdit,
    this.desktop = false,
    super.key,
  });

  final Strings strings;
  final ValueChanged<String> onEdit;
  final bool desktop;

  @override
  State<ChatEmojiPanel> createState() => _ChatEmojiPanelState();
}

class _ChatEmojiPanelState extends State<ChatEmojiPanel> {
  final _prefs = ChatEmojiPreferences.instance;
  late final _recentSnapshot = _prefs.recent;
  late final _data = _prefs.ready ? ChatEmojiData.load() : _prepare();

  Future<ChatEmojiData> _prepare() async {
    final data = await ChatEmojiData.load();
    await _prefs.load(data);
    return data;
  }

  final _scroll = ScrollController();
  List<double> _starts = const [];
  int _selected = 0;

  static const _labels = [
    'emojiRecent',
    'emojiFaces',
    'emojiAnimals',
    'emojiFood',
    'emojiActivities',
    'emojiTravel',
    'emojiObjects',
    'emojiSymbols',
    'emojiFlags',
  ];

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_track);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _track() {
    if (_starts.isEmpty) return;
    final offset = _scroll.offset;
    final index = _scroll.position.extentAfter < 1 && offset > 0
        ? _starts.length - 1
        : _starts.lastIndexWhere((top) => top <= offset + 1);
    if (index >= 0 && index != _selected) setState(() => _selected = index);
  }

  void _goTo(int index) {
    if (!_scroll.hasClients) return;
    final offset = _starts[index].clamp(0.0, _scroll.position.maxScrollExtent);
    if (MediaQuery.disableAnimationsOf(context)) {
      _scroll.jumpTo(offset);
    } else {
      _scroll.animateTo(
        offset,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _pick(ChatEmojiData data, int id, {int? base}) {
    _prefs.record(data, id, base: base);
    widget.onEdit(data.symbols[id]);
  }

  Future<void> _hold(ChatEmojiData data, int base, Offset point) async {
    final variants = data.tones[base];
    if (variants == null) return;
    final palette = TgTheme.of(context);
    final size = MediaQuery.sizeOf(context);
    final cell = math.min(39.0, (size.width - 16) / (1 + variants.length));
    final width = cell * (1 + variants.length);
    final left = (point.dx - width / 2)
        .clamp(8.0, math.max(8.0, size.width - width - 8))
        .toDouble();
    final top = math.max<double>(
      MediaQuery.paddingOf(context).top,
      point.dy - cell - 22,
    );
    final picked = await showGeneralDialog<int>(
      context: context,
      barrierLabel: widget.strings('back'),
      barrierColor: const Color(0x00000000),
      barrierDismissible: true,
      transitionDuration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : Tg.duration,
      pageBuilder: (context, _, _) => Stack(
        children: [
          Positioned(
            left: left,
            top: top,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: palette.panel.surface,
                borderRadius: BorderRadius.circular(14),
                boxShadow: const [
                  BoxShadow(color: Color(0x30000000), blurRadius: 8),
                ],
              ),
              child: ChatEmojiRow(
                data: data,
                ids: [base, ...variants],
                cell: cell,
                glyph: math.min(cell, 32),
                onTap: (id) => Navigator.pop(context, id),
              ),
            ),
          ),
        ],
      ),
      transitionBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    );
    if (!mounted || picked == null) return;
    setState(() => _pick(data, picked, base: base));
  }

  Widget _grid(ChatEmojiData data, double width, bool tablet, Color ink) {
    final columns = math.max(
      1,
      widget.desktop ? (width - 10) ~/ 34 : width ~/ (tablet ? 60 : 45),
    );
    final cell = (width - 10) / columns;
    final sections = [
      [
        ..._recentSnapshot,
        ...data.recent.where((id) => !_recentSnapshot.contains(id)),
      ].take(ChatEmojiPreferences.recentLimit).toList(),
      ...data.groups,
    ];
    final starts = <double>[];
    const headerHeight = 30.0;
    var height = 0.0;
    for (final section in sections) {
      starts.add(height);
      height +=
          headerHeight + ((section.length + columns - 1) ~/ columns) * cell;
    }
    _starts = starts;
    return CustomScrollView(
      controller: _scroll,
      scrollCacheExtent: ScrollCacheExtent.pixels(cell * 2),
      slivers: [
        for (var group = 0; group < sections.length; group++) ...[
          SliverToBoxAdapter(
            child: SizedBox(
              height: headerHeight,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    widget.strings(_labels[group]),
                    style: Tg.text(14, color: ink),
                  ),
                ),
              ),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 5),
            sliver: SliverFixedExtentList.builder(
              itemExtent: cell,
              itemCount: (sections[group].length + columns - 1) ~/ columns,
              itemBuilder: (context, row) {
                final section = sections[group];
                final base = section.sublist(
                  row * columns,
                  math.min((row + 1) * columns, section.length),
                );
                final variants = {
                  for (final id in base) _prefs.toneFor(id): id,
                };
                return ChatEmojiRow(
                  data: data,
                  ids: [for (final id in base) _prefs.toneFor(id)],
                  cell: cell,
                  glyph: math.min(cell, tablet ? 40 : 32),
                  onTap: (id) => _pick(data, id),
                  onHold: (id, point) => _hold(data, variants[id] ?? id, point),
                );
              },
            ),
          ),
        ],
        SliverToBoxAdapter(
          child: SizedBox(height: MediaQuery.viewPaddingOf(context).bottom),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final dark = palette.brightness == Brightness.dark;
    final ink = dark ? const Color(0xff7d7d7e) : const Color(0xff828b94);
    final surface = widget.desktop
        ? palette.desktopComposer.surface
        : dark
        ? const Color(0xff1e1e1f)
        : const Color(0xfff0f2f5);
    return ColoredBox(
      color: surface,
      child: FutureBuilder<ChatEmojiData>(
        future: _data,
        builder: (context, snapshot) {
          final data = snapshot.data;
          if (data == null) {
            return snapshot.hasError
                ? Center(
                    child: Text(
                      widget.strings('emojiUnavailable'),
                      style: Tg.text(14, color: palette.secondaryText),
                    ),
                  )
                : const SizedBox.expand();
          }
          return Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: ChatEmojiTabs(
                      labels: [for (final key in _labels) widget.strings(key)],
                      selected: _selected,
                      dark: dark,
                      onTap: _goTo,
                    ),
                  ),
                  SizedBox(
                    width: 40,
                    height: 36,
                    child: TgButton(
                      padding: EdgeInsets.zero,
                      label: widget.strings('emojiBackspace'),
                      onPressed: () => widget.onEdit(''),
                      child: Center(
                        child: TgIcon(
                          'smiles_tab_clear',
                          color: dark
                              ? const Color(0xff6e6e6f)
                              : const Color(0xff8c9197),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, bounds) => _grid(
                    data,
                    bounds.maxWidth,
                    MediaQuery.sizeOf(context).shortestSide >= 600,
                    ink,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
