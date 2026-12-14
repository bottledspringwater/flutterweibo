import 'dart:async';
import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_text.dart';
import '../ui/app_ui.dart';
import '../messages/notifications/weibo_notification_settings.dart';
import 'official_profile.dart';
import 'official_profile_settings.dart';

String _text(BuildContext context, String zh, String en) =>
    Localizations.localeOf(context).languageCode == 'zh' ? zh : en;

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
      value = await showAppDialog<String>(context,
          builder: (_) => _ChoiceDialog(
              settings: settings,
              owner: owner,
              title: title,
              choices: choices,
              initial: _drafts[key] ?? before));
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
    showAppToast(
        context,
        saved
            ? _text(context, '已保存', 'Saved')
            : settings.writeUnconfirmed
                ? _text(context, '保存结果未确认，请先刷新再重试。',
                    'Save result unconfirmed. Refresh before trying again.')
                : settings.saveMessage ??
                    _text(context, '未能保存，请检查后重试。',
                        'Could not save. Check your entry and try again.'),
        tone: AppToastTone.error);
    return saved;
  }

  Future<void> _openOfficial() async {
    try {
      await widget.onOpenOfficialEditor?.call();
    } catch (_) {
      if (mounted)
        showAppToast(
            context,
            _text(
                context, '暂时无法打开，请重试。', 'Could not open the page. Try again.'),
            tone: AppToastTone.error);
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        final settings = widget.settings;
        final profile = settings.profile;
        final unknown = _text(context, '未知', 'Unknown');
        final empty = _text(context, '未设置', 'Not set');
        String label(String key) {
          final value = profile?.text(key);
          return value == null
              ? unknown
              : value.isEmpty
                  ? empty
                  : value;
        }

        Widget note(String text) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(text, style: Theme.of(context).textTheme.bodySmall));
        Widget row(String key, String zh, String en,
            {String? value, Map<String, String>? choices, VoidCallback? edit}) {
          final title = _text(context, zh, en);
          final available = settings.canEdit && profile!.hasField(key);
          return ListTile(
              key: ValueKey('profile-edit-$key'),
              title: Text(title),
              subtitle: SafeEmojiText(value ?? label(key)),
              trailing: available ? const Icon(Icons.chevron_right) : null,
              onTap: available
                  ? edit ?? () => unawaited(_edit(key, title, choices: choices))
                  : null);
        }

        final genders = {
          'm': _text(context, '男', 'Male'),
          'f': _text(context, '女', 'Female')
        };
        final birthdayVisibility = {
          '2': _text(context, '仅显示星座', 'Constellation only'),
          '3': _text(context, '显示生日', 'Show birthday')
        };
        final relationships = <String, String>{
          '0': _text(context, '不选', 'Not set'),
          '1': _text(context, '单身', 'Single'),
          '2': _text(context, '求交往', 'Looking for a relationship'),
          '3': _text(context, '暗恋中', 'Have a crush'),
          '4': _text(context, '暧昧中', "It's complicated"),
          '5': _text(context, '恋爱中', 'In a relationship'),
          '6': _text(context, '订婚', 'Engaged'),
          '7': _text(context, '已婚', 'Married'),
          '8': _text(context, '分居', 'Separated'),
          '9': _text(context, '离异', 'Divorced'),
          '10': _text(context, '丧偶', 'Widowed')
        };
        return Scaffold(
            appBar: AppBar(
                title: Text(_text(context, '编辑资料', 'Edit profile')),
                actions: [
                  IconButton(
                      tooltip: _text(context, '刷新', 'Refresh'),
                      onPressed: settings.loading ||
                              settings.saving ||
                              settings.owner() == null
                          ? null
                          : () => unawaited(settings.refresh()),
                      icon: const Icon(Icons.refresh))
                ]),
            body: SafeArea(
                child: SingleChildScrollView(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                  if (settings.loading || settings.saving)
                    const LinearProgressIndicator(),
                  if (settings.owner() == null)
                    note(_text(context, '请先登录微博。', 'Sign in to Weibo first.')),
                  if (settings.failed)
                    note(_text(context, '暂时无法读取，请刷新后重试。',
                        'Could not load your profile. Refresh and try again.')),
                  if (settings.writeUnconfirmed)
                    note(_text(context, '保存结果未确认，请先刷新；不要重复保存。',
                        'Save result unconfirmed. Refresh before saving again.')),
                  if (settings.stale && !settings.writeUnconfirmed)
                    note(_text(context, '正在显示旧记录，刷新后可编辑。',
                        'Showing saved values. Refresh to edit.')),
                  if (profile != null) ...[
                    row('screen_name', '昵称', 'Nickname'),
                    row('description', '简介', 'Bio'),
                    row('gender', '性别', 'Gender',
                        value: genders[profile.text('gender')] ?? unknown,
                        choices: genders),
                    row('birthday', '生日', 'Birthday'),
                    if (profile.hasField('birthday_visible'))
                      row('birthday_visible', '生日展示', 'Birthday visibility',
                          value: birthdayVisibility[
                                  profile.text('birthday_visible')] ??
                              unknown,
                          choices: birthdayVisibility),
                    row('province', '所在地', 'Location',
                        value: profile.regionLabel() ?? unknown,
                        edit: () => unawaited(
                            _region(false, _text(context, '所在地', 'Location')))),
                    row('hometown_province', '家乡', 'Hometown',
                        value: profile.regionLabel(hometown: true) ?? unknown,
                        edit: () => unawaited(
                            _region(true, _text(context, '家乡', 'Hometown')))),
                    if (profile.hasField('single'))
                      row('single', '感情状况', 'Relationship',
                          value:
                              relationships[profile.text('single')] ?? unknown,
                          choices: relationships),
                  ],
                  if (widget.onOpenOfficialEditor != null)
                    ListTile(
                        title:
                            Text(_text(context, '更多资料', 'More profile fields')),
                        subtitle: Text(_text(context, '学校、工作及认证资料需在官网编辑。',
                            'Edit education, work and verified information on Weibo.')),
                        trailing: const Icon(Icons.open_in_new),
                        onTap: () => unawaited(_openOfficial())),
                ]))));
      });
}

