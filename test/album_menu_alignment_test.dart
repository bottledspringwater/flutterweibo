import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/post_detail_api.dart';
import 'package:flutterweibo/detail/post_detail_page.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/profile/profile_section_controller.dart';
import 'package:flutterweibo/profile/profile_section_view.dart';
import 'package:flutterweibo/profile/profile_sections.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/reading/cached_image.dart';
import 'package:flutterweibo/ui/app_ui.dart';

Widget _app(Widget home) => MaterialApp(
    locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: home);

void main() {
  testWidgets('album sub-album pills render above the photo grid and open',
      (tester) async {
    final state = ProfileSectionController(
        load: (_) async => const ProfileSectionPage(images: [
              PostImage(
                  thumbnailUrl: 'https://x/a.jpg', fullUrl: 'https://x/a.jpg')
            ], links: [
              ProfileSectionLink(
                  title: 'Selfies',
                  url: 'https://m.weibo.cn/p/index?containerid=abc123'),
              ProfileSectionLink(
                  title: 'Places',
                  url: 'https://m.weibo.cn/p/index?containerid=def456'),
            ]));
    await state.refresh();
    Future<Map<String, dynamic>> get(Uri _) async => {'ok': 0};
    await tester.pumpWidget(_app(Builder(
        builder: (context) => Scaffold(
            body: CustomScrollView(
                slivers: profileSectionSlivers(context,
                    uid: '2',
                    state: state,
                    getJson: get,
                    section:
                        const ProfileSection(id: 'album', label: 'Album')))))));
    await tester.pump();
    final pill = tester.getTopLeft(find.text('Selfies')).dy;
    final grid = tester.getTopLeft(find.byType(AppPressable).last).dy;
    expect(pill, lessThan(grid));
    expect(find.text('Selfies'), findsOneWidget);
    expect(find.byType(ListTile), findsNothing);
    await tester.tap(find.text('Places'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ProfileSectionPageView), findsOneWidget);
  });

  testWidgets('inline comment username top aligns with avatar top',
      (tester) async {
    await tester.pumpWidget(_app(PostDetailPage(
        initial: const WeiboPost(id: '1', author: 'author', text: 'post'),
        api: PostDetailApi(
            getJson: (uri) async => uri.path == '/comments/hotflow'
                ? {
                    'ok': 1,
                    'data': {
                      'data': [
                        {
                          'idstr': '7',
                          'text': 'hi',
                          'user': {'screen_name': 'rootuser'},
                        }
                      ],
                      'max': 0,
                    }
                  }
                : {'ok': 1, 'data': []}))));
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNothing);
    final row = find
        .ancestor(of: find.text('rootuser'), matching: find.byType(InkWell))
        .first;
    final avatar = tester
        .getTopLeft(
            find.descendant(of: row, matching: find.byType(CachedAvatar)).first)
        .dy;
    final name = tester.getTopLeft(find.text('rootuser')).dy;
    expect(name - avatar, lessThanOrEqualTo(8));
  });
}
