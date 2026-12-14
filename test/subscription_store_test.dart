import 'dart:async';
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/profile/subscription_store.dart';

void main() {
  test('restores optional identity snapshots and keeps legacy selections',
      () async {
    String saved = jsonEncode({
      'owner': '1',
      'includeSpecial': false,
      'users': [
        {'id': '2', 'name': 'Legacy'},
        {
          'id': '3',
          'name': 'Member',
          'identity': const UserIdentity(
            known: true,
            membership: Membership.svip,
            rank: 6,
            verification: Verification.organization,
          ).toSnapshot(),
        },
      ],
    });
    SubscriptionStore open() => SubscriptionStore(
          uid: '1',
          read: (_) async => saved,
          write: (_, value) async => saved = value,
        );
    final store = open();
    await store.initialize();
    addTearDown(store.dispose);
    await store.setIncludeSpecial(true);
    final restored = open();
    await restored.initialize();
    addTearDown(restored.dispose);
    expect(restored.includeSpecial, isTrue);
    expect(restored.users.map((user) => user.id), ['2', '3']);
    final [legacy, member] = restored.users;
    expect(legacy.identity.known, isFalse);
    expect(member.identity.membership, Membership.svip);
    expect(member.identity.rank, 6);
    expect(member.identity.verification, Verification.organization);
    expect(jsonDecode(saved)['users'][0].containsKey('identity'), isFalse);

    Future<void> updateMember(UserIdentity identity) => restored.setSubscribed(
          (
            id: member.id,
            name: member.name,
            avatar: member.avatar,
            special: null,
            identity: identity,
          ),
          true,
        );
    await updateMember(const UserIdentity());
    expect(restored.users.last.identity.membership, Membership.svip);
    await updateMember(const UserIdentity(known: true));
    await updateMember(const UserIdentity());

    final expired = open();
    await expired.initialize();
    addTearDown(expired.dispose);
    expect(expired.users.last.identity.known, isTrue);
    expect(expired.users.last.identity.isEmpty, isTrue);
  });

  test('local selections persist per owner and special feed defaults on',
      () async {
    final data = <String, String>{};
    SubscriptionStore store(String uid) => SubscriptionStore(
          uid: uid,
          read: (key) async => data[key],
          write: (key, value) async => data[key] = value,
        );
    final first = store('1');
    await first.initialize();
    expect(first.includeSpecial, isTrue);
    await first.setSubscribed((
      id: '2',
      name: 'Alice',
      avatar: null,
      special: true,
      identity: const UserIdentity()
    ), true);
    await first.setIncludeSpecial(false);
    final restored = store('1');
    await restored.initialize();
    expect(restored.users.single.name, 'Alice');
    expect(restored.includeSpecial, isFalse);
    final other = store('3');
    await other.initialize();
    expect(other.users, isEmpty);
    expect(other.includeSpecial, isTrue);
    expect(jsonDecode(data.values.single)['users'][0].containsKey('special'),
        isFalse);
    first.dispose();
    restored.dispose();
    other.dispose();
  });

  test(
      'serialized writes preserve concurrent changes and failures retain state',
      () async {
    var fail = false;
    final saved = <String>[];
    final store = SubscriptionStore(
        uid: '1',
        read: (_) async => null,
        write: (_, value) async {
          if (fail) throw StateError('disk');
          saved.add(value);
        });
    await Future.wait([
      store.setSubscribed((
        id: '2',
        name: 'A',
        avatar: null,
        special: null,
        identity: const UserIdentity()
      ), true),
      store.setSubscribed((
        id: '3',
        name: 'B',
        avatar: null,
        special: null,
        identity: const UserIdentity()
      ), true),
    ]);
    expect(store.users.map((u) => u.id), ['2', '3']);
    fail = true;
    await expectLater(store.setIncludeSpecial(false), throwsStateError);
    expect(store.includeSpecial, isTrue);
    fail = false;
    await store.setSubscribed(store.users.first, false);
    expect(store.users.single.id, '3');
    expect(jsonDecode(saved.last)['users'].length, 1);
    store.dispose();
  });

  test('disposal while restoring prevents queued writes or late notifications',
      () async {
    final pending = Completer<String?>();
    var writes = 0;
    final store = SubscriptionStore(
        uid: '1',
        read: (_) => pending.future,
        write: (_, __) async {
          writes++;
        });
    final edit = store.setIncludeSpecial(false);
    store.dispose();
    pending.complete(null);
    await edit;
    expect(writes, 0);
    expect(store.includeSpecial, isTrue);
  });

  test(
      'initialization retries after a transient read failure and preserves restored selections',
      () async {
    var reads = 0;
    String? saved;
    final store = SubscriptionStore(
        uid: '1',
        read: (_) async {
          reads++;
          if (reads == 1) throw StateError('store temporarily locked');
          return '{"owner":"1","includeSpecial":false,"users":[{"id":"2","name":"Alice"}]}';
        },
        write: (_, value) async {
          saved = value;
        });
    await expectLater(store.initialize(), throwsStateError);
    expect(store.users, isEmpty);
    await Future.wait([store.initialize(), store.initialize()]);
    expect(store.users.single.id, '2');
    expect(store.includeSpecial, isFalse);
    await store.setSubscribed((
      id: '3',
      name: 'Bob',
      avatar: null,
      special: null,
      identity: const UserIdentity()
    ), true);
    expect(jsonDecode(saved!)['users'].map((dynamic user) => user['id']),
        ['2', '3']);
    expect(reads, 2);
    store.dispose();
  });

  test('invalid owner and corrupt storage cannot overwrite local data',
      () async {
    expect(() => SubscriptionStore(uid: ''), throwsArgumentError);
    var writes = 0;
    final store = SubscriptionStore(
        uid: '1',
        read: (_) async => '{broken',
        write: (_, __) async {
          writes++;
        });
    await expectLater(store.initialize(), throwsFormatException);
    await expectLater(store.setIncludeSpecial(false), throwsFormatException);
    expect(writes, 0);
    store.dispose();
  });
}
