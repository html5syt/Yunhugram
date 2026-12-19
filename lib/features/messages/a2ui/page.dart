import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../../../l10n/strings.dart';
import '../../../ui/controls/selectable_area.dart';
import '../../../ui/desktop/desktop_box.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../../profile/subpage.dart';
import '../controller.dart';
import '../message.dart';
import 'a2ui_surface_view.dart';
import 'document.dart';

/// 只在打开全屏卡片页时解析 A2UI 协议流并生成 JSON 组件树，消息列表不展开完整视图。
Future<void> openA2ui(
  BuildContext context,
  Strings s,
  MessageController model,
  ChatMessage message,
) async {
  final source = message.a2ui!;
  final documents = compute(_readMessage, source);
  await pushTgAdaptivePage<void>(
    context,
    (_) => ProfileSubpage(
      title: s('chatBotCard'),
      strings: s,
      body: FutureBuilder<List<A2uiDocument>>(
        future: documents,
        builder: (context, state) {
          if (state.connectionState != ConnectionState.done) {
            return const Center(child: TgProgress());
          }
          final docs = state.data ?? const [];
          final p = TgTheme.of(context);
          return ColoredBox(
            color: p.surface,
            child: TgSelectableArea(
              strings: s,
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  18,
                  20,
                  18 + MediaQuery.viewInsetsOf(context).bottom,
                ),
                children: [
                  if (message.sender.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: Text(
                        message.sender,
                        style: Tg.text(14, color: p.secondaryText),
                      ),
                    ),
                  if (docs.isEmpty)
                    Text(
                      s('chatBotCardUnsupported'),
                      style: Tg.text(16, color: p.primaryText),
                    ),
                  for (final doc in docs)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 16),
                      child: A2uiSurfaceView(
                        key: ValueKey(doc.id),
                        surface: doc.surface,
                        s: s,
                        submit: (name, componentId, values) => model.submitA2ui(
                          message,
                          doc.id,
                          name,
                          componentId,
                          values,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    ),
  );
}

List<A2uiDocument> _readMessage((String?, String) source) {
  final (form, text) = source;
  if (form != null && form.isNotEmpty) {
    final documents = A2uiDocument.read(form);
    if (documents.isNotEmpty) return documents;
  }
  return A2uiDocument.read(text);
}
