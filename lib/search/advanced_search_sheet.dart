import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../ui/app_ui.dart';
import 'advanced_search.dart';

extension AdvancedSearchTypeLabel on AdvancedSearchType {
  String label(AppLocalizations strings) => switch (this) {
        AdvancedSearchType.all => strings.readingFilterAll,
        AdvancedSearchType.hot => strings.popular,
        AdvancedSearchType.original => strings.searchFilterOriginal,
        AdvancedSearchType.following => strings.searchFilterFollowing,
        AdvancedSearchType.verified => strings.searchFilterVerified,
        AdvancedSearchType.media => strings.searchFilterMedia,
        AdvancedSearchType.viewpoint => strings.searchFilterViewpoint,
      };
}

extension AdvancedSearchMediaLabel on AdvancedSearchMedia {
  String label(AppLocalizations strings) => switch (this) {
        AdvancedSearchMedia.all => strings.readingFilterAll,
        AdvancedSearchMedia.image => strings.profileSearchImages,
        AdvancedSearchMedia.video => strings.profileSearchVideos,
        AdvancedSearchMedia.music => strings.profileSearchMusic,
        AdvancedSearchMedia.link => strings.searchFilterShortLink,
      };
}

extension AdvancedSearchTimeLabel on AdvancedSearchTimePreset {
  String label(AppLocalizations strings) => switch (this) {
        AdvancedSearchTimePreset.any => strings.searchFilterAnyTime,
        AdvancedSearchTimePreset.hour1 => strings.searchFilterHour1,
        AdvancedSearchTimePreset.hour24 => strings.searchFilterHour24,
        AdvancedSearchTimePreset.day7 => strings.searchFilterDay7,
        AdvancedSearchTimePreset.day30 => strings.searchFilterDay30,
        AdvancedSearchTimePreset.custom => strings.searchFilterCustomTime,
      };
}

Future<AdvancedSearchFilter?> showAdvancedSearchSheet(
        BuildContext context, AdvancedSearchFilter filter) =>
    showAppBottomSheet<AdvancedSearchFilter>(
      context,
      builder: (_) => _AdvancedSearchSheet(initial: filter),
    );

class _AdvancedSearchSheet extends StatefulWidget {
  const _AdvancedSearchSheet({required this.initial});
  final AdvancedSearchFilter initial;

  @override
  State<_AdvancedSearchSheet> createState() => _AdvancedSearchSheetState();
}

class _AdvancedSearchSheetState extends State<_AdvancedSearchSheet> {
  late AdvancedSearchFilter _draft = widget.initial;
  late final _now = DateTime.now();
  late DateTime _start =
      widget.initial.customStart ?? _now.subtract(const Duration(days: 1));
  late DateTime _end = widget.initial.customEnd ?? _now;

  DateTime get _startHour =>
      DateTime(_start.year, _start.month, _start.day, _start.hour);
  DateTime get _endHour =>
      DateTime(_end.year, _end.month, _end.day, _end.hour, 59, 59, 999, 999);

  bool get _custom => _draft.timePreset == AdvancedSearchTimePreset.custom;

  AppLocalizations get _strings =>
      AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));

  Future<void> _pickDate({required bool start}) async {
    final selected = start ? _start : _end;
    final day = await showAppDatePicker(
      context,
      firstDate: DateTime(2009),
      lastDate: DateUtils.dateOnly(_now),
      initialDate: selected,
      helpText: start ? _strings.profileSearchStart : _strings.profileSearchEnd,
    );
    if (!mounted || day == null) return;
    _setTime(DateTime(day.year, day.month, day.day, selected.hour),
        start: start);
  }

  Future<void> _pickHour({required bool start}) async {
    final selected = start ? _start : _end;
    final hour = await showAppActionSheet<int>(
      context,
      title:
          start ? _strings.searchFilterStartHour : _strings.searchFilterEndHour,
      actions: [
        for (var hour = 0; hour < 24; hour++)
          AppSheetAction(
              value: hour,
              label: _hourLabel(hour),
              selected: hour == selected.hour),
      ],
    );
    if (!mounted || hour == null) return;
    _setTime(DateTime(selected.year, selected.month, selected.day, hour),
        start: start);
  }

  String _hourLabel(int hour) => '${hour.toString().padLeft(2, '0')}:00';

  void _setTime(DateTime time, {required bool start}) {
    setState(() {
      if (start) {
        _start = time;
      } else {
        _end = time;
      }
    });
  }

  void _reset() => setState(() {
        _draft = const AdvancedSearchFilter();
        _start = _now.subtract(const Duration(days: 1));
        _end = _now;
      });

  void _apply() {
    Navigator.of(context).pop(AdvancedSearchFilter(
      type: _draft.type,
      media: _draft.media,
      timePreset: _draft.timePreset,
      customStart: _custom ? _startHour : null,
      customEnd: _custom ? _endHour : null,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final strings = _strings;
    final invalidRange = _custom && _endHour.isBefore(_startHour);
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .64),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 14,
                children: [
                  _options(strings.searchFilterType, AdvancedSearchType.values,
                      selected: _draft.type,
                      label: (value) => value.label(strings),
                      onSelected: (value) => setState(
                          () => _draft = _draft.copyWith(type: value))),
                  _options(
                      strings.searchFilterContent, AdvancedSearchMedia.values,
                      selected: _draft.media,
                      label: (value) => value.label(strings),
                      onSelected: (value) => setState(
                          () => _draft = _draft.copyWith(media: value))),
                  _options(
                      strings.searchFilterTime, AdvancedSearchTimePreset.values,
                      selected: _draft.timePreset,
                      label: (value) => value.label(strings),
                      onSelected: (value) => setState(
                          () => _draft = _draft.copyWith(timePreset: value))),
                  if (_custom) ...[
                    _dateAndHour(start: true),
                    _dateAndHour(start: false),
                    if (invalidRange)
                      Text(strings.searchFilterInvalidRange,
                          style: theme.textTheme.bodySmall
                              ?.copyWith(color: theme.colorScheme.error)),
                  ],
                ],
              ),
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: Row(
              spacing: 8,
              children: [
                AppPillButton(
                    label: Text(strings.profileSearchReset), onPressed: _reset),
                Expanded(
                  child: AppPillButton(
                    label: Text(strings.searchApplyFilters),
                    prominent: true,
                    onPressed: invalidRange ? null : _apply,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _options<T>(String title, List<T> options,
          {required T selected,
          required String Function(T) label,
          required ValueChanged<T> onSelected}) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: Theme.of(context).textTheme.titleSmall),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final option in options)
                AppPillButton(
                  label: Text(label(option)),
                  selected: option == selected,
                  onPressed: () => onSelected(option),
                ),
            ],
          ),
        ],
      );

  Widget _dateAndHour({required bool start}) {
    final strings = _strings;
    final date = start ? _start : _end;
    final dateLabel =
        start ? strings.profileSearchStart : strings.profileSearchEnd;
    final hourLabel =
        start ? strings.searchFilterStartHour : strings.searchFilterEndHour;
    final dates = MaterialLocalizations.of(context);
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        AppPillButton(
          icon: Icons.calendar_today_outlined,
          label: Text('$dateLabel · ${dates.formatCompactDate(date)}'),
          onPressed: () => _pickDate(start: start),
        ),
        AppPillButton(
          icon: Icons.schedule_outlined,
          label: Text('$hourLabel · ${_hourLabel(date.hour)}'),
          onPressed: () => _pickHour(start: start),
        ),
      ],
    );
  }
}
