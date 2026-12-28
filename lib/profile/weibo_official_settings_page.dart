import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../ui/app_ui.dart';
import 'weibo_official_settings.dart';

class WeiboOfficialSettingsPage extends StatefulWidget {
  const WeiboOfficialSettingsPage({
    super.key,
    required this.settings,
    this.actions,
  });

  final WeiboOfficialSettings settings;
  final Widget? actions;

  @override
  State<WeiboOfficialSettingsPage> createState() =>
      _WeiboOfficialSettingsPageState();
}

class _WeiboOfficialSettingsPageState extends State<WeiboOfficialSettingsPage> {
  OfficialSettingsOwner? _owner;

  @override
  void initState() {
    super.initState();
    widget.settings.addListener(_ownerChanged);
    _ownerChanged();
  }

  void _ownerChanged() {
    final owner = widget.settings.owner();
    if (owner == _owner) return;
    _owner = owner;
    if (owner != null) {
      scheduleMicrotask(() {
        if (mounted && owner == widget.settings.owner()) {
          unawaited(widget.settings.refresh());
        }
      });
    }
  }

  @override
  void dispose() {
    widget.settings.removeListener(_ownerChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppLocalizations.of(context)!;
    return ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        final settings = widget.settings;
        final signedIn = settings.owner() != null;
        final values = settings.summary?.values;
        final notice = !signedIn
            ? s.officialSettingsSignIn
            : settings.failed
                ? (values == null
                    ? s.officialSettingsUnavailable
                    : s.officialSettingsCached)
                : settings.stale
                    ? s.officialSettingsSaved
                    : null;
        final updated = settings.updated?.toLocal();
        final material = MaterialLocalizations.of(context);

        String valueLabel(String? value) => switch (value) {
              'all' => s.officialSettingsAll,
              'halfYear' => s.officialSettingsHalfYear,
              'oneYear' => s.officialSettingsOneYear,
              'threeYears' => s.officialSettingsThreeYears,
              'custom' => s.officialSettingsCustom,
              'everyone' => s.officialSettingsEveryone,
              'followers' => s.officialSettingsFollowers,
              'friends' => s.officialSettingsFriends,
              'onlyMe' => s.officialSettingsOnlyMe,
              'following' => s.officialSettingsFollowing,
              'on' => s.officialSettingsOn,
              'off' => s.officialSettingsOff,
              'bottomRight' => s.officialSettingsBottomRight,
              'bottomCenter' => s.officialSettingsBottomCenter,
              'center' => s.officialSettingsCenter,
              'male' => s.officialSettingsMale,
              'female' => s.officialSettingsFemale,
              _ => s.officialSettingsUnknown,
            };

        AppRow row(String title, String field, {bool text = false}) {
          final value = values?[field];
          if (text && value != null)
            return AppRow(title: title, subtitle: value);
          return AppRow(title: title, value: valueLabel(value));
        }

        return Scaffold(
          appBar: AppPageBar(
            title: Text(s.officialSettingsTitle),
            actions: [
              IconButton(
                tooltip: s.refresh,
                onPressed: signedIn && !settings.loading
                    ? () => unawaited(settings.refresh())
                    : null,
                icon: const Icon(Icons.refresh),
              ),
            ],
            bottom: settings.loading && values == null
                ? const PreferredSize(
                    preferredSize: Size.fromHeight(2),
                    child: LinearProgressIndicator(minHeight: 2),
                  )
                : null,
          ),
          body: ListView(
            padding: appPagePadding(context, top: 12, bottom: 24),
            children: [
              if (widget.actions case final actions?) ...[
                actions,
                const SizedBox(height: 18),
              ],
              Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(14, 0, 14, 12),
                child: Text(s.officialSettingsReadOnly),
              ),
              if (notice != null || updated != null) ...[
                AppSection(children: [
                  AppRow(
                    title: notice ?? s.officialSettingsLastSync,
                    subtitle: updated == null
                        ? null
                        : s.officialSettingsSyncTime(
                            material.formatShortDate(updated),
                            material.formatTimeOfDay(
                                TimeOfDay.fromDateTime(updated)),
                          ),
                  ),
                ]),
                const SizedBox(height: 18),
              ],
              if (values != null) ...[
                AppSection(title: s.officialSettingsProfile, children: [
                  row(s.officialSettingsNickname, 'nickname', text: true),
                  row(s.officialSettingsBio, 'bio', text: true),
                  row(s.officialSettingsGender, 'gender'),
                  row(s.officialSettingsLocation, 'location', text: true),
                ]),
                const SizedBox(height: 18),
                AppSection(title: s.officialSettingsPrivacy, children: [
                  row(s.officialSettingsHistory, 'history'),
                  row(s.officialSettingsLocalRestriction, 'localRestriction'),
                  row(s.officialSettingsProfileLikes, 'profileLikes'),
                  row(s.officialSettingsProfileComments, 'profileComments'),
                  row(s.officialSettingsAllowedCommenters, 'allowedCommenters'),
                  row(s.officialSettingsFirewall, 'commentFirewall'),
                  row(s.officialSettingsCommentImages, 'commentImages'),
                ]),
                const SizedBox(height: 18),
                AppSection(title: s.officialSettingsWatermarks, children: [
                  row(s.officialSettingsImageWatermark, 'imageWatermark'),
                  if (values['imageWatermark'] == 'on')
                    row(s.officialSettingsWatermarkPosition,
                        'watermarkPosition'),
                  row(s.officialSettingsVideoWatermark, 'videoWatermark'),
                ]),
              ],
            ],
          ),
        );
      },
    );
  }
}
