import 'dart:async';
import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_text.dart';
import '../l10n/app_localizations.dart';
import '../ui/app_ui.dart';
import '../messages/notifications/weibo_notification_settings.dart';
import 'official_profile.dart';
import 'official_profile_settings.dart';

AppLocalizations _stringsOf(BuildContext context) =>
    AppLocalizations.of(context) ??
    lookupAppLocalizations(
        Localizations.maybeLocaleOf(context) ?? const Locale('zh'));

class OfficialProfilePage extends StatefulWidget {
  const OfficialProfilePage(
      {super.key,
      required this.settings,
      this.onOpenOfficialEditor,
      this.onSaved});
  final OfficialProfileSettings settings;
  final Future<void> Function()? onOpenOfficialEditor;
  final VoidCallback? onSaved;
  @override
  State<OfficialProfilePage> createState() => _OfficialProfilePageState();
}

class _OfficialProfilePageState extends State<OfficialProfilePage> {
  WeiboNotificationOwner? _draftOwner;
  final _drafts = <String, String>{};
  final _regionDrafts = <bool, Map<String, dynamic>>{};
  void _ownerChanged() {
    final owner = widget.settings.owner();
    if (owner == _draftOwner) return;
    _draftOwner = owner;
    _drafts.clear();
    _regionDrafts.clear();
  }

  @override
  void initState() {
    super.initState();
    _draftOwner = widget.settings.owner();
    widget.settings.addListener(_ownerChanged);
    unawaited(widget.settings.refresh());
  }