Widget _accountChanged(BuildContext context) => AppDialog(
        title: Text(_text(context, '账号已切换', 'Account changed')),
        content:
            Text(_text(context, '请重新打开编辑。', 'Reopen the editor to continue.')),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(_text(context, '关闭', 'Close')))
        ]);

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
        final valid =
            widget.field != 'screen_name' || _controller.text.trim().isNotEmpty;
        return AppDialog(
            title: Text(widget.title),
            content: TextField(
                controller: _controller,
                autofocus: true,
                minLines: widget.field == 'description' ? 3 : 1,
                maxLines: widget.field == 'description' ? 5 : 1,
                textAlignVertical: widget.field == 'description'
                    ? TextAlignVertical.top
                    : TextAlignVertical.center,
                keyboardType: widget.field == 'birthday'
                    ? TextInputType.datetime
                    : TextInputType.text,
                decoration: InputDecoration(
                    hintText: widget.field == 'birthday' ? 'YYYY-MM-DD' : null),
                onChanged: (_) => setState(() {})),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(_text(context, '取消', 'Cancel'))),
              TextButton(
                  onPressed: !valid
                      ? null
                      : () => Navigator.of(context).pop(_controller.text),
                  child: Text(_text(context, '保存', 'Save')))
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

class _ChoiceDialog extends StatefulWidget {
  const _ChoiceDialog(
      {required this.settings,
      required this.owner,
      required this.title,
      required this.choices,
      required this.initial});
  final OfficialProfileSettings settings;
  final WeiboNotificationOwner owner;
  final String title;
  final Map<String, String> choices;
  final String? initial;
  @override
  State<_ChoiceDialog> createState() => _ChoiceDialogState();
}

class _ChoiceDialogState extends State<_ChoiceDialog> {
  late String? _selected =
      widget.choices.containsKey(widget.initial) ? widget.initial : null;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: widget.settings,
      builder: (context, _) {
        if (widget.settings.owner() != widget.owner)
          return _accountChanged(context);
        return AppDialog(
            title: Text(widget.title),
            content: AppRow(
                title: widget.title,
                value: widget.choices[_selected],
                onTap: () async {
                  final value = await _chooseProfileValue(
                      context, widget.title, widget.choices, _selected);
                  if (mounted &&
                      value != null &&
                      widget.settings.owner() == widget.owner) {
                    setState(() => _selected = value);
                  }
                }),
            actions: [
              TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(_text(context, '取消', 'Cancel'))),
              TextButton(
                  onPressed: _selected == null
                      ? null
                      : () => Navigator.of(context).pop(_selected),
                  child: Text(_text(context, '保存', 'Save')))
            ]);
      });
}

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
        final cities = _province == null
            ? <String, String>{}
            : widget.profile.citiesFor(_province!);
        final valid =
            _province != null && (cities.isEmpty || cities.containsKey(_city));
        return AppDialog(
            title: Text(widget.title),
            content: Column(mainAxisSize: MainAxisSize.min, children: [
              AppRow(
                  title: _text(context, '省份／地区', 'Province / region'),
                  value: widget.profile.provinces[_province],
                  onTap: () async {
                    final value = await _chooseProfileValue(
                        context,
                        _text(context, '省份／地区', 'Province / region'),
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
                    title: _text(context, '城市', 'City'),
                    value: cities[_city],
                    onTap: () async {
                      final value = await _chooseProfileValue(
                          context, _text(context, '城市', 'City'), cities, _city);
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
                  child: Text(_text(context, '取消', 'Cancel'))),
              TextButton(
                  onPressed: !valid
                      ? null
                      : () => Navigator.of(context).pop(<String, dynamic>{
                            _provinceKey: _province,
                            if (cities.isNotEmpty) _cityKey: _city
                          }),
                  child: Text(_text(context, '保存', 'Save')))
            ]);
      });
}
