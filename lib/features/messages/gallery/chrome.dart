import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/bar.dart';
import '../../../ui/button.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';

/// 相册底部弹层的顶部拖拽条，向下快速滑动可关闭弹层。
class GalleryDragHandle extends StatelessWidget {
  const GalleryDragHandle({
    required this.canClose,
    required this.onClose,
    super.key,
  });

  final bool canClose;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    return GestureDetector(
      onVerticalDragEnd: (details) {
        if ((details.primaryVelocity ?? 0) > 180 && canClose) {
          onClose();
        }
      },
      child: SizedBox(
        height: 16,
        width: double.infinity,
        child: Center(
          child: Container(
            width: 36,
            height: 4,
            decoration: BoxDecoration(
              color: palette.divider,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
      ),
    );
  }
}

/// 相册为空、加载中、缺少权限或读取失败时的居中状态提示。
class GalleryEmptyView extends StatelessWidget {
  const GalleryEmptyView({
    required this.strings,
    required this.loading,
    required this.denied,
    required this.failed,
    required this.onOpenSettings,
    required this.onRetry,
    super.key,
  });

  final Strings strings;
  final bool loading, denied, failed;
  final VoidCallback onOpenSettings, onRetry;

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    return Center(
      child: loading
          ? const TgProgress()
          : denied
          ? TgTextButton(
              strings('galleryAllowAccess'),
              onPressed: onOpenSettings,
            )
          : failed
          ? TgTextButton(strings('attachmentOpenFailed'), onPressed: onRetry)
          : Text(
              strings('galleryEmpty'),
              style: Tg.text(15, color: palette.secondaryText),
            ),
    );
  }
}

/// 相册弹层底部的系统文件入口与多选发送按钮栏。
class GalleryFooterBar extends StatelessWidget {
  const GalleryFooterBar({
    required this.strings,
    required this.exporting,
    required this.selectedCount,
    required this.onBrowseFiles,
    required this.onSend,
    super.key,
  });

  final Strings strings;
  final bool exporting;
  final int selectedCount;
  final VoidCallback onBrowseFiles, onSend;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      TgBarButton(
        'msg_input_attach2',
        label: strings('attachmentFile'),
        height: 48,
        onTap: exporting ? () {} : onBrowseFiles,
      ),
      const Spacer(),
      if (exporting)
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 14),
          child: TgProgress(),
        )
      else if (selectedCount > 0)
        TgTextButton('${strings('send')} ($selectedCount)', onPressed: onSend),
    ],
  );
}
