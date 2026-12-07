import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/ip_location_settings.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/profile/profile_api.dart';

Widget app(Widget home) => MaterialApp(
    locale: const Locale('zh'),
    supportedLocales: const [Locale('zh'), Locale('en')],
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    home: home);

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  test('post region is parsed and normalized', () {
    WeiboPost post(Map<String, dynamic> extra) => WeiboPost.fromJson({
          'idstr': '1',
          'text': 'x',
          'user': {'screen_name': 'a'},
          ...extra,
        });
    expect(post({'region_name': '发布于 北京'}).region, '北京');
    expect(post({'region_name': '发布于北京'}).region, '北京');
    expect(post({'ip_location': '来自 广东 '}).region, '广东');
    expect(post({}).region, '');
    expect(post({'region_name': '发布于 '}).region, '');
  });

  for (final detail in [false, true]) {
    testWidgets('post card shows region after source (detail=$detail)',
        (tester) async {
      await tester.pumpWidget(app(Scaffold(
          body: PostCard(
              detailLayout: detail,
              post: const WeiboPost(
                  id: '1',
                  author: 'a',
                  text: 't',
                  rawTime: '',
                  source: 'iPhone 15 Pro',
                  region: '北京')))));
      expect(find.textContaining('iPhone 15 Pro · 北京'), findsOneWidget);
      await tester.pumpWidget(app(Scaffold(
          body: PostCard(
              detailLayout: detail,
              post: const WeiboPost(
                  id: '1', author: 'a', text: 't', region: '北京')))));
      expect(find.text('北京'), findsOneWidget);
    });
  }

  test('profile ip location prefix is stripped', () {
    expect(parseIpLocation({'ip_location': 'IP属地：北京'}), '北京');
    expect(parseIpLocation({'ip_location': 'IP属地:上海'}), '上海');
    expect(parseIpLocation({}), '');
  });

  testWidgets(
      'comments and sub-comments show region after time and honor toggle',
      (tester) async {
    addTearDown(() => IpLocationSettings.setEnabled(true));
    Map<String, dynamic> comment(String id, String text, Map extra) => {
          'idstr': id,
          'text': text,
          'created_at': 'Mon Jan 01 08:10:00 +0800 2024',
          'user': {'screen_name': '读者'},
          ...extra,
        };
    final api = PostDetailApi(getJson: (uri) async {
      switch (uri.path) {
        case '/statuses/show':
          return {
            'ok': 1,
            'data': {
              'idstr': '123',
              'text': '微博正文内容',
              'user': {'idstr': '42'},
            }
          };
        case '/comments/hotFlowChild':
          return {
            'ok': 1,
            'data': [
              comment('4', '子回复内容', {'region_name': '发布于 广东'})
            ]
          };
        default:
          return {
            'ok': 1,
            'data': {
              'data': [
                comment('1', '有回复的评论', {'source': '来自上海', 'reply_count': 1})
              ],
              'max': 1,
            }
          };
      }
    });
    await tester.pumpWidget(app(PostDetailPage(
        initial: const WeiboPost(id: '123', author: '作者', text: '正文'),
        api: api)));
    await tester.pumpAndSettle();
    expect(find.textContaining(' · 上海'), findsOneWidget);
    await IpLocationSettings.setEnabled(false);
    await tester.pumpAndSettle();
    expect(find.textContaining('上海'), findsNothing);
    await IpLocationSettings.setEnabled(true);

    await tester.tap(find.text('查看 1 条回复'));
    await tester.pumpAndSettle();
    expect(find.textContaining(' · 广东'), findsOneWidget);
  });
}
