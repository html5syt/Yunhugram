import 'dart:io';

import 'package:flutter/widgets.dart';

import '../../../app/controller.dart';
import '../../../core/client.dart';
import '../../../l10n/strings.dart';
import '../../../ui/dialogs.dart';
import '../../../ui/progress.dart';
import '../../../ui/theme/theme.dart';
import '../../profile/subpage.dart';
import '../../home/folders/store.dart';
import '../card.dart';
import '../privacy_storage_pages.dart';
import '../row.dart';
import 'dialogs.dart';
import 'files.dart';
import 'service.dart';
import '../../../ui/toast.dart';

/// 文件选择和分类确认在此页完成，不新增设置层级。
class DataStoragePage extends StatefulWidget {
  const DataStoragePage({
    required this.app,
    required this.folders,
    this.embedded = false,
    super.key,
  });
  final AppController app;
  final ChatFolderStore folders;
  final bool embedded;

  @override
  State<DataStoragePage> createState() => _DataStoragePageState();
}

class _DataStoragePageState extends State<DataStoragePage> {
  late final BackupService _backup;

  @override
  void initState() {
    super.initState();
    _backup = BackupService(widget.app, widget.folders);
  }

  bool _busy = false;
  Strings get _s => Strings(widget.app.locale);

  Future<void> _run(Future<void> Function() task) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await task();
    } on ClientError catch (e) {
      if (mounted) await noticeTg(context, _s, e.message);
    } on FileSystemException {
      if (mounted) await noticeTg(context, _s, _s('backupFileError'));
    } on FormatException {
      if (mounted) await noticeTg(context, _s, _s('backupInvalid'));
    } on TypeError {
      if (mounted) await noticeTg(context, _s, _s('backupInvalid'));
    } catch (_) {
      if (mounted) await noticeTg(context, _s, _s('backupFailed'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() async {
    final parts = await selectBackupParts(
      context,
      _s,
      _s('backupExport'),
      BackupPart.values.toSet(),
    );
    if (!mounted || parts == null) return;
    final password = await askBackupPassword(context, _s, create: true);
    if (!mounted || password == null) return;
    final cipher = await _backup.export(parts, password);
    if (!mounted) return;
    final box = context.findRenderObject()! as RenderBox;
    if (await saveBackupFile(
          cipher,
          box.localToGlobal(Offset.zero) & box.size,
        ) &&
        mounted) {
      showTgToast(context, _s('backupExported'));
    }
  }

  Future<void> _import() async {
    final cipher = await pickBackupFile();
    if (!mounted || cipher == null) return;
    final password = await askBackupPassword(context, _s, create: false);
    if (!mounted || password == null) return;
    final backup = await _backup.decrypt(cipher, password);
    if (!mounted) return;
    final parts = await selectBackupParts(
      context,
      _s,
      _s('backupImport'),
      backup.parts,
    );
    if (!mounted || parts == null) return;
    await _backup.restore(backup, parts);
    if (mounted) showTgToast(context, _s('backupImported'));
  }

  @override
  Widget build(BuildContext context) {
    final content = ListView(
      padding: const EdgeInsets.only(top: 8),
      children: [
        if (_busy && widget.embedded)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 10),
            child: Center(child: TgProgress()),
          ),
        StoragePreferencesSection(app: widget.app),
        SettingsSectionCard(
          header: _s('backupExport'),
          dividerIndent: 18,
          children: [
            SettingsRow(
              title: _s('backupImport'),
              onTap: _busy ? null : () => _run(_import),
            ),
            SettingsRow(
              title: _s('backupExport'),
              onTap: _busy ? null : () => _run(_export),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(18, 8, 18, 12),
          child: Text(
            _s('backupScope'),
            style: Tg.text(13, color: TgTheme.of(context).secondaryText),
          ),
        ),
      ],
    );
    if (widget.embedded) return content;
    return ProfileSubpage(
      title: _s('dataStorage'),
      strings: _s,
      actions: [
        if (_busy)
          const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: 16),
              child: TgProgress(),
            ),
          ),
      ],
      body: content,
    );
  }
}
