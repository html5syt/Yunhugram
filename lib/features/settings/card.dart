import 'package:flutter/widgets.dart';

import '../../ui/theme/theme.dart';

/// 复刻 Telegram 设置页圆角分组卡片（左右 16 dp 边距、12 dp 圆角与组内分割线）。
class SettingsSectionCard extends StatelessWidget {
  const SettingsSectionCard({
    required this.children,
    this.header,
    this.dividerIndent = 64,
    super.key,
  });

  final String? header;
  final List<Widget> children;
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();
    final palette = TgTheme.of(context);
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 552),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: ColoredBox(
          color: palette.surface,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (header case final title?)
                Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(18, 14, 18, 6),
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: Tg.text(
                        14,
                        color: palette.accentText,
                        weight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
              for (var i = 0; i < children.length; i++) ...[
                children[i],
                if (i + 1 < children.length)
                  Padding(
                    padding: EdgeInsetsDirectional.only(start: dividerIndent),
                    child: ColoredBox(
                      color: palette.divider,
                      child: const SizedBox(height: 0.5),
                    ),
                  ),
              ],
            ],
          ),
        ),
      ),
    ),
    ),
    );
  }
}
