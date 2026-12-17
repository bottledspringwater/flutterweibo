import '../l10n/ui_text.dart';
import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:package_info_plus/package_info_plus.dart';

import 'diagnostic_log.dart';
import 'native_diagnostics.dart';
import '../l10n/app_localizations.dart';
import '../messages/notifications/background_check_history.dart';
import '../messages/notifications/background_check_record.dart';
import '../messages/notifications/background_check_status.dart';
import '../ui/app_ui.dart';

class DiagnosticReportPage extends StatefulWidget {
  const DiagnosticReportPage(
      {super.key,
      required this.log,
      this.loadBackground,
      this.loadBackgroundChecks,
      this.nativeDiagnostics});
  final Future<void> Function(DiagnosticLog)? loadBackground;
  final Future<BackgroundCheckHistory> Function()? loadBackgroundChecks;
  final DiagnosticLog log;
  final NativeDiagnostics? nativeDiagnostics;

  @override
  State<DiagnosticReportPage> createState() => _DiagnosticReportPageState();
}

class _DiagnosticReportPageState extends State<DiagnosticReportPage> {
  final _steps = TextEditingController();
  final _expected = TextEditingController();
  final _actual = TextEditingController();
  bool _previewing = false;

  @override
  void dispose() {
    _steps.dispose();
    _expected.dispose();
    _actual.dispose();
    super.dispose();
  }

  Future<String> _version() async {
    try {
      final package =
          await PackageInfo.fromPlatform().timeout(const Duration(seconds: 2));
      final version =
          RegExp(r'^\d{1,10}(?:\.\d{1,10}){0,3}$').hasMatch(package.version)
              ? package.version
              : '未知';
      return RegExp(r'^\d{1,12}$').hasMatch(package.buildNumber)
          ? '$version+${package.buildNumber}'
          : version;
    } catch (_) {
      return '未知';
    }
  }

  String _description(TextEditingController controller) =>
      controller.text.trim().isEmpty
          ? ui(context, Copy.notProvided)
          : controller.text.trim();

  Future<BackgroundCheckHistory> _backgroundChecks() async {
    try {
      return await (widget.loadBackgroundChecks ?? loadBackgroundCheckHistory)()
          .timeout(const Duration(seconds: 2));
    } catch (_) {
      return const BackgroundCheckHistory(available: false);
    }
  }

  Future<void> _preview() async {
    if (_previewing) return;
    setState(() => _previewing = true);
    FocusScope.of(context).unfocus();
    final steps = _description(_steps);
    final expected = _description(_expected);
    final actual = _description(_actual);
    final backgroundChecks = _backgroundChecks();
    final version = await _version();
    if (!mounted) return;
    try {
      final osVersion =
          RegExp(r'^(?:Version |Android )?(\d+(?:\.\d+){0,3})(?:\s|$)')
              .firstMatch(Platform.operatingSystemVersion)
              ?.group(1);
      try {
        if (widget.loadBackground case final load?) {
          await load(widget.log);
        } else {
          final cache = await getApplicationCacheDirectory();
          await widget.log.importFile(
              File('${cache.path}/weibo-diagnostics-background.json'));
        }
      } catch (_) {/* Existing foreground events remain available. */}
      if (!mounted) return;
      final events = widget.log.snapshot();
      final native = widget.nativeDiagnostics ?? NativeDiagnostics.app;
      await native.collect();
      if (!mounted) return;
      final incidents = native.archive.snapshot();
      final history = await backgroundChecks;
      if (!mounted) return;
      final checks = history.available
          ? ((List<BackgroundCheckRecord>.of(history.records)
                ..sort((a, b) => b.startedAtMs.compareTo(a.startedAtMs)))
              .take(10)
              .toList())
          : const <BackgroundCheckRecord>[];
      final strings = AppLocalizations.of(context) ??
          lookupAppLocalizations(
              Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
      final report = <String>[
        ui(context, Copy.weiboClientDiagnosticReport),
        strings.reportFormat2,
        ui(context, Copy.appVersion0,
            [version == '未知' ? ui(context, Copy.unknown) : version]),
        ui(context, Copy.system01,
            [Platform.operatingSystem, osVersion ?? ui(context, Copy.unknown)]),
        ui(context, Copy.generated0,
            [DateTime.now().toUtc().toIso8601String()]),
        '',
        ui(context, Copy.stepsToReproduce0, [steps]),
        ui(context, Copy.expectedResult0, [expected]),
        ui(context, Copy.actualResult0, [actual]),
        '',
        ui(context, Copy.recentDiagnosticEvents0, [events.length]),
        if (events.isEmpty) ui(context, Copy.noRecordsYet),
        for (final event in events)
          jsonEncode({
            'at': DateTime.fromMillisecondsSinceEpoch(event['atMs'] as int,
                    isUtc: true)
                .toIso8601String(),
            for (final field in event.entries)
              if (field.key != 'atMs') field.key: field.value,
          }),
        '',
        strings.backgroundCheckReport(checks.length),
        if (!history.available)
          strings.backgroundCheckUnavailable
        else if (checks.isEmpty)
          strings.backgroundCheckEmpty,
        for (final check in checks) ...[
          '${backgroundCheckTime(context, check)} · '
              '${backgroundCheckStatus(strings, check)}',
          jsonEncode(check.toReportJson()),
        ],
        '',
        strings.nativeDiagnosticEvents(incidents.length),
        jsonEncode({
          'collection': native.collectionStatus,
          'capabilities': native.capabilities
        }),
        if (incidents.isEmpty) ui(context, Copy.noRecordsYet),
        for (final incident in incidents) jsonEncode(incident),
      ].join('\n');

      final shouldCopy = await showAppConfirmDialog(
        context,
        title: ui(context, Copy.reportPreview),
        content: SelectableText(report),
        cancelLabel: ui(context, Copy.backToEdit),
        confirmLabel: ui(context, Copy.copyDiagnosticReport),
      );
      if (shouldCopy != true || !mounted) return;
      await Clipboard.setData(ClipboardData(text: report));
      if (mounted) {
        showAppToast(context, ui(context, Copy.reportCopied),
            tone: AppToastTone.success);
      }
    } catch (_) {
      if (mounted) {
        showAppToast(context, ui(context, Copy.unableToCreateOrCopyTheReport),
            tone: AppToastTone.error);
      }
    } finally {
      if (mounted) setState(() => _previewing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
    return Scaffold(
      appBar: AppBar(title: Text(strings.settingsRuntimeDiagnostics)),
      body: SafeArea(
          top: false,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const UiText(
                  Copy.theReportIncludesRecentDiagnosticsWithSensitive),
              const SizedBox(height: 20),
              AppSection(children: [
                for (final (label, controller) in [
                  (Copy.stepsToReproduce, _steps),
                  (Copy.expectedResult, _expected),
                  (Copy.actualResult, _actual),
                ])
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
                    child: TextField(
                      controller: controller,
                      minLines: 2,
                      maxLines: 4,
                      maxLength: 1000,
                      decoration: InputDecoration(
                        labelText: ui(context, label),
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                      ),
                    ),
                  ),
              ]),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _previewing ? null : _preview,
                child: const UiText(Copy.previewReport),
              ),
            ],
          ),
        ),
      );
  }
}
