import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_actions.dart';
import 'package:flutterweibo/profile/profile_page.dart';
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
