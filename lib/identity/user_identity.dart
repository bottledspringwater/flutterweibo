enum Membership { vip, svip, member }

enum Verification {
  personal,
  gold,
  orange,
  organization,
  red,
  inactive,
  generic
}

/// Account identity only. Activity badges, sticker collections and expired VIP
/// ranks are deliberately excluded. Mapping follows the official mobile header.
class UserIdentity {
  const UserIdentity(
      {this.membership,
      this.rank,
      this.verification,
      this.known = false,
      this.svipKnown = false,
      bool? membershipKnown,
      bool? verificationKnown})
      : membershipKnown = membershipKnown ?? known,
        verificationKnown = verificationKnown ?? known;
  final Membership? membership;
  final int? rank;
  final Verification? verification;
  final bool known;
  final bool svipKnown;
  final bool membershipKnown, verificationKnown;
  bool get isEmpty => membership == null && verification == null;

  /// Sparse user rows may describe only one category. An explicit expiration
  /// overrides that category, while absent fields keep the previous evidence.
  UserIdentity supplementFrom(UserIdentity? previous) {
    if (previous == null) return this;
    final hasMembership = membershipKnown || membership != null;
    final keepPreviousTier = !hasMembership ||
        (membership == Membership.vip &&
            !svipKnown &&
            previous.membership == Membership.svip);
    final hasVerification = verificationKnown || verification != null;
    return UserIdentity(
      membership: keepPreviousTier ? previous.membership : membership,
      svipKnown: keepPreviousTier ? previous.svipKnown : svipKnown,
      rank: hasMembership ? rank : previous.rank,
      verification: hasVerification ? verification : previous.verification,
      known: known || previous.known,
      membershipKnown: membershipKnown || previous.membershipKnown,
      verificationKnown: verificationKnown || previous.verificationKnown,
    );
  }

  factory UserIdentity.fromJson(Map<String, dynamic> user) {
    int? number(Object? value) => value is int
        ? value
        : value is String
            ? int.tryParse(value)
            : null;
    Map? vipData;
    final icons = user['icon_list'];
    if (icons is List) {
      for (final entry in icons) {
        if (entry is Map &&
            '${entry['type']}'.toLowerCase() == 'vip' &&
            entry['data'] is Map) {
          vipData = entry['data'] as Map;
          break;
        }
      }
    }
    final type = number(user['mbtype']) ?? number(vipData?['mbtype']);
    final rank = number(user['mbrank']) ?? number(vipData?['mbrank']);
    final svip = number(user['svip']) ?? number(vipData?['svip']);
    final vvip = number(user['vvip']) ?? number(vipData?['vvip']);
    final active =
        type != null && type > 2 && rank != null && rank > 0 && rank <= 99;
    final hasExplicitSvip = svip != null || vvip != null;
    final svipKnown = active && hasExplicitSvip;
    final verified = user['verified'] == true ||
        user['verified'] == 1 ||
        user['verified'] == '1';
    final vtype = number(user['verified_type']),
        ext = number(user['verified_type_ext']);
    final verification = !verified
        ? null
        : switch (vtype) {
            0 => ext == 1
                ? Verification.gold
                : ext == 2
                    ? Verification.orange
                    : Verification.personal,
            final int t when t > 0 && t < 8 => ext == -1
                ? Verification.inactive
                : t == 3 && ext == 53
                    ? Verification.red
                    : Verification.organization,
            _ => Verification.generic,
          };
    // A subtype or decoration hint alone cannot confirm activity/expiration.
    final membershipKnown =
        active || (type != null && type <= 2) || (rank != null && rank <= 0);
    final verifiedValue = user['verified'];
    final verificationKnown = verifiedValue is bool ||
        verifiedValue == 0 ||
        verifiedValue == 1 ||
        verifiedValue == '0' ||
        verifiedValue == '1' ||
        (vtype != null && vtype < 0);
    return UserIdentity(
      membership: !active
          ? null
          : svip == 1 || (svip == null && vvip == 1)
              ? Membership.svip
              : svip == null || svip == 0
                  ? Membership.vip
                  : Membership.member,
      svipKnown: svipKnown,
      rank: active ? rank : null,
      verification: verification,
      known: membershipKnown || verificationKnown,
      membershipKnown: membershipKnown,
      verificationKnown: verificationKnown,
    );
  }

  Map<String, dynamic> toSnapshot() => {
        'known': known,
        'svipKnown': svipKnown,
        'membershipKnown': membershipKnown,
        'verificationKnown': verificationKnown,
        'membership': membership?.name,
        'rank': rank,
        'verification': verification?.name,
      };

  factory UserIdentity.fromSnapshot(Object? value) {
    if (value is! Map) return const UserIdentity();
    final membership = Membership.values
        .where((v) => v.name == value['membership'])
        .firstOrNull;
    final rank = value['rank'];
    return UserIdentity(
      known: value['known'] == true,
      svipKnown: value['svipKnown'] == true,
      membershipKnown: value['membershipKnown'] is bool
          ? value['membershipKnown'] as bool
          : value['known'] == true,
      verificationKnown: value['verificationKnown'] is bool
          ? value['verificationKnown'] as bool
          : value['known'] == true,
      membership: rank is int && rank > 0 && rank <= 99 ? membership : null,
      rank: rank is int && rank > 0 && rank <= 99 ? rank : null,
      verification: Verification.values
          .where((v) => v.name == value['verification'])
          .firstOrNull,
    );
  }
}
