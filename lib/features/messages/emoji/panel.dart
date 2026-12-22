import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/button.dart';
import '../../../ui/theme/theme.dart';
import 'data.dart';
import 'grid.dart';
import 'overlays.dart';
import 'preferences.dart';
import 'search.dart';
import 'search_field.dart';
import 'sticker_grid.dart';
import 'sticker_packs_view.dart';
import 'tabs.dart';

/// 表情选择面板，按平台对照 Telegram 的分类、图集网格、搜索栏和标签栏布局。
class ChatEmojiPanel extends StatefulWidget {
  const ChatEmojiPanel({
    required this.strings,
    required this.onEdit,
    this.client,
    this.selfId,
    this.onPickSticker,
    this.desktop = false,
    this.onSearchModeChanged,
    super.key,
  });

  final Strings strings;
  final ValueChanged<String> onEdit;
  final CoreClient? client;
  final String? selfId;
  final ValueChanged<StickerPick>? onPickSticker;
  final bool desktop;
  final ValueChanged<bool>? onSearchModeChanged;

  @override
  ChatEmojiPanelState createState() => ChatEmojiPanelState();
}

class ChatEmojiPanelState extends State<ChatEmojiPanel> {
  final _prefs = ChatEmojiPreferences.instance;
  late final _recentSnapshot = _prefs.recent;
  late final _data = _prefs.ready ? ChatEmojiData.load() : _prepare();

  final _scroll = ScrollController();
  final _resultScroll = ScrollController();
  final _searchInput = TextEditingController();
  final _searchFocus = FocusNode();
  final _query = ValueNotifier('');

  bool _searchActive = false;
  List<double> _starts = const [];
  int _selected = 0;
  final _stickerPacks = GlobalKey<ChatStickerPacksViewState>();
  int _mode = 0; // 0=表情, 1=贴纸, 2=收藏

  double get _searchHeight => ChatEmojiSearchField.height(widget.desktop);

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

