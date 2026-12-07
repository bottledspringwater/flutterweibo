import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/post_card.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

Widget card(
        {required WeiboPost post,
        WeiboPost? fallback,
        String language = 'zh',
        bool detail = false}) =>
    MaterialApp(
        locale: Locale(language),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates
        ],
        home: Scaffold(
            body: PostCard(
                post: post,
                metadataFallback: fallback,
                detailLayout: detail,
                showMetrics: false)));

WeiboPost post(int? type, {String? label}) => WeiboPost.fromJson({
      'idstr': '1',
      'text': 'Body',
      'user': {'screen_name': 'Author'},
      if (type != null || label != null)
        'visible': {
          if (type != null) 'type': type,
          if (label != null) 'text': label,
        },
    });

void main() {
  for (final language in ['zh', 'en']) {
    for (final detail in [false, true]) {
      testWidgets(
          'numeric restricted audiences have labels ($language, detail=$detail)',
          (tester) async {
        for (final sample in [
          (10, language == 'zh' ? '仅粉丝可见' : 'Followers only'),
          (9, language == 'zh' ? '仅付费会员可见' : 'Paid members only'),
          (6, language == 'zh' ? '仅好友圈可见' : 'Friends circle only'),
          (1, language == 'zh' ? '仅自己可见' : 'Only me'),
        ]) {
          await tester.pumpWidget(
              card(post: post(sample.$1), language: language, detail: detail));
          expect(find.text(sample.$2), findsOneWidget);
          expect(find.byIcon(Icons.lock_outline), findsOneWidget);
        }
      });
    }
  }

  testWidgets('detail fallback labels a restricted post until metadata arrives',
      (tester) async {
    await tester
        .pumpWidget(card(post: post(null), fallback: post(10), detail: true));
    expect(find.text('仅粉丝可见'), findsOneWidget);
    await tester
        .pumpWidget(card(post: post(0), fallback: post(10), detail: true));
    expect(find.text('仅粉丝可见'), findsNothing);
    expect(find.byIcon(Icons.lock_outline), findsNothing);
  });

  testWidgets('unknown types retain supplied labels without inventing a scope',
      (tester) async {
    await tester.pumpWidget(card(post: post(88, label: '指定分组可见')));
    expect(find.text('指定分组可见'), findsOneWidget);
    await tester.pumpWidget(card(post: post(88)));
    expect(find.byIcon(Icons.lock_outline), findsNothing);
  });
}
