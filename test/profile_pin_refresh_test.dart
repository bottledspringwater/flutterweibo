import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/profile/profile_api.dart';
import 'package:flutterweibo/reading/reading_history.dart';
import 'package:flutterweibo/reading/reading_store.dart';

class _RecordingStore extends ReadingStore {
  final observations = <Set<String>>[];
  @override
  Future<Map<String, dynamic>> loadSharedSnapshot(
          String uid, String key) async =>
      {};
  @override
  Future<void> saveSharedSnapshot(
      String uid, String key, Map<String, dynamic> value,
      {String category = 'reading',
      bool protect = false,
      bool authoritative = false,
      int? expectedGeneration}) async {}
  @override
  Future<void> updateProfilePins(String uid, Set<String> pinned,
      {required int observedAt}) async {
    observations.add(pinned);
  }
}

void main() {
  testWidgets(
      'scoped author re-entry makes no reads and pull refresh bypasses cache',
      (tester) async {
    final store = _RecordingStore()..owner.value = '7';
    addTearDown(store.dispose);
    addTearDown(ProfileMemoryCache.clear);
    final calls = <Uri>[];
    Future<Map<String, dynamic>> read(Uri uri) async {
      calls.add(uri);
      if (uri.path == '/api/config') {
        return {
          'ok': 1,
          'data': {'login': true, 'uid': '7', 'st': 'synthetic'}
        };
      }
      if (uri.path == '/ajax/statuses/config') return {'ok': 1, 'data': '7'};
      if (uri.path == '/ajax/profile/info') {
        return {
          'ok': 1,
          'data': {
            'user': {'id': 12, 'screen_name': 'Author', 'following': false},
            'block': false,
            'block_me': false,
            'tabList': [
              {'name': 'feed', 'tabName': '微博', 'containerid': 'posts'}
            ]
          }
        };
      }
      if (uri.path == '/ajax/profile/detail')
        return {
          'ok': 1,
          'data': {'friend_info': 'Friend'}
        };
      return {
        'ok': 1,
        'data': {
          'statuses': [
            {
              'idstr': '123',
              'text': 'Visible post',
              'user': {'idstr': '12', 'screen_name': 'Author'}
            }
          ]
        }
      };
    }

    Future<void> open() async {
      await tester.pumpWidget(ReadingScope(
          store: store,
          child: PostActions(
              api: PostActionsApi(
                  getJson: read,
                  desktopGetJson: read,
                  postForm: (_, __) async =>
                      throw StateError('Unexpected write')),
              child:
                  MaterialApp(home: ProfilePage(uid: '12', getJson: read)))));
      await tester.pumpAndSettle();
      expect(find.text('Author'), findsWidgets);
    }

    await open();
    expect(
        calls
            .where((u) => u.path == '/api/container/getIndex')
            .map((u) => u.queryParameters['containerid']),
        ['posts']);
    expect(calls.where((u) => u.path == '/ajax/profile/info'), hasLength(1));
    expect(calls.where((u) => u.path == '/ajax/profile/detail'), hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
    calls.clear();
    await open();
    expect(calls, isEmpty);
    final refresh = tester
        .widget<RefreshIndicator>(find.bySubtype<RefreshIndicator>())
        .onRefresh();
    await tester.pumpAndSettle();
    await refresh;
    expect(calls.where((u) => u.path == '/ajax/profile/info'), hasLength(1));
    expect(calls.where((u) => u.path == '/ajax/profile/detail'), hasLength(1));
    expect(calls.where((u) => u.queryParameters['containerid'] == 'posts'),
        hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'opening and refreshing own profile reconciles pins without writes',
      (tester) async {
    final store = _RecordingStore()..owner.value = '7';
    store.pins.value = {'123': (pinned: true, observedAt: 100)};
    var pinned = false, reads = 0;
    Future<Map<String, dynamic>> read(Uri uri) async {
      if (uri.host == 'weibo.com') {
        if (uri.path == '/ajax/statuses/mymblog') {
          reads++;
          return {
            'ok': 1,
            'data': {
              'list': [
                {
                  'idstr': '123',
                  'user': {'idstr': '7'},
                  'isTop': pinned
                }
              ]
            }
          };
        }
        return {'ok': 0};
      }
      if (uri.path == '/api/config')
        return {
          'ok': 1,
          'data': {'login': true, 'uid': '7', 'st': 'synthetic'}
        };
      if (!uri.queryParameters.containsKey('containerid'))
        return {
          'ok': 1,
          'data': {
            'userInfo': {'idstr': '7', 'screen_name': '作者'},
            'tabsInfo': {
              'tabs': [
                {'tab_type': 'weibo', 'containerid': 'posts'}
              ]
            }
          }
        };
      return {
        'ok': 1,
        'data': {
          'statuses': [
            {
              'idstr': '123',
              'text': '正文',
              'user': {'idstr': '7', 'screen_name': '作者'}
            }
          ]
        }
      };
    }

    final actions = PostActionsApi(
        getJson: read,
        desktopGetJson: read,
        postForm: (_, __) async => throw StateError('Unexpected write'));
    await tester.pumpWidget(ReadingScope(
        store: store,
        child: PostActions(
            api: actions,
            child: MaterialApp(home: ProfilePage(uid: '7', getJson: read)))));
    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(store.observations, [<String>{}]);
    pinned = true;
    final refresh = tester
        .widget<RefreshIndicator>(find.bySubtype<RefreshIndicator>())
        .onRefresh();
    await tester.pumpAndSettle();
    await refresh;
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(store.observations, [
      <String>{},
      {'123'}
    ]);
    await tester.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });
}