  @override
  void didUpdateWidget(covariant OfficialProfilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.settings == widget.settings) return;
    oldWidget.settings.removeListener(_ownerChanged);
    widget.settings.addListener(_ownerChanged);
    _draftOwner = null;
    _ownerChanged();
    unawaited(widget.settings.refresh());
  }

  @override
  void dispose() {
    widget.settings.removeListener(_ownerChanged);
    _drafts.clear();
    _regionDrafts.clear();
    super.dispose();
  }

  Future<void> _edit(String key, String title,
      {Map<String, String>? choices}) async {
    final settings = widget.settings;
    final profile = settings.profile;
    final owner = settings.owner();
    if (profile == null || owner == null || !settings.canEdit) return;
    final before = profile.text(key);
    final String? value;
    if (choices != null) {
      value = await _chooseProfileValue(
        context,
        title,
        choices,
        _drafts[key] ?? before,
      );
    } else {
      value = await showAppDialog<String>(context,
          builder: (_) => _TextDialog(
              settings: settings,
              owner: owner,
              title: title,
              field: key,
              initial: _drafts[key] ?? before ?? ''));
    }
    if (!mounted || settings.owner() != owner) return;
    if (value == null || value == before) {
      _drafts.remove(key);
      return;
    }
    _drafts[key] = value;
    final saved = await _save(
        owner, {key: key == 'birthday_visible' ? int.parse(value) : value});
    if (saved && settings.owner() == owner) _drafts.remove(key);
  }

  Future<void> _region(bool hometown, String title) async {
    final settings = widget.settings;
    final profile = settings.profile;
    final owner = settings.owner();
    if (profile == null || owner == null || !settings.canEdit) return;
    final changes = await showAppDialog<Map<String, dynamic>>(context,
        builder: (_) => _RegionDialog(
            settings: settings,
            owner: owner,
            profile: profile,
            hometown: hometown,
            initial: _regionDrafts[hometown],
            title: title));
    if (!mounted || settings.owner() != owner) return;
    if (changes == null ||
        changes.entries
            .every((e) => '${profile.value(e.key)}' == '${e.value}')) {
      _regionDrafts.remove(hometown);
      return;
    }
    _regionDrafts[hometown] = Map.of(changes);
    final saved = await _save(owner, changes);
    if (saved && settings.owner() == owner) _regionDrafts.remove(hometown);
  }

  Future<bool> _save(
      WeiboNotificationOwner expectedOwner, Map<String, dynamic> fields) async {
    final settings = widget.settings;
    if (!mounted || settings.owner() != expectedOwner) return false;
    final saved = await settings.save(fields);
    if (!mounted || settings.owner() != expectedOwner) return false;
    if (saved) widget.onSaved?.call();
    final strings = _stringsOf(context);
    showAppToast(
        context,
        saved
            ? strings.officialProfileSaved
            : settings.writeUnconfirmed
                ? strings.officialProfileSaveUnconfirmed
                : settings.saveMessage ?? strings.officialProfileSaveFailed,
        tone: saved ? AppToastTone.success : AppToastTone.error);
    return saved;
  }

  Future<void> _openOfficial() async {
    try {
      await widget.onOpenOfficialEditor?.call();
    } catch (_) {
      if (mounted) {
        showAppToast(context, _stringsOf(context).officialProfileOpenFailed,
            tone: AppToastTone.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        final strings = _stringsOf(context);
        final settings = widget.settings;
        final profile = settings.profile;
        final unknown = strings.officialSettingsUnknown;
        final empty = strings.officialProfileNotSet;
        String label(String key) {
          final value = profile?.text(key);
          return value == null
              ? unknown
              : value.isEmpty
                  ? empty
                  : value;
        }

        Widget note(String text) => Padding(
            padding: const EdgeInsets.symmetric(
                horizontal: appCardInnerHorizontal, vertical: 8),
            child: Text(text, style: Theme.of(context).textTheme.bodySmall));
        Widget row(String key, String title,
            {String? value, Map<String, String>? choices, VoidCallback? edit}) {
          final available = settings.canEdit && profile!.hasField(key);
          return AppRow(
              key: ValueKey('profile-edit-$key'),
              title: title,
              subtitle: value ?? label(key),
              onTap: available
                  ? edit ??
                      () => unawaited(_edit(key, title, choices: choices)
                          .catchError((Object _) {}))
                  : null);
        }

        final genders = {
          'm': strings.officialProfileGenderMale,
          'f': strings.officialProfileGenderFemale,
        };
        final birthdayVisibility = {
          '2': strings.officialProfileBirthdayZodiacOnly,
          '3': strings.officialProfileBirthdayShow,
        };
        final relationships = <String, String>{
          '0': strings.officialProfileNotSet,
          '1': strings.officialProfileRelSingle,
          '2': strings.officialProfileRelLooking,
          '3': strings.officialProfileRelCrush,
          '4': strings.officialProfileRelComplicated,
          '5': strings.officialProfileRelDating,
          '6': strings.officialProfileRelEngaged,
          '7': strings.officialProfileRelMarried,
          '8': strings.officialProfileRelSeparated,
          '9': strings.officialProfileRelDivorced,
          '10': strings.officialProfileRelWidowed,
        };
        return Scaffold(
            appBar: AppPageBar(
                title: Text(strings.officialProfileTitle),
                bottom: settings.loading || settings.saving
                    ? const PreferredSize(
                        preferredSize: Size.fromHeight(2),
                        child: LinearProgressIndicator(minHeight: 2),
                      )
                    : null,
                actions: [
                  IconButton(
                      tooltip: strings.refresh,
                      onPressed: settings.loading ||
                              settings.saving ||
                              settings.owner() == null
                          ? null
                          : () => unawaited(settings.refresh()),
                      icon: const Icon(Icons.refresh))
                ]),
            body: SafeArea(
                child: SingleChildScrollView(
                    padding: const EdgeInsets.all(appPageGutter),
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (settings.owner() == null)
                            note(strings.officialPrefsSignInRequired),
                          if (settings.failed)
                            note(strings.officialProfileLoadFailed),
                          if (settings.writeUnconfirmed)
                            note(strings.officialProfileSaveUnconfirmed),
                          if (settings.stale && !settings.writeUnconfirmed)
                            note(strings.officialProfileStaleBanner),
                          if (profile != null ||
                              widget.onOpenOfficialEditor != null)
                            AppSection(children: [
                              if (profile != null) ...[
                                row('screen_name',
                                    strings.officialProfileNickname),
                                row('description', strings.officialProfileBio),
                                row('gender', strings.officialProfileGender,
                                    value: genders[profile.text('gender')] ??
                                        unknown,
                                    choices: genders),
                                row('birthday',
                                    strings.officialProfileBirthday),
                                if (profile.hasField('birthday_visible'))
                                  row('birthday_visible',
                                      strings.officialProfileBirthdayVisibility,
                                      value: birthdayVisibility[profile
                                              .text('birthday_visible')] ??
                                          unknown,
                                      choices: birthdayVisibility),
                                row('province', strings.officialProfileLocation,
                                    value: profile.regionLabel() ?? unknown,
                                    edit: () => unawaited(_region(false,
                                            strings.officialProfileLocation)
                                        .catchError((Object _) {}))),
                                row(
                                    'hometown_province',
                                    strings.officialProfileHometown,
                                    value:
                                        profile.regionLabel(hometown: true) ??
                                            unknown,
                                    edit: () => unawaited(_region(true,
                                            strings.officialProfileHometown)
                                        .catchError((Object _) {}))),
                                if (profile.hasField('single'))
                                  row('single',
                                      strings.officialProfileRelationship,
                                      value: relationships[
                                              profile.text('single')] ??
                                          unknown,
                                      choices: relationships),
                              ],
                              if (widget.onOpenOfficialEditor != null)
                                AppRow(
                                    title: strings.officialProfileMoreFields,
                                    subtitle: strings
                                        .officialProfileMoreFieldsSubtitle,
                                    trailing: const Icon(Icons.open_in_new),
                                    onTap: () => unawaited(_openOfficial())),
                            ]),
                        ]))));
      });
}

Widget _accountChanged(BuildContext context) {
  final strings = _stringsOf(context);
  return AppDialog(
      title: Text(strings.officialProfileAccountChangedTitle),
      content: Text(strings.officialProfileAccountChangedBody),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(strings.linkDialogClose))
      ]);
}

