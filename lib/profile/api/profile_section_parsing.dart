import '../../feed/feed_data.dart';
import '../profile_sections.dart';

final RegExp _containerIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,300}$');
final RegExp _ipLocationPrefix = RegExp(r'^IP\s*属地\s*[:：]?\s*');

String canonicalProfileSection(String key,
    {String? label, String? desktopVideoLabel}) {
  final normalized = key.trim().toLowerCase();
  final normalizedLabel = _sectionLabel(label ?? '');
  if (const {'video', 'weibo_video', 'krvideo', 'newvideo'}
          .contains(normalized) ||
      normalized.startsWith('video_') ||
      normalized.startsWith('231567') ||
      normalized.startsWith('231522') ||
      const {'视频', 'video'}.contains(normalizedLabel) ||
      (normalizedLabel.isNotEmpty &&
          desktopVideoLabel != null &&
          normalizedLabel == _sectionLabel(desktopVideoLabel))) {
    return 'newVideo';
  }
  return switch (normalized) {
    'profile' || 'select' => 'home',
    'weibo' => 'feed',
    'super_topic' || 'chaohua' => 'superTopic',
    _ => key,
  };
}

String _sectionLabel(String label) => plainText(label).trim().toLowerCase();

List<ProfileSection> parseMobileProfileSections(Object? tabs) {
  if (tabs is! List) return const [];
  final sections = <ProfileSection>[];
  final seen = <String>{};
  for (final raw in tabs) {
    final row = asMap(raw);
    final container = row['containerid'];
    final title = row['title'];
    if (weiboFlag(row['hidden']) == true ||
        title is! String ||
        plainText(title).isEmpty ||
        container is! String ||
        !_containerIdPattern.hasMatch(container)) continue;
    final key =
        '${row['tabKey'] ?? (row['tab_type'] == 'cardlist' ? container : row['tab_type']) ?? container}';
    final id = canonicalProfileSection(container) == 'newVideo' ||
            canonicalProfileSection('${row['tab_type']}') == 'newVideo'
        ? 'newVideo'
        : canonicalProfileSection(key, label: title);
    if (!seen.add(id)) continue;
    final filters = <ProfileSection>[];
    final filterIds = <String>{};
    for (final value in (row['filter_group'] is List
        ? row['filter_group'] as List
        : const [])) {
      final filter = asMap(value), target = asMap(value)['containerid'];
      final label = filter['title'] ?? filter['name'];
      if (target is String &&
          _containerIdPattern.hasMatch(target) &&
          label is String &&
          plainText(label).isNotEmpty &&
          filterIds.add(target)) {
        filters.add(ProfileSection(
            id: '$id:filter:$target',
            label: plainText(label),
            container: target));
      }
    }
    sections.add(ProfileSection(
        id: id,
        label: plainText(title),
        container: container,
        filters: List.unmodifiable(filters)));
  }
  return List.unmodifiable(sections);
}

List<ProfileSection> mergeProfileSections(
    List<ProfileSection> mobile, List<ProfileSection> desktop) {
  final desktopVideo =
      desktop.where((section) => section.id == 'newVideo').firstOrNull;
  final groups = <String, List<ProfileSection>>{};
  for (final section in mobile) {
    final id = canonicalProfileSection(section.id,
        label: section.label, desktopVideoLabel: desktopVideo?.label);
    (groups[id] ??= []).add(section);
  }

  List<ProfileSection> filters(String id, Iterable<ProfileSection> sections) =>
      {
        for (final section in sections)
          for (final filter in section.filters)
            canonicalProfileFilter(id, filter.id)!: filter,
      }.entries.map((entry) {
        final filter = entry.value;
        return entry.key == filter.id
            ? filter
            : ProfileSection(
                id: entry.key,
                label: filter.label,
                container: filter.container,
                fallbackContainer: filter.fallbackContainer,
                desktopName: filter.desktopName,
                filters: filter.filters,
              );
      }).toList();

  final result = <ProfileSection>[];
  for (final section in desktop) {
    final matches = groups.remove(section.id) ?? const <ProfileSection>[];
    final container = matches
        .map((mobileSection) => mobileSection.container)
        .whereType<String>()
        .firstOrNull;
    final useMobilePrimary = section.id == 'newVideo' || !section.isSupported;
    result.add(ProfileSection(
        id: section.id,
        label: section.label,
        desktopName: section.desktopName,
        container: useMobilePrimary ? container : null,
        fallbackContainer: useMobilePrimary ? null : container,
        filters: filters(section.id, [section, ...matches])));
  }
  for (final MapEntry(key: id, value: matches) in groups.entries) {
    final section = matches.first;
    final container = id == 'newVideo'
        ? matches
            .map((match) => match.container)
            .whereType<String>()
            .firstOrNull
        : section.container;
    result.add(ProfileSection(
        id: id,
        label: section.label,
        container: container,
        fallbackContainer: section.fallbackContainer,
        desktopName: section.desktopName,
        filters: filters(id, matches)));
  }
  return List.unmodifiable(result);
}

String? canonicalProfileFilter(String section, String? filter) {
  if (section != 'newVideo' || filter == null) return filter;
  final legacy = filter.indexOf(':filter:');
  return legacy < 0 ? filter : 'newVideo${filter.substring(legacy)}';
}

/// Extracts a clean IP location ("IP属地：北京" -> "北京") from a user payload.
String parseIpLocation(Map<String, dynamic> user) {
  final rawPrimary = user['ip_location'];
  final primary = rawPrimary?.toString();
  final value = primary != null && primary.trim().isNotEmpty
      ? primary
      : user['region_name'];
  return plainText('${value ?? ''}').replaceFirst(_ipLocationPrefix, '').trim();
}
