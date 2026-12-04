import 'package:flutter/widgets.dart';

import '../../core/client.dart';
import '../../l10n/calendar.dart';
import '../../l10n/strings.dart';
import '../../ui/dialogs.dart';
import '../../ui/progress.dart';
import '../../ui/theme/theme.dart';
import 'controller.dart';
import 'message.dart';

/// 展示云湖已编辑消息的历史内容列表，沿用 Telegram 弹层样式。
Future<void> showEditHistorySheet({
  required BuildContext context,
  required Strings strings,
  required MessageController model,
  required ChatMessage message,
}) => showTgPanel<void>(
  context,
  (_) => _EditHistoryView(model: model, message: message, strings: strings),
  label: strings('editHistory'),
);

class _EditHistoryView extends StatefulWidget {
  const _EditHistoryView({
    required this.model,
    required this.message,
    required this.strings,
  });

  final MessageController model;
  final ChatMessage message;
  final Strings strings;

  @override
  State<_EditHistoryView> createState() => _EditHistoryViewState();
}

class _EditHistoryViewState extends State<_EditHistoryView> {
  List<({String text, DateTime editedAt})>? _records;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final items = await widget.model.loadEditHistory(widget.message);
      if (mounted) setState(() => _records = items);
    } on ClientError catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.strings;
    final palette = TgTheme.of(context);
    final records = _records;
    final now = DateTime.now();
    return SizedBox(
      height: 320,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            s('editHistory'),
            style: Tg.text(
              18,
              color: palette.panel.ink,
              weight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: _error != null
                ? Center(
                    child: Text(
                      _error!,
                      style: Tg.text(14, color: palette.errorText),
                    ),
                  )
                : records == null
                ? const Center(child: TgProgress())
                : records.isEmpty
                ? Center(
                    child: Text(
                      s('editHistoryEmpty'),
                      style: Tg.text(14, color: palette.secondaryText),
                    ),
                  )
                : ListView.separated(
                    itemCount: records.length,
                    separatorBuilder: (_, _) => ColoredBox(
                      color: palette.divider,
                      child: const SizedBox(height: 0.5),
                    ),
                    itemBuilder: (_, index) {
                      final item = records[index];
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.text,
                              style: Tg.text(15, color: palette.panel.ink),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              chatMediaDateLabel(s, item.editedAt, now, use24h: MediaQuery.alwaysUse24HourFormatOf(context)),
                              style: Tg.text(12, color: palette.secondaryText),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
