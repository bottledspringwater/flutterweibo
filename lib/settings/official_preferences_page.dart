import 'dart:async';
import 'package:material_ui/material_ui.dart';
import '../l10n/app_localizations.dart';
import '../ui/app_ui.dart';
import 'official_preferences.dart';
import 'official_preferences_settings.dart';

final _htmlTag = RegExp(r'<[^>]*>');

String _plain(String value) => value
    .replaceAll(_htmlTag, '')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&')
    .trim();

AppLocalizations _stringsOf(BuildContext context) =>
    AppLocalizations.of(context) ??
    lookupAppLocalizations(
        Localizations.maybeLocaleOf(context) ?? const Locale('zh'));

/// Read-only official values. This page does not change posting permissions,
/// local filtering, website appearance or the bytes of uploaded images.
class OfficialPreferencesPage extends StatefulWidget {
  const OfficialPreferencesPage({super.key, required this.settings});
  final OfficialPreferencesSettings settings;
  @override
  State<OfficialPreferencesPage> createState() =>
      _OfficialPreferencesPageState();
}

class _OfficialPreferencesPageState extends State<OfficialPreferencesPage> {
  @override
  void initState() {
    super.initState();
    unawaited(widget.settings.refresh());
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: widget.settings,
        builder: (context, _) {
          final strings = _stringsOf(context);
          return Scaffold(
            appBar: AppPageBar(
              title: Text(strings.officialPrefsTitle),
              bottom: widget.settings.loading
                  ? const PreferredSize(
                      preferredSize: Size.fromHeight(2),
                      child: LinearProgressIndicator(minHeight: 2),
                    )
                  : null,
              actions: [
                IconButton(
                  tooltip: strings.refresh,
                  onPressed: widget.settings.loading ||
                          widget.settings.owner() == null
                      ? null
                      : () => unawaited(widget.settings.refresh(force: true)),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(appPageGutter),
                child: OfficialPreferencesSection(settings: widget.settings),
              ),
            ),
          );
        },
      );
}

class OfficialPreferencesSection extends StatelessWidget {
  const OfficialPreferencesSection({super.key, required this.settings});
  final OfficialPreferencesSettings settings;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final strings = _stringsOf(context);
        final prefs = settings.preferences;
        final unknown = strings.officialSettingsUnknown;
        String enabled(bool? value) => value == null
            ? unknown
            : value
                ? strings.officialSettingsOn
                : strings.officialSettingsOff;
        Widget note(String text) => Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: appCardInnerHorizontal, vertical: 8),
            child: Text(text, style: Theme.of(context).textTheme.bodySmall));
        final items = prefs?.privacy.itemsFor(strings) ?? const [];
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          note(strings.officialPrefsReadOnlyNote),
          if (settings.owner() == null)
            note(strings.officialPrefsSignInRequired),
          if (settings.failed)
            note(prefs == null
                ? strings.officialPrefsLoadFailed
                : strings.officialPrefsRefreshFailedCached),
          if (settings.checkedAt case final time?)
            note(strings.officialPrefsLastChecked(
                '${MaterialLocalizations.of(context).formatCompactDate(time.toLocal())} '
                '${TimeOfDay.fromDateTime(time.toLocal()).format(context)}'
                '${settings.stale || settings.expired ? strings.officialPrefsSavedCopySuffix : ''}')),
          if (prefs != null) ...[
            AppSection(title: strings.officialPrefsPrivacySection, children: [
              if (items.isEmpty) note(strings.officialPrefsEmptySummary),
              for (final item in items)
                _privacyItem(context, strings, item, unknown, enabled),
            ]),
            const SizedBox(height: appSectionGap),
            AppSection(title: strings.officialPrefsWatermarkSection, children: [
              AppRow(
                  title: strings.officialSettingsImageWatermark,
                  subtitle: enabled(prefs.watermark.imageEnabled)),
              if (prefs.watermark.imageEnabled != false)
                AppRow(
                    title: strings.officialSettingsWatermarkPosition,
                    subtitle: switch (prefs.watermark.position) {
                      1 => strings.officialSettingsBottomRight,
                      2 => strings.officialPrefsWatermarkBottomCenter,
                      3 => strings.officialPrefsWatermarkCenter,
                      _ => unknown,
                    }),
              AppRow(
                  title: strings.officialSettingsVideoWatermark,
                  subtitle: enabled(prefs.watermark.videoEnabled)),
            ]),
          ],
        ]);
      });

  Widget _privacyItem(
      BuildContext context,
      AppLocalizations strings,
      OfficialPrivacyItem item,
      String unknown,
      String Function(bool?) enabled) {
    final value = item.type == 'switch'
        ? enabled(item.switchValue)
        : item.currentLabel ?? unknown;
    final desc = _plain(item.description);
    final separator =
        Localizations.localeOf(context).languageCode == 'zh' ? '、' : ', ';
    final options = item.options.map((option) => option.label).join(separator);
    return AppRow(
        title: _plain(item.title),
        subtitle: [
          value,
          if (desc.isNotEmpty) desc,
          if (options.isNotEmpty)
            strings.officialPrefsAvailableChoices(options),
          if (item.disabled) strings.officialPrefsReadOnlyAccount,
        ].join('\n'));
  }
}
