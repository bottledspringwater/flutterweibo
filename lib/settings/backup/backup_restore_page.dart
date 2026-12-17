import 'dart:io';

import 'package:flutter/services.dart';

import 'package:material_ui/material_ui.dart';

import '../../l10n/app_localizations.dart';
import '../../ui/app_ui.dart';
import 'backup_payload.dart';
import 'backup_provider.dart';
import 'backup_settings.dart';

class BackupRestorePage extends StatefulWidget {
  const BackupRestorePage({
    super.key,
    required this.settings,
    this.local = const LocalFileBackupProvider(),
    this.cloud,
  });

  final BackupSettings settings;
  final LocalFileBackupProvider local;
  final BackupProvider? cloud;

  @override
  State<BackupRestorePage> createState() => _BackupRestorePageState();
}

enum _SnapshotAction { restore, delete }

class _BackupRestorePageState extends State<BackupRestorePage> {
  BackupProvider? get _cloud =>
      widget.cloud ?? (Platform.isIOS ? const ICloudBackupProvider() : null);
  BackupAvailability? _availability;
  List<BackupSnapshot> _snapshots = const [];
  bool _busy = false;

  AppLocalizations get _strings =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));

  @override
  void initState() {
    super.initState();
    if (_cloud != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _run(_loadCloud);
      });
    }
  }

  Future<void> _loadCloud() async {
    final cloud = _cloud!;
    final status = await cloud.checkAvailability();
    if (!mounted) return;
    setState(() {
      _availability = status;
      _snapshots = const [];
    });
    if (status == BackupAvailability.available) {
      final snapshots = await cloud.listSnapshots();
      if (mounted) setState(() => _snapshots = snapshots);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (!mounted || _busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      final strings = _strings;
      showAppToast(
        context,
        switch (error) {
          FormatException() => strings.backupInvalid,
          PlatformException(
            code: 'invalid_backup' || 'document_too_large' || 'invalid_document'
          ) =>
            strings.backupInvalid,
          PlatformException(code: 'cloud_downloading') =>
            strings.backupDownloading,
          BackupRestoreFailure.accountChanged => strings.backupAccountChanged,
          BackupRestoreFailure.loginRequired => strings.backupLoginRequired,
          BackupRestoreFailure.rollbackFailed => strings.backupRollbackFailed,
          _ => strings.backupFailed,
        },
        tone: AppToastTone.error,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _success(String message) {
    if (mounted) showAppToast(context, message, tone: AppToastTone.success);
  }

  Future<void> _export() => _run(() async {
        final payload = await widget.settings.capture();
        if (!mounted) return;
        if (await widget.local.exportDocument(payload) && mounted) {
          _success(_strings.backupSaved);
        }
      });

  Future<void> _import() => _run(() async {
        final payload = await widget.local.importDocument();
        if (payload != null && mounted) await _restore(payload);
      });

  Future<void> _restore(BackupPayload payload) async {
    final strings = _strings;
    final mode = await showAppBottomSheet<BackupRestoreMode>(
      context,
      title: strings.backupRestore,
      builder: (sheet) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          AppSection(children: [
            AppRow(
              title: strings.backupMerge,
              subtitle: strings.backupMergeDescription,
              onTap: () => Navigator.of(sheet).pop(BackupRestoreMode.merge),
            ),
            AppRow(
              destructive: true,
              title: strings.backupOverwrite,
              subtitle: strings.backupOverwriteDescription,
              onTap: () => Navigator.of(sheet).pop(BackupRestoreMode.overwrite),
            ),
          ]),
        ],
      ),
    );
    if (!mounted || mode == null) return;
    if (mode == BackupRestoreMode.overwrite) {
      final confirmed = await showAppConfirmDialog(
        context,
        title: strings.backupOverwrite,
        message: strings.backupOverwriteDescription,
        cancelLabel: strings.cancel,
        confirmLabel: strings.backupOverwrite,
        destructive: true,
      );
      if (!mounted || !confirmed) return;
    }
    await widget.settings.restore(payload, mode);
    if (mounted) _success(_strings.backupRestored);
  }

  Future<void> _createCloud() => _run(() async {
        await _cloud!.saveSnapshot(await widget.settings.capture());
        if (mounted) _success(_strings.backupSaved);
        await _loadCloud();
      });

  Future<void> _openSnapshot(BackupSnapshot snapshot) => _run(() async {
        final strings = _strings;
        final action = await showAppActionSheet<_SnapshotAction>(
          context,
          title: _snapshotLabel(context, snapshot),
          actions: [
            AppSheetAction(
                value: _SnapshotAction.restore, label: strings.backupRestore),
            AppSheetAction(
                value: _SnapshotAction.delete,
                label: strings.backupDelete,
                destructive: true),
          ],
        );
        if (!mounted || action == null) return;
        if (action == _SnapshotAction.restore) {
          final payload = await _cloud!.loadSnapshot(snapshot.id);
          if (mounted) await _restore(payload);
        } else {
          final confirmed = await showAppConfirmDialog(
            context,
            title: strings.backupDelete,
            message: strings.backupDeleteDescription,
            confirmLabel: strings.backupDelete,
            cancelLabel: strings.cancel,
            destructive: true,
          );
          if (!mounted || !confirmed) return;
          await _cloud!.deleteSnapshot(snapshot.id);
          _success(strings.backupDeleted);
          await _loadCloud();
        }
      });

  String _snapshotLabel(BuildContext context, BackupSnapshot snapshot) {
    final dt = snapshot.createdAt.toLocal();
    final format = MaterialLocalizations.of(context);
    return '${format.formatCompactDate(dt)} · ${format.formatTimeOfDay(TimeOfDay.fromDateTime(dt))}';
  }

  @override
  Widget build(BuildContext context) {
    final strings = _strings;
    final cloud = _cloud;
    return Scaffold(
      appBar: AppBar(
        title: Text(strings.backupSettings),
        bottom: _busy
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2),
              )
            : null,
      ),
      body: ListView(padding: appPagePadding(context), children: [
        AppSection(title: strings.backupFiles, children: [
          AppRow(
              icon: Icons.upload_file_outlined,
              title: strings.backupExport,
              subtitle: strings.backupContents,
              onTap: _busy ? null : _export),
          AppRow(
              icon: Icons.file_open_outlined,
              title: strings.backupImport,
              onTap: _busy ? null : _import),
        ]),
        if (cloud != null) ...[
          const SizedBox(height: appSectionGap),
          AppSection(title: cloud.label, children: [
            if (_availability == BackupAvailability.available) ...[
              AppRow(
                  icon: Icons.cloud_upload_outlined,
                  title: strings.backupCreate,
                  subtitle: strings.backupContents,
                  onTap: _busy ? null : _createCloud),
              for (final snapshot in _snapshots)
                AppRow(
                    icon: Icons.history,
                    title: _snapshotLabel(context, snapshot),
                    onTap: _busy ? null : () => _openSnapshot(snapshot)),
            ] else if (_availability != null)
              AppRow(
                icon: Icons.cloud_off_outlined,
                title: strings.backupCloudUnavailable,
                subtitle: _availability == BackupAvailability.filesFallback
                    ? strings.backupCloudFiles
                    : null,
              ),
            AppRow(
                icon: Icons.refresh,
                title: strings.backupRefresh,
                onTap: _busy ? null : () => _run(_loadCloud)),
          ]),
        ],
      ]),
    );
  }
}
