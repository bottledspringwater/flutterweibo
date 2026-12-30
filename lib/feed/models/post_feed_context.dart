import '../../performance/fast_patterns.dart';
import 'weibo_primitives_and_text.dart';

final _archiveDateTitle = RegExp(r'^\d{4}年(?:\d{1,2}月)?$|^\d{1,2}月$');
final _userinfoUidPattern = RegExp(r'(?:^|[?&/])uid=(\d+)(?:$|[&#])');
final _likedContextTitle = RegExp(r'赞过的微博|赞了这条微博');
const _adLabels = {'广告', '推广', '热推', '品牌推广', '商业推广'};
const _otherTitles = {
  '置顶',
  '公开',
  '仅自己可见',
  '好友圈',
  '仅好友圈可见',
  '仅粉丝可见',
  '粉丝可见',
  '专属内容'
};

String _text(Object? value) => value == null ? '' : plainText('$value').trim();

bool isLikedContextLabel(String? label) =>
    label != null && _likedContextTitle.hasMatch(label);

bool isWeiboLikedActivityRow(Map<String, dynamic> row) {
  bool matches(Map<String, dynamic> map) =>
      isLikedContextLabel(_text(asMap(map['title'])['text'])) ||
      isLikedContextLabel(_text(map['mblogtypename'])) ||
      isLikedContextLabel(_text(map['card_type_name']));
  if (matches(row)) return true;
  final mblog = asMap(row['mblog']);
  return mblog.isNotEmpty && matches(mblog);
}

bool isWeiboCommercialAd(Map<String, dynamic> json) {
  if (weiboFlag(json['isAd']) == true ||
      weiboFlag(json['is_ad']) == true ||
      integer(json['ad_state']) == 1 ||
      json['readtimetype']?.toString().trim() == 'adMblog' ||
      json['mark'].toString().contains('reallog_mark_ad') ||
      integer(json['content_auth']) == 5) return true;
  final promotion = asMap(json['promotion']);
  if (promotion.isNotEmpty &&
      (promotion['type'] == 'ad' ||
          const [
            'adtype',
            'ad_tag',
            'monitor_log',
            'monitor_url',
            'cust_id',
            'mark',
            'recommend'
          ].any((key) => promotion[key] != null))) return true;
  final action = asMap(asMap(json['extra_button_info'])['actionlog']);
  return action['source']?.toString().trim() == 'ad_reduce' ||
      _adLabels.contains(_text(asMap(json['title'])['text'])) ||
      _adLabels.contains(_text(json['mblogtypename'])) ||
      _adLabels.contains(_text(json['card_type_name']));
}

enum PostFeedContextKind { socialContext, recommended, unfollowedInFollowing }

class PostFeedContext {
  const PostFeedContext(
      {required this.kind, this.label, this.targetUid, this.targetName});
  final PostFeedContextKind kind;
  final String? label, targetUid, targetName;

  @override
  bool operator ==(Object other) =>
      other is PostFeedContext &&
      kind == other.kind &&
      label == other.label &&
      targetUid == other.targetUid &&
      targetName == other.targetName;
  @override
  int get hashCode => Object.hash(kind, label, targetUid, targetName);

  Map<String, dynamic> toSnapshot() => {
        'kind': kind.name,
        if (label != null) 'label': label,
        if (targetUid != null) 'targetUid': targetUid,
        if (targetName != null) 'targetName': targetName,
      };

  static PostFeedContext? fromSnapshot(Object? raw) {
    if (raw is! Map) return null;
    final kind = PostFeedContextKind.values
        .where((k) => k.name == raw['kind'])
        .firstOrNull;
    if (kind == null) return null;
    String? read(String key) {
      final value = raw[key];
      return value is String && value.trim().isNotEmpty ? value.trim() : null;
    }

    final uid = read('targetUid');
    return PostFeedContext(
        kind: kind,
        label: read('label'),
        targetUid: isPositiveNumericId(uid) ? uid : null,
        targetName: read('targetName'));
  }
}

String? _schemeUid(Object? scheme) {
  final id = _userinfoUidPattern.firstMatch('${scheme ?? ''}')?.group(1);
  return isPositiveNumericId(id) ? id : null;
}

(String?, String?) _target(Map<String, dynamic> title) {
  final structs = title['structs'];
  if (structs is List) {
    for (final entry in structs.whereType<Map>()) {
      final raw = '${entry['uid'] ?? ''}';
      final uid = isPositiveNumericId(raw) ? raw : _schemeUid(entry['scheme']);
      if (uid == null) continue;
      final name = _text(entry['name']);
      return (uid, name.isEmpty ? null : name);
    }
  }
  return (_schemeUid(title['scheme']), null);
}

bool _hasRecommendationMenu(Map<String, dynamic> json) {
  for (final key in const [
    'mblog_feed_back_menus_format',
    'mblogFeedBackMenusFormat',
    'mblog_menus_new',
    'mblog_menus',
    'menus'
  ]) {
    final menus = json[key];
    if (menus is! List) continue;
    for (final item in menus.whereType<Map>()) {
      if (item['name'] == '今日不看此类推荐' ||
          item['name'] == '今日不再出现此类内容' ||
          integer(asMap(item['actionlog'])['unLike_type']) == 9) return true;
    }
  }
  return false;
}

PostFeedContext? parsePostFeedContext(Map<String, dynamic> json,
    {bool followingFeed = false, String? viewerUid}) {
  final user = asMap(json['user']);
  final authorUid = (user['idstr'] ?? user['id'])?.toString();
  final visible = asMap(json['visible']);
  final title = asMap(json['title']);
  final label = _text(title['text'] ?? json['mblogtypename']);
  final isLikedContext = _likedContextTitle.hasMatch(label);
  if (isWeiboCommercialAd(json) ||
      (weiboFlag(json['can_edit']) == true && !isLikedContext) ||
      (viewerUid != null && authorUid == viewerUid && !isLikedContext) ||
      (integer(visible['type']) ?? 0) != 0) return null;
  final second = weiboFlag(json['is_second_attention']) == true;
  if (label.isNotEmpty &&
      !_otherTitles.contains(label) &&
      label != _text(visible['text']) &&
      label != _text(visible['label']) &&
      !_archiveDateTitle.hasMatch(label) &&
      !_adLabels.contains(label)) {
    final (uid, name) = _target(title);
    return PostFeedContext(
        kind: second || uid != null || isLikedContext
            ? PostFeedContextKind.socialContext
            : PostFeedContextKind.recommended,
        label: label,
        targetUid: uid,
        targetName: name);
  }
  if (followingFeed &&
      (second ||
          _hasRecommendationMenu(json) ||
          weiboFlag(user['following']) == false)) {
    return const PostFeedContext(
        kind: PostFeedContextKind.unfollowedInFollowing);
  }
  return null;
}
