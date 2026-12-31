import 'dart:async';
import 'package:flutter/services.dart';
import 'ios_update_links.dart';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../emoji/safe_emoji_spans.dart';
import '../l10n/app_localizations.dart';
import '../ui/app_ui.dart';
import 'app_updater.dart';

Future<void> showAppUpdateSheet(
    BuildContext context, AppUpdateController updater) async {
  if (!updater.isSupported) return;
  if (updater.shouldAutoRefreshOnOpen) {
    unawaited(updater.checkForUpdate());
  }
  await showAppBottomSheet<void>(context,
      title: AppLocalizations.of(context)!.appUpdateCheck,
      builder: (_) => _UpdateSheet(updater));
}

class _UpdateSheet extends StatefulWidget {
  const _UpdateSheet(this.updater);
  final AppUpdateController updater;
  @override
  State<_UpdateSheet> createState() => _UpdateSheetState();
}

class _UpdateSheetState extends State<_UpdateSheet> {
  late final _mirror =
      EmojiSafeTextEditingController(text: widget.updater.mirrorPrefix);
  bool _editing = false, _saving = false;
  String? _feedback;
  @override
  void dispose() {
    _mirror.dispose();
    super.dispose();
  }

  Future<void> _save(String prefix) async {
    final strings = AppLocalizations.of(context)!;
    setState(() => _saving = true);
    try {
      await widget.updater.setMirrorPrefix(prefix);
      if (!mounted) return;
      _mirror.text = widget.updater.mirrorPrefix;
      _feedback = strings.appUpdateMirrorSaved;
    } on FormatException {
      _feedback = strings.appUpdateMirrorInvalid;
    } catch (_) {
      _feedback = strings.appUpdateMirrorFailed;
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _open(Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted)
      showAppToast(
          context, AppLocalizations.of(context)!.appUpdateBrowserFailed,
          tone: AppToastTone.error);
  }

  String _mb(int bytes) => '${(bytes / 1048576).toStringAsFixed(1)} MB';

  @override
  Widget build(BuildContext context) {
    final updater = widget.updater;
    final s = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ListenableBuilder(
        listenable: updater,
        builder: (context, _) {
          final status = updater.status;
          final busy = status == AppUpdateStatus.checking ||
              status == AppUpdateStatus.installing;
          final downloading = status == AppUpdateStatus.downloading;
          final release = updater.release;
          final apk = updater.asset;
          final ipa = updater.ipaDownloadUri;
          final file = apk ?? updater.ipaAsset;
          final sizeText =
              file != null && file.size > 0 ? _mb(file.size) : file?.sizeLabel;
          final canRefresh = !busy &&
              !downloading &&
              !_saving &&
              status != AppUpdateStatus.awaitingPermission;
          final checkFailed = updater.errorKind == AppUpdateErrorKind.check;
          final error = switch (updater.errorKind) {
            AppUpdateErrorKind.check => s.appUpdateCheckFailed,
            AppUpdateErrorKind.download => s.appUpdateDownloadFailed,
            AppUpdateErrorKind.missingChecksum => s.appUpdateMissingHash,
            AppUpdateErrorKind.checksumMismatch => s.appUpdateMismatch,
            AppUpdateErrorKind.install => s.appUpdateInstallFailed,
            null => null,
          };
          final (String label, VoidCallback? action) = switch (status) {
            AppUpdateStatus.checking => (s.appUpdateChecking, null),
            AppUpdateStatus.installing => (s.appUpdateInstalling, null),
            AppUpdateStatus.downloading => (
                s.appUpdateCancel,
                updater.cancelDownload
              ),
            AppUpdateStatus.awaitingPermission => (
                s.appUpdatePermission,
                updater.installDownloadedApk
              ),
            AppUpdateStatus.launched => (
                s.appUpdateInstall,
                updater.installDownloadedApk
              ),
            AppUpdateStatus.updateAvailable => (
                s.appUpdateDownload,
                updater.downloadAndInstall
              ),
            AppUpdateStatus.error => (
                s.retry,
                updater.hasUpdate && !checkFailed
                    ? updater.downloadAndInstall
                    : () => updater.checkForUpdate()
              ),
            _ => (s.appUpdateCheck, () => updater.checkForUpdate()),
          };
          return AppSheetBody(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                if (updater.currentVersion.isNotEmpty || release != null)
                  Row(children: [
                    Expanded(
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                          if (updater.currentVersion.isNotEmpty)
                            Text(
                                '${s.appUpdateCurrent}: v${formatDisplayAppVersion(updater.currentVersion)}',
                                style: theme.textTheme.bodyMedium
                                    ?.copyWith(color: colors.onSurfaceVariant)),
                          if (release != null) ...[
                            const SizedBox(height: 6),
                            Text(
                                '${s.appUpdateLatest}: v${formatDisplayAppVersion(release.version)}',
                                style: theme.textTheme.titleMedium),
                          ],
                        ])),
                    IconButton(
                      key: const ValueKey('app-update-refresh'),
                      icon: const Icon(Icons.refresh_rounded, size: 20),
                      tooltip: s.refresh,
                      visualDensity: VisualDensity.compact,
                      onPressed:
                          canRefresh ? () => updater.checkForUpdate() : null,
                    ),
                  ]),
                if (release != null) ...[
                  if (apk != null)
                    Text([
                      apk.abi,
                      if (sizeText != null && sizeText.isNotEmpty) sizeText
                    ].join(' / '))
                  else if (ipa != null &&
                      sizeText != null &&
                      sizeText.isNotEmpty)
                    Text('IPA / $sizeText'),
                  if (release.notes.isNotEmpty)
                    AppCardSurface(
                        margin: const EdgeInsets.symmetric(vertical: 12),
                        padding: const EdgeInsets.all(16),
                        color: colors.surfaceContainer,
                        child: ConstrainedBox(
                            constraints: BoxConstraints(
                                maxHeight:
                                    MediaQuery.sizeOf(context).height * .30),
                            child: SingleChildScrollView(
                                primary: false, child: Text(release.notes)))),
                ],
                if (status == AppUpdateStatus.upToDate)
                  Text(s.appUpdateUpToDate),
                if (status == AppUpdateStatus.launched)
                  Text(s.appUpdateLaunched),
                if (error != null)
                  Text(error, style: TextStyle(color: colors.error)),
                if (busy) const AppLoadingIndicator.centered(),
                if (downloading) ...[
                  const SizedBox(height: 16),
                  LinearProgressIndicator(
                      value: updater.totalBytes > 0
                          ? (updater.downloadedBytes / updater.totalBytes)
                              .clamp(0.0, 1.0)
                          : null),
                  const SizedBox(height: 6),
                  Text([
                    _mb(updater.downloadedBytes),
                    if (updater.totalBytes > 0) _mb(updater.totalBytes)
                  ].join(' / ')),
                ],
                if (!busy &&
                    !downloading &&
                    status != AppUpdateStatus.awaitingPermission &&
                    status != AppUpdateStatus.launched) ...[
                  TextButton.icon(
                      onPressed: () {
                        setState(() {
                          _editing = !_editing;
                          _feedback = null;
                          _mirror.text = updater.mirrorPrefix;
                        });
                      },
                      icon: Icon(
                          _editing ? Icons.expand_less : Icons.expand_more),
                      label: Text(s.appUpdateMirror)),
                  if (_editing) ...[
                    AppTextField(
                        controller: _mirror,
                        label: 'https://',
                        enabled: !_saving,
                        onSubmitted: _save),
                    Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                      TextButton(
                          onPressed: _saving ? null : () => _save(''),
                          child: Text(s.clear)),
                      FilledButton.tonal(
                          onPressed: _saving ? null : () => _save(_mirror.text),
                          child: Text(s.appUpdateApply)),
                    ]),
                    if (_feedback != null) Text(_feedback!),
                  ],
                ],
                const SizedBox(height: 12),
                if (updater.isIos &&
                    updater.hasUpdate &&
                    ipa != null &&
                    !checkFailed) ...[
                  FilledButton(
                      onPressed: busy || _saving
                          ? null
                          : () => _open(sideStoreInstallUri(ipa)),
                      child: Text(s.iosUpdateInstallSideStore)),
                  FilledButton.tonal(
                      onPressed: busy || _saving
                          ? null
                          : () => _open(altStoreInstallUri(ipa)),
                      child: Text(s.iosUpdateInstallAltStore)),
                  TextButton(
                      onPressed: busy || _saving ? null : () => _open(ipa),
                      child: Text(s.iosUpdateDownloadIpa)),
                  TextButton(
                      onPressed: busy || _saving
                          ? null
                          : () async {
                              try {
                                await Clipboard.setData(
                                    ClipboardData(text: ipa.toString()));
                                if (context.mounted)
                                  showAppToast(context, s.iosUpdateLinkCopied);
                              } catch (_) {
                                if (context.mounted)
                                  showAppToast(context, s.shareFailed,
                                      tone: AppToastTone.error);
                              }
                            },
                      child: Text(s.iosUpdateCopyIpaLink)),
                ] else
                  FilledButton(
                      onPressed: _saving ? null : action, child: Text(label)),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                    onPressed: () => _open(githubReleasesUri),
                    icon: const Icon(Icons.open_in_browser),
                    label: Text(s.appUpdateBrowser)),
              ]));
        });
  }
}