class _TextDialog extends StatefulWidget {
  const _TextDialog(
      {required this.settings,
      required this.owner,
      required this.title,
      required this.field,
      required this.initial});
  final OfficialProfileSettings settings;
  final WeiboNotificationOwner owner;
  final String title, field, initial;
  @override
  State<_TextDialog> createState() => _TextDialogState();
}

class _TextDialogState extends State<_TextDialog> {
  late final _controller = EmojiSafeTextEditingController(text: widget.initial);
  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        if (widget.settings.owner() != widget.owner)
          return _accountChanged(context);
        final strings = _stringsOf(context);
        bool valid() =>
            widget.field != 'screen_name' || _controller.text.trim().isNotEmpty;
        void submit() {
          if (valid() && widget.settings.owner() == widget.owner) {
            Navigator.of(context).pop(_controller.text);
          }
        }

        return AppDialog(
            title: Text(widget.title),
            content: TextField(
                controller: _controller,
                autofocus: true,
                textInputAction: widget.field == 'description'
                    ? TextInputAction.newline
                    : TextInputAction.done,
                onSubmitted:
                    widget.field == 'description' ? null : (_) => submit(),
                minLines: widget.field == 'description' ? 3 : 1,
                maxLines: widget.field == 'description' ? 5 : 1,
                textAlignVertical: widget.field == 'description'
                    ? TextAlignVertical.top
                    : TextAlignVertical.center,
                keyboardType: switch (widget.field) {
                  'birthday' => TextInputType.datetime,
                  'description' => TextInputType.multiline,
                  _ => TextInputType.text,
                },
                decoration: InputDecoration(
                    hintText: widget.field == 'birthday' ? 'YYYY-MM-DD' : null),
                onChanged: (_) => setState(() {})),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(strings.cancel)),
              FilledButton(
                  onPressed: valid() ? submit : null,
                  child: Text(strings.saveChanges))
            ]);
      });
}

Future<String?> _chooseProfileValue(BuildContext context, String title,
        Map<String, String> choices, String? selected) =>
    showAppActionSheet(
      context,
      title: title,
      selectionFeedback: true,
      actions: [
        for (final entry in choices.entries)
          AppSheetAction(
              value: entry.key,
              label: entry.value,
              selected: selected == entry.key),
      ],
    );

class _RegionDialog extends StatefulWidget {
  const _RegionDialog(
      {required this.settings,
      required this.owner,
      required this.profile,
      required this.hometown,
      this.initial,
      required this.title});
  final OfficialProfileSettings settings;
  final WeiboNotificationOwner owner;
  final OfficialProfile profile;
  final bool hometown;
  final Map<String, dynamic>? initial;
  final String title;
  @override
  State<_RegionDialog> createState() => _RegionDialogState();
}

class _RegionDialogState extends State<_RegionDialog> {
  late final _provinceKey = widget.hometown ? 'hometown_province' : 'province';
  late final _cityKey = widget.hometown ? 'hometown_city' : 'city';
  late String? _province =
      widget.profile.provinces.containsKey(widget.profile.text(_provinceKey))
          ? widget.profile.text(_provinceKey)
          : null;
  late String? _city = _initialCity();
  String? _initialCity() {
    final value = widget.initial?[_cityKey] ?? widget.profile.text(_cityKey);
    return _province != null &&
            value is String &&
            widget.profile.citiesFor(_province!).containsKey(value)
        ? value
        : null;
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        if (widget.settings.owner() != widget.owner)
          return _accountChanged(context);
        final strings = _stringsOf(context);
        final cities = _province == null
            ? <String, String>{}
            : widget.profile.citiesFor(_province!);
        final valid =
            _province != null && (cities.isEmpty || cities.containsKey(_city));
        return AppDialog(
            title: Text(widget.title),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              AppRow(
                  title: strings.officialProfileProvince,
                  value: widget.profile.provinces[_province],
                  onTap: () async {
                    final value = await _chooseProfileValue(
                        context,
                        strings.officialProfileProvince,
                        widget.profile.provinces,
                        _province);
                    if (mounted &&
                        value != null &&
                        value != _province &&
                        widget.settings.owner() == widget.owner) {
                      setState(() {
                        _province = value;
                        _city = null;
                      });
                    }
                  }),
              if (cities.isNotEmpty)
                AppRow(
                    title: strings.officialProfileCity,
                    value: cities[_city],
                    onTap: () async {
                      final value = await _chooseProfileValue(
                          context, strings.officialProfileCity, cities, _city);
                      if (mounted &&
                          value != null &&
                          widget.settings.owner() == widget.owner) {
                        setState(() => _city = value);
                      }
                    }),
            ]),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(strings.cancel)),
              TextButton(
                  onPressed: !valid
                      ? null
                      : () => Navigator.of(context).pop(<String, dynamic>{
                            _provinceKey: _province,
                            if (cities.isNotEmpty) _cityKey: _city
                          }),
                  child: Text(strings.saveChanges))
            ]);
      });
}
