import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:intl/intl.dart';
import '../l10n/app_localizations.dart';
import 'reading_store.dart';
import 'media_cache.dart';
import '../ui/app_ui.dart';

class StoragePage extends StatefulWidget {
  const StoragePage(
      {super.key,
      required this.store,
      this.onLibrary,
      this.onClearSearchHistory});
  final ReadingStore store;
  final VoidCallback? onLibrary;
  final Future<void> Function()? onClearSearchHistory;
  @override
  State<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends State<StoragePage> {
  bool _busy = false;
  @override
  void initState() {
    super.initState();
    unawaited(widget.store.refreshStorage().catchError((Object _) {}));
  }

  Future<void> _run(Future<void> Function() action, {String? success}) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted && success != null)
        showAppToast(context, success, tone: AppToastTone.success);
    } catch (error) {
      if (mounted)
        showAppToast(
            context,
            error is OfflineStorageFull
                ? AppLocalizations.of(context)!.offlineStorageFull
                : AppLocalizations.of(context)!.offlineSaveFailed,
            tone: AppToastTone.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    return Scaffold(
        appBar: AppPageBar(title: Text(s.settingsStorageCache)),
        body: AnimatedBuilder(
            animation:
                Listenable.merge([widget.store.usage, widget.store.categories]),
            builder: (context, _) {
              final usage = widget.store.usage.value;
              final format = NumberFormat.decimalPatternDigits(
                  locale: s.localeName, decimalDigits: 1);
              String bytes(int value) => s.offlineSizeMb(
                  format.format(value / ReadingStore.bytesPerMb));
              final names = {
                'reading': s.offlineStorageReading,
                'media': s.offlineStorageMedia,
                'messages': s.offlineStorageMessages,
                'downloads': s.offlineStorageDownloads,
                'pending': s.settingsPendingOfflineSaves
              };
              String limitLabel(int mb) =>
                  mb == 1024 ? s.offlineStorageOneGb : s.offlineStorageMb(mb);
              final categories = widget.store.categories.value;
              return ListView(
                padding: appPagePadding(context),
                children: [
                  AppSection(children: [
                    AppRow(
                      title: s.offlineStorageLimit,
                      subtitle: s.offlineStorageUsage(format
                          .format(usage.usedBytes / ReadingStore.bytesPerMb)),
                      value: limitLabel(usage.limitMb),
                      onTap: _busy
                          ? null
                          : () async {
                              final value = await showAppActionSheet<int>(
                                context,
                                title: s.offlineStorageLimit,
                                selectionFeedback: true,
                                actions: [
                                  for (final mb
                                      in ReadingStore.storageChoicesMb)
                                    AppSheetAction(
                                        value: mb,
                                        label: limitLabel(mb),
                                        selected: mb == usage.limitMb),
                                ],
                              );
                              if (mounted &&
                                  !_busy &&
                                  value != null &&
                                  value != widget.store.usage.value.limitMb) {
                                await _run(
                                    () => widget.store.setStorageLimit(value));
                              }
                            },
                    ),
                    for (final e in names.entries)
                      AppRow(
                          title: e.value,
                          value: bytes((categories[e.key] ?? 0) +
                              (e.key == 'reading'
                                  ? categories['saved'] ?? 0
                                  : 0))),
                  ]),
                  const SizedBox(height: 18),
                  AppSection(children: [
                    AppRow(
                        icon: Icons.cleaning_services_outlined,
                        title: s.offlineClearCache,
                        subtitle: s.offlineKeepSaved,
                        destructive: true,
                        showChevron: false,
                        onTap: _busy
                            ? null
                            : () async {
                                final confirmed = await showAppConfirmDialog(
                                    context,
                                    title: s.offlineClearCache,
                                    message: s.offlineClearCacheMessage,
                                    cancelLabel: s.cancel,
                                    confirmLabel: s.clear,
                                    destructive: true);
                                if (mounted && confirmed && !_busy) {
                                  await _run(widget.store.clearAll,
                                      success: s.offlineCacheCleared);
                                }
                              }),
                    if (widget.onClearSearchHistory case final clear?)
                      AppRow(
                        icon: Icons.history,
                        destructive: true,
                        showChevron: false,
                        title: s.settingsClearLocalSearch,
                        onTap: _busy
                            ? null
                            : () async {
                                final confirmed = await showAppConfirmDialog(
                                  context,
                                  title: s.settingsClearLocalSearch,
                                  message: s.settingsClearLocalSearchMessage,
                                  cancelLabel: s.cancel,
                                  confirmLabel: s.clear,
                                  destructive: true,
                                );
                                if (mounted && confirmed && !_busy)
                                  await _run(clear,
                                      success: s.settingsLocalSearchCleared);
                              },
                      ),
                    if (widget.onLibrary != null)
                      AppRow(
                          icon: Icons.download_outlined,
                          title: s.offlineLibrary,
                          onTap: widget.onLibrary),
                  ]),
                ],
              );
            }));
  }
}
