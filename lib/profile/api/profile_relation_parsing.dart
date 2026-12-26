import '../../feed/feed_data.dart';
import '../../identity/user_identity.dart';
import '../../performance/fast_patterns.dart';
import 'profile_models.dart';

final RegExp _containerIdPattern = RegExp(r'^[A-Za-z0-9_-]{1,300}$');
final RegExp _schemeContainerPattern =
    RegExp(r'containerid=([A-Za-z0-9_-]{1,300})');
final RegExp _firstNumberPattern = RegExp(r'(\d+)');

ProfileRelationUser? parseRelationUser(Map<String, dynamic> raw) {
  final uid = '${raw['idstr'] ?? raw['id'] ?? ''}'.trim();
  final name = raw['screen_name'];
  if (!isPositiveNumericId(uid) || name is! String) return null;
  final cleanName = plainText(name).trim();
  if (cleanName.isEmpty) return null;
  final desc = raw['verified'] == true &&
          '${raw['verified_reason'] ?? ''}'.trim().isNotEmpty
      ? plainText('${raw['verified_reason']}')
      : plainText('${raw['description'] ?? ''}');
  return ProfileRelationUser(
    uid: uid,
    name: cleanName,
    avatar: imageUrl(raw['avatar_hd']) ??
        imageUrl(raw['avatar_large']) ??
        imageUrl(raw['profile_image_url']),
    description: desc.trim(),
    identity: UserIdentity.fromJson(raw),
  );
}

void collectRelationCardUsers(
  Map<String, dynamic> card,
  Map<String, ProfileRelationUser> out,
) {
  final userMap = asMap(card['user']);
  if (userMap.isEmpty) return;
  final parsed = parseRelationUser(userMap);
  if (parsed != null) {
    out.putIfAbsent(parsed.uid, () => parsed);
  }
}

String? extractContainerIdFromScheme(Object? scheme) {
  if (scheme is! String || scheme.trim().isEmpty) return null;
  final uri = Uri.tryParse(scheme.trim());
  String? paramContainer;
  try {
    paramContainer = uri?.queryParameters['containerid'];
  } on FormatException {
    paramContainer = null;
  } on ArgumentError {
    paramContainer = null;
  }
  final raw =
      paramContainer ?? _schemeContainerPattern.firstMatch(scheme)?.group(1);
  if (raw == null || !_containerIdPattern.hasMatch(raw)) {
    return null;
  }
  return raw;
}

int? extractTitleCount(String text) {
  final match = _firstNumberPattern.firstMatch(text);
  return match == null ? null : int.tryParse(match.group(1)!);
}

ProfileRelationGroup extractMobileRelationSection(
  Object? rawCards,
  RegExp sectionPattern,
) {
  if (rawCards is! List) return const ProfileRelationGroup();
  final users = <String, ProfileRelationUser>{};
  int? total;
  String? moreContainerId;

  for (final rawCard in rawCards) {
    final card = asMap(rawCard);
    final title = plainText('${card['title'] ?? ''}');
    final desc = plainText('${card['desc'] ?? ''}');
    final itemId = '${card['itemid'] ?? ''}';
    final group = card['card_group'];
    final subMatches = group is List &&
        group.any((sub) {
          final row = asMap(sub);
          final subTitle = plainText('${row['title'] ?? ''}');
          final subDesc = plainText('${row['desc'] ?? ''}');
          return sectionPattern.hasMatch(subTitle) ||
              sectionPattern.hasMatch(subDesc);
        });
    if (!sectionPattern.hasMatch(title) &&
        !sectionPattern.hasMatch(desc) &&
        !sectionPattern.hasMatch(itemId) &&
        !subMatches) {
      continue;
    }
    total ??= extractTitleCount(title) ?? extractTitleCount(desc);
    moreContainerId ??= extractContainerIdFromScheme(card['scheme']);
    collectRelationCardUsers(card, users);
    if (group is List) {
      for (final rawSub in group) {
        final sub = asMap(rawSub);
        collectRelationCardUsers(sub, users);
        final subTitle = plainText('${sub['title'] ?? ''}');
        final subDesc = plainText('${sub['desc'] ?? ''}');
        total ??= extractTitleCount(subTitle) ?? extractTitleCount(subDesc);
        if (sub['user'] == null) {
          moreContainerId ??= extractContainerIdFromScheme(sub['scheme']);
        }
      }
    }
  }
  final list = List<ProfileRelationUser>.unmodifiable(users.values);
  return ProfileRelationGroup(
    users: list,
    total: total ?? (list.isEmpty ? null : list.length),
    moreContainerId: moreContainerId,
  );
}

ProfileRelationGroup mergeRelationGroups(
  ProfileRelationGroup primary,
  ProfileRelationGroup secondary,
) {
  final users = <String, ProfileRelationUser>{
    for (final u in primary.users) u.uid: u,
    for (final u in secondary.users) u.uid: u,
  };
  final list = List<ProfileRelationUser>.unmodifiable(users.values);
  int? total = primary.total;
  if (secondary.total != null && (total == null || secondary.total! > total)) {
    total = secondary.total;
  }
  total ??= list.isEmpty ? null : list.length;
  return ProfileRelationGroup(
    users: list,
    total: total,
    moreContainerId: secondary.moreContainerId ?? primary.moreContainerId,
    hasMore: primary.hasMore || secondary.hasMore,
  );
}
