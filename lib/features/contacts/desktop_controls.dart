import 'package:flutter/widgets.dart';

import '../../ui/button.dart';
import '../../ui/painting/desktop_contact_style.dart';
import '../../ui/painting/desktop_text.dart';

/// 原版联系人弹窗的添加入口位于列表下方，不覆盖列表内容。
class DesktopContactAdd extends StatelessWidget {
  const DesktopContactAdd({
    required this.label,
    required this.colors,
    required this.onTap,
    super.key,
  });

  final String label;
  final DesktopContactColors colors;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 48,
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 8),
        child: TgButton(
          onPressed: onTap,
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 7),
          highlightColor: colors.hover,
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tgDesktopText(14, colors.action, semibold: true),
          ),
        ),
      ),
    ),
  );
}
