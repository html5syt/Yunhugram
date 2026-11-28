import 'package:flutter/widgets.dart';
import 'button.dart';
import 'progress.dart';
import 'theme.dart';

/// 共用 Telegram 的 56dp 圆形按钮。等待操作结果时显示进度。
class TgFloatingButton extends StatelessWidget {
  const TgFloatingButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.loading = false,
    super.key,
  });
  final String icon, label;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) => ClipOval(
    child: TgButton(
      label: label,
      onPressed: loading ? null : onPressed,
      filled: true,
      padding: const EdgeInsets.all(16),
      child: SizedBox.square(
        dimension: 24,
        child: loading
            ? const TgProgress(color: Tg.background)
            : TgIcon(icon, color: Tg.background),
      ),
    ),
  );
}
