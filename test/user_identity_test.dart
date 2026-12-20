import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_snapshot.dart';
import 'package:flutterweibo/profile/profile_api.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/messages/messages_api.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/identity/user_name.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

void main() {
  test('desktop VIP icon supplies missing membership fields', () {
    UserIdentity parse(int? svip, int vvip) => UserIdentity.fromJson({
          'icon_list': [
            null,
            {'type': 'vip', 'data': false},
            {
              'type': 'VIP',
              'data': {
                'mbtype': 12,
                'mbrank': '8',
                if (svip != null) 'svip': svip,
                'vvip': vvip
              }
            },
          ],
        });
    for (final (svip, vvip, expected) in [
      (1, 0, Membership.svip),
      (null, 1, Membership.svip),
      (0, 1, Membership.vip),
      (0, 0, Membership.vip),
    ]) {
      final identity = parse(svip, vvip);
      expect(identity.membership, expected);
      expect(identity.rank, 8);
      expect(
          UserIdentity.fromSnapshot(identity.toSnapshot()).svipKnown, isTrue);
    }
    expect(
        UserIdentity.fromJson(
            {'mbtype': 2, 'mbrank': 1, 'svip': 1, 'icon_list': []}).membership,
        isNull);
  });

  test('only explicit downgrade or expiration replaces a known SVIP', () {
    const active = {'mbtype': 12, 'mbrank': 6};
    WeiboPost post(Map<String, int> user) =>
        WeiboPost.fromJson({'idstr': '123', 'user': user, 'text': 'body'});
    final previous = post({...active, 'svip': 1});
    for (final (user, expected, known) in [
      (<String, int>{}, Membership.svip, true),
      (active, Membership.svip, true),
      ({...active, 'svip': 0}, Membership.vip, true),
      ({'mbtype': 0}, null, false),
    ]) {
      final next = post(user);
      for (final identity in [
        next.identity.supplementFrom(previous.identity),
        reconcilePostMedia(next, previous).identity
      ]) {
        expect(identity.membership, expected);
        expect(identity.svipKnown, known);
      }
    }
  });

  test('ancillary identity hints do not erase a known badge category', () {
    final saved = UserIdentity.fromJson({
      'mbtype': 12,
      'mbrank': 3,
      'verified': true,
      'verified_type': 0,
    });
    final hints = UserIdentity.fromJson({'svip': 0, 'verified_type_ext': 0});
    final restored = UserIdentity.fromSnapshot(hints.toSnapshot());
    final merged = restored.supplementFrom(saved);
    expect(merged.membership, Membership.vip);
    expect(merged.verification, Verification.personal);
    expect(
        UserIdentity.fromJson({'mbtype': 0}).supplementFrom(saved).membership,
        isNull);
    expect(
        UserIdentity.fromJson({'mbrank': 0}).supplementFrom(saved).membership,
        isNull);
    expect(
        UserIdentity.fromJson({'verified': false})
            .supplementFrom(saved)
            .verification,
        isNull);
    expect(
        UserIdentity.fromJson({'verified_type': -1})
            .supplementFrom(saved)
            .verification,
        isNull);
  });

  test('partial updates retain independent identity evidence across snapshots',
      () {
    final original = UserIdentity.fromJson({
      'mbtype': 12,
      'mbrank': 3,
      'verified': true,
      'verified_type': 0,
    });
    final verificationOnly = UserIdentity.fromJson({'verified': true});
    final merged = verificationOnly.supplementFrom(original);
    expect(merged.membership, Membership.vip);
    expect(merged.rank, 3);
    expect(merged.verification, Verification.generic);
    final membershipExpired = UserIdentity.fromJson({'mbtype': 0});
    final restored = UserIdentity.fromSnapshot(membershipExpired.toSnapshot());
    final expired = restored.supplementFrom(merged);
    expect(expired.membership, isNull);
    expect(expired.verification, Verification.generic);
    final sparse = const UserIdentity().supplementFrom(expired);
    expect(sparse.membership, isNull);
    expect(sparse.verification, Verification.generic);
    final oldKnown = UserIdentity.fromSnapshot({'known': true});
    expect(oldKnown.supplementFrom(original).isEmpty, isTrue);
  });

  test('active membership follows official mbtype, rank and svip conditions',
      () {
    expect(
        UserIdentity.fromJson({'mbtype': 2, 'mbrank': 7}).membership, isNull);
    expect(
        UserIdentity.fromJson({'mbtype': 12, 'mbrank': 0}).membership, isNull);
    final member =
        UserIdentity.fromJson({'mbtype': '12', 'mbrank': '7', 'svip': 1});
    expect(member.membership, Membership.svip);
    expect(member.rank, 7);
    expect(UserIdentity.fromJson({'mbtype': 12, 'mbrank': 3}).membership,
        Membership.vip);
    expect(
        UserIdentity.fromJson({'mbtype': 12, 'mbrank': 7, 'svip': 2})
            .membership,
        Membership.member);
  });

  test('notification merges preserve independent identity categories and UID',
      () {
    final original = MessageEntry(
        id: '1',
        author: 'Name',
        text: 'body',
        uid: '3',
        identity: UserIdentity.fromJson(
            {'mbtype': 12, 'mbrank': 3, 'verified': true, 'verified_type': 0}));
    final current = MessageEntry(
        id: '1',
        author: 'Name',
        text: 'body',
        uid: '3',
        identity: UserIdentity.fromJson({'mbtype': 0}));
    final merged = current.supplementFrom(original);
    expect(merged.identity.membership, isNull);
    expect(merged.identity.verification, Verification.personal);
    final changedUser =
        MessageEntry(id: '1', author: 'Other', text: 'body', uid: '4');
    expect(changedUser.supplementFrom(original).identity.isEmpty, isTrue);
  });

  test('unverified, retired and unknown verification never become active V',
      () {
    expect(
        UserIdentity.fromJson({'verified': false, 'verified_type': 0})
            .verification,
        isNull);
    expect(
        UserIdentity.fromJson({'verified': true, 'verified_type': 0})
            .verification,
        Verification.personal);
    expect(
        UserIdentity.fromJson({'verified': true, 'verified_type': 2})
            .verification,
        Verification.organization);
    expect(
        UserIdentity.fromJson(
                {'verified': true, 'verified_type': 2, 'verified_type_ext': -1})
            .verification,
        Verification.inactive);
    expect(
        UserIdentity.fromJson({'verified': true, 'verified_type': 99})
            .verification,
        Verification.generic);
    expect(
        UserIdentity.fromJson({
          'verified_type': 220,
          'badge': {'level': 9}
        }).isEmpty,
        isTrue);
  });

  test('post identity survives shared offline snapshots and old snapshots load',
      () {
    final post = WeiboPost.fromJson({
      'id': '1',
      'text': 'body',
      'user': {
        'screen_name': 'name',
        'mbtype': 12,
        'mbrank': 6,
        'svip': 1,
        'verified': true,
        'verified_type': 0
      }
    });
    expect(post.identity.membership, Membership.svip);
    final restored = postFromSnapshot(postToSnapshot(post));
    expect(restored.identity.rank, 6);
    expect(restored.identity.verification, Verification.personal);
    final old = postToSnapshot(post)..remove('identity');
    expect(postFromSnapshot(old).identity.isEmpty, isTrue);
  });

  test('profile retains membership separately from verified reason', () async {
    final profile = await ProfileApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'userInfo': {
                  'id': '12',
                  'screen_name': 'name',
                  'mbtype': 12,
                  'mbrank': 4,
                  'svip': 1,
                  'verified': true,
                  'verified_type': 2
                }
              }
            }).fetch('12');
    expect(profile.identity.membership, Membership.svip);
    expect(profile.identity.verification, Verification.organization);
  });

  test(
      'comment rows retain identity and notification cache preserves revocation',
      () async {
    final api = PostDetailApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'data': [
                  {
                    'id': '2',
                    'text': 'comment',
                    'user': {
                      'id': '3',
                      'screen_name': 'name',
                      'mbtype': 12,
                      'mbrank': 6,
                      'svip': 1
                    }
                  }
                ],
                'max_id': 0
              }
            });
    final rows =
        await api.fetchEntries('1', DetailTab.comments, order: DetailOrder.hot);
    expect(rows.entries.single.identity.membership, Membership.svip);
    final old = MessageEntry(
        id: '1',
        author: 'name',
        text: 'body',
        uid: '3',
        identity:
            UserIdentity.fromJson({'mbtype': 12, 'mbrank': 6, 'svip': 1}));
    final removed = MessageEntry(
        id: '1',
        author: 'name',
        text: 'body',
        uid: '3',
        identity: UserIdentity.fromJson({'mbtype': 0, 'mbrank': 6}));
    expect(removed.supplementFrom(old).identity.isEmpty, isTrue);
    final cached = MessageEntry.fromCache(old.toCache());
    expect(cached.identity.membership, Membership.svip);
    expect(cached.identity.rank, 6);
  });

  testWidgets('long names and identity fit narrow layouts at large text scale',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        home: Scaffold(
            body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(2)),
                child: SizedBox(
                    width: 180,
                    child: UserName(
                        name: 'A very long account name',
                        identity: UserIdentity.fromJson({
                          'mbtype': 12,
                          'mbrank': 7,
                          'svip': 1,
                          'verified': true,
                          'verified_type': 0
                        })))))));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byType(UserName), findsOneWidget);
    expect(find.byTooltip('SVIP 7'), findsOneWidget);
    expect(find.byTooltip('Verified account'), findsOneWidget);
  });
}