  Future<ChatEmojiData> _prepare() async {
    final data = await ChatEmojiData.load();
    await _prefs.load(data);
    return data;
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_track);
    _searchInput.addListener(_onQuery);
    _searchFocus.addListener(_onSearchFocus);
  }

  @override
  void dispose() {
    _scroll.dispose();
    _resultScroll.dispose();
    _searchInput.dispose();
    _searchFocus.dispose();
    _query.dispose();
    super.dispose();
  }

  void _onQuery() {
    final query = _searchInput.text.trim();
    if (_query.value == query) return;
    if (_resultScroll.hasClients) _resultScroll.jumpTo(0);
    _query.value = query;
  }

  void _onSearchFocus() {
    if (widget.desktop || _searchActive || !_searchFocus.hasFocus) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    setState(() => _searchActive = true);
    widget.onSearchModeChanged?.call(true);
  }

  /// 退出表情或贴纸搜索状态并清空关键词，返回本次是否处理了返回动作。
  bool closeSearch() {
    if (_stickerPacks.currentState?.closeSearch() == true) {
      if (_searchActive) {
        setState(() => _searchActive = false);
      }
      return true;
    }
    if (!_searchActive && _searchInput.text.isEmpty) return false;
    _searchInput.clear();
    if (_searchActive) {
      _searchFocus.unfocus();
      setState(() => _searchActive = false);
      widget.onSearchModeChanged?.call(false);
    }
    return true;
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
    final offset = (index == 0 ? 0.0 : _starts[index]).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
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
    final picked = await showEmojiTonePicker(
      context: context,
      strings: widget.strings,
      data: data,
      base: base,
      point: point,
    );
    if (!mounted || picked == null) return;
    setState(() => _pick(data, picked, base: base));
  }

  Widget _content(ChatEmojiData data, Color surface, Color ink) =>
      LayoutBuilder(
        builder: (context, bounds) {
          final tablet = MediaQuery.sizeOf(context).shortestSide >= 600;
          return ClipRect(
            child: Stack(
              children: [
                Positioned.fill(
                  top: _searchActive ? _searchHeight : 0,
                  child: ValueListenableBuilder(
                    valueListenable: _query,
                    builder: (context, query, _) {
                      if (query.isEmpty) {
                        return EmojiCategoryGrid(
                          data: data,
                          prefs: _prefs,
                          recentSnapshot: _recentSnapshot,
                          labels: _labels,
                          strings: widget.strings,
                          controller: _scroll,
                          width: bounds.maxWidth,
                          desktop: widget.desktop,
                          tablet: tablet,
                          searchActive: _searchActive,
                          searchHeight: _searchHeight,
                          ink: ink,
                          onStartsComputed: (starts) => _starts = starts,
                          onTap: (id) => _pick(data, id),
                          onHold: (base, point) => _hold(data, base, point),
                        );
                      }
                      final exact = ChatEmojiSearch.exact(data, query);
                      if (exact != null) {
                        return EmojiSearchResultsGrid(
                          data: data,
                          prefs: _prefs,
                          ids: exact,
                          strings: widget.strings,
                          controller: _resultScroll,
                          width: bounds.maxWidth,
                          desktop: widget.desktop,
                          tablet: tablet,
                          searchActive: _searchActive,
                          searchHeight: _searchHeight,
                          ink: ink,
                          useSavedTone: false,
                          onTap: (id) => _pick(data, id),
                          onHold: (base, point) => _hold(data, base, point),
                        );
                      }
                      return FutureBuilder(
                        future: ChatEmojiSearch.load(
                          widget.strings.locale.languageCode,
                        ),
                        builder: (context, snapshot) =>
                            snapshot.connectionState == ConnectionState.done
                            ? EmojiSearchResultsGrid(
                                data: data,
                                prefs: _prefs,
                                ids: snapshot.data?.find(query) ?? const [],
                                strings: widget.strings,
                                controller: _resultScroll,
                                width: bounds.maxWidth,
                                desktop: widget.desktop,
                                tablet: tablet,
                                searchActive: _searchActive,
                                searchHeight: _searchHeight,
                                ink: ink,
                                onTap: (id) => _pick(data, id),
                                onHold: (base, point) =>
                                    _hold(data, base, point),
                              )
                            : const SizedBox.expand(),
                      );
                    },
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: ValueListenableBuilder(
                    valueListenable: _query,
                    child: ChatEmojiSearchField(
                      controller: _searchInput,
                      focus: _searchFocus,
                      strings: widget.strings,
                      desktop: widget.desktop,
                      active: _searchActive,
                      surface: surface,
                      ink: ink,
                      onClose: closeSearch,
                    ),
                    builder: (context, query, child) {
                      final scroll = query.isEmpty ? _scroll : _resultScroll;
                      return CallbackShortcuts(
                        bindings: {
                          if (widget.desktop && query.isNotEmpty)
                            const SingleActivator(LogicalKeyboardKey.escape):
                                closeSearch,
                        },
                        child: AnimatedBuilder(
                          animation: scroll,
                          child: child,
                          builder: (context, child) {
                            final offset = _searchActive || !scroll.hasClients
                                ? 0.0
                                : scroll.offset.clamp(0.0, _searchHeight);
                            return ExcludeSemantics(
                              excluding: offset >= _searchHeight,
                              child: Transform.translate(
                                offset: Offset(0, -offset),
                                child: child,
                              ),
                            );
                          },
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
          );
        },
      );

  Widget _tabs(bool dark) => Row(
    children: [
      Expanded(
        child: ChatEmojiTabs(
          labels: [for (final key in _labels) widget.strings(key)],
          selected: _selected,
          dark: dark,
          onTap: (index) {
            _searchInput.clear();
            if (_scroll.hasClients) {
              _goTo(index);
            } else {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted) _goTo(index);
              });
            }
          },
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
              color: dark ? const Color(0xff6e6e6f) : const Color(0xff8c9197),
            ),
          ),
        ),
      ),
    ],
  );


  Widget _desktopModeBar(TgPalette palette) {
    final s = widget.strings;
    final labels = [s('emojiTab'), s('stickersTab'), s('favoritesTab')];
    final reduced = MediaQuery.disableAnimationsOf(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.divider, width: 0.5)),
      ),
      child: SizedBox(
        height: 40,
        child: Stack(
          children: [
            Row(
              children: [
                for (var i = 0; i < labels.length; i++)
                  Expanded(
                    child: TgButton(
                      key: ValueKey('emoji_mode_tab_$i'),
                      onPressed: () {
                        if (_mode == i) return;
                        if (_searchActive) closeSearch();
                        setState(() => _mode = i);
                      },
                      padding: EdgeInsets.zero,
                      child: Center(
                        child: Text(
                          labels[i],
                          maxLines: 1,
                          style: Tg.text(
                            13,
                            color: _mode == i
                                ? palette.accentText
                                : palette.secondaryText,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 2,
              child: LayoutBuilder(
                builder: (_, box) {
                  final tabW = box.maxWidth / labels.length;
                  const indicatorW = 42.0;
                  final left = tabW * _mode + (tabW - indicatorW) / 2;
                  return Stack(
                    children: [
                      AnimatedPositioned(
                        duration: reduced
                            ? Duration.zero
                            : const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        left: left.clamp(0.0, box.maxWidth - indicatorW),
                        top: 0,
                        bottom: 0,
                        width: indicatorW,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: palette.accentText,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(2),
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _mobileModeBar(TgPalette palette, bool dark) {
    final s = widget.strings;
    final labels = [s('emojiTab'), s('stickersTab'), s('favoritesTab')];
    final reduced = MediaQuery.disableAnimationsOf(context);
    final pillBg = palette.panel.surface.withValues(alpha: dark ? 0.92 : 0.94);
    final activeBg = dark
        ? palette.primaryText.withValues(alpha: 0.14)
        : palette.groupedSurface;
    final shadow = dark ? const Color(0x55000000) : const Color(0x22000000);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: pillBg,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(
                color: palette.divider.withValues(alpha: 0.6),
                width: 0.5,
              ),
              boxShadow: [
                BoxShadow(color: shadow, blurRadius: 12, offset: const Offset(0, 3)),
              ],
            ),
            child: Padding(
              padding: const EdgeInsets.all(3),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (var i = 0; i < labels.length; i++)
                    GestureDetector(
                      key: ValueKey('emoji_mode_tab_$i'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (_mode == i) return;
                        if (_searchActive) closeSearch();
                        setState(() => _mode = i);
                      },
                      child: AnimatedContainer(
                        duration: reduced
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 15,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: _mode == i ? activeBg : const Color(0x00000000),
                          borderRadius: BorderRadius.circular(17),
                        ),
                        child: Text(
                          labels[i],
                          style: Tg.text(
                            13,
                            color: _mode == i
                                ? palette.primaryText
                                : palette.secondaryText,
                            weight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          if (_mode == 1) ...[
            const SizedBox(width: 8),
            DecoratedBox(
              decoration: BoxDecoration(
                color: pillBg,
                shape: BoxShape.circle,
                border: Border.all(
                  color: palette.divider.withValues(alpha: 0.6),
                  width: 0.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: shadow,
                    blurRadius: 12,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: TgButton(
                key: const ValueKey('sticker_pack_settings_btn'),
                label: s('stickerPackManage'),
                radius: 20,
                padding: const EdgeInsets.all(8),
                onPressed: () => _stickerPacks.currentState?.openManager(),
                child: TgIcon(
                  'msg_settings',
                  size: 19,
                  color: palette.secondaryText,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final dark = palette.brightness == Brightness.dark;
    final ink = dark ? const Color(0xff8c8c8e) : const Color(0xff94a1af);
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
          final tabs = TweenAnimationBuilder<double>(
            tween: Tween(end: _searchActive ? 0 : 1),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            curve: const Cubic(.25, .1, .25, 1),
            child: _tabs(dark),
            builder: (context, height, child) => ClipRect(
              child: Align(
                heightFactor: height,
                alignment: Alignment.bottomCenter,
                child: IgnorePointer(
                  ignoring: _searchActive,
                  child: ExcludeSemantics(
                    excluding: _searchActive,
                    child: child,
                  ),
                ),
              ),
            ),
          );
          final hasStickers =
              widget.client != null && widget.onPickSticker != null;
          final reduced = MediaQuery.disableAnimationsOf(context);
          final Widget activeChild = switch (!hasStickers ? 0 : _mode) {
            0 => KeyedSubtree(
              key: const ValueKey('emoji_body_0'),
              child: _content(data, surface, ink),
            ),
            1 => ChatStickerPacksView(
              key: _stickerPacks,
              client: widget.client!,
              selfId: widget.selfId,
              strings: widget.strings,
              desktop: widget.desktop,
              onPick: widget.onPickSticker!,
              onSearchModeChanged: (active) {
                if (mounted && _searchActive != active) {
                  setState(() => _searchActive = active);
                }
                widget.onSearchModeChanged?.call(active);
              },
            ),
            _ => ChatStickerGrid(
              key: const ValueKey('emoji_body_2'),
              client: widget.client!,
              strings: widget.strings,
              desktop: widget.desktop,
              onPick: widget.onPickSticker!,
            ),
          };
          final body = Expanded(
            child: AnimatedSwitcher(
              duration: reduced
                  ? Duration.zero
                  : const Duration(milliseconds: 170),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: activeChild,
            ),
          );
          if (widget.desktop) {
            return Column(
              children: [
                if (hasStickers) _desktopModeBar(palette),
                body,
                if (_mode == 0) tabs,
              ],
            );
          }
          return Stack(
            children: [
              Column(
                children: [
                  if (_mode == 0) tabs,
                  body,
                ],
              ),
              if (hasStickers && !_searchActive)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: _mobileModeBar(palette, dark),
                ),
            ],
          );
        },
      ),
    );
  }
}
