import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutterweibo/navigation/home_board_navigation.dart';
import 'package:flutterweibo/profile/profile_page.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';

Map<String, dynamic> post(String id, String text) => {
      'idstr': id,
      'text': text,
      'user': {'id': 12, 'screen_name': 'Alice'}
    };
void main() {
  Widget profile(Future<Map<String, dynamic>> Function(Uri) get) => MaterialApp(
      locale: const Locale('zh'),
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: [
        AppLocalizations.delegate,
        ...GlobalMaterialLocalizations.delegates
      ],
      home: ProfilePage(uid: '12', getJson: get));

  testWidgets(
      'server tabs are scrollable, preserve per-section data and retain unknown destinations',
      (tester) async {
    var audioCalls = 0, feedCalls = 0;
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path == '/ajax/profile/info')
        return {
          'ok': 1,
          'data': {
            'user': {'id': 12},
            'tabList': [
              {'name': 'home', 'tabName': '精选'},
              {'name': 'feed', 'tabName': '微博'},
              {'name': 'newVideo', 'tabName': '视频'},
              {'name': 'superTopic', 'tabName': '超话'},
              {'name': 'audio', 'tabName': '音频'},
              {'name': 'album', 'tabName': '相册'},
              {'name': 'article', 'tabName': '文章'},
              {'name': 'future', 'tabName': '动态新栏'}
            ]
          }
        };
      if (uri.path == '/ajax/profile/getAudioList') {
        audioCalls++;
        return {
          'ok': 1,
          'data': {
            'list': [post('audio$audioCalls', '音频内容$audioCalls')],
            'next_cursor': audioCalls == 1 ? 'next' : -1
          }
        };
      }
      if (uri.queryParameters['containerid'] == 'posts') {
        feedCalls++;
        return {
          'ok': 1,
          'data': {
            'statuses': [post('1', '原微博列表')]
          }
        };
      }
      return {
        'ok': 1,
        'data': {
          'userInfo': {'id': 12, 'screen_name': 'Alice'},
          'tabsInfo': {
            'tabs': [
              {'tab_type': 'weibo', 'title': '微博', 'containerid': 'posts'}
            ]
          }
        }
      };
    }

    await tester.pumpWidget(profile(get));
    await tester.pumpAndSettle();
    expect(find.text('原微博列表'), findsOneWidget);
    expect(
        tester
            .widget<HomeStyleTabs<String>>(find.byType(HomeStyleTabs<String>))
            .labels,
        hasLength(8));
    await tester.ensureVisible(_profileTab('音频'));
    await tester.tap(_profileTab('音频'));
    await tester.pumpAndSettle();
    expect(find.text('音频内容1'), findsOneWidget);
    expect(find.text('原微博列表'), findsNothing);
    expect(audioCalls, 2);
    await tester.ensureVisible(_profileTab('微博'));
    await tester.tap(_profileTab('微博'));
    await tester.pumpAndSettle();
    expect(find.text('原微博列表'), findsOneWidget);
    expect(feedCalls, 1);
    await tester.ensureVisible(_profileTab('音频'));
    await tester.tap(_profileTab('音频'));
    await tester.pumpAndSettle();
    expect(audioCalls, 2);
    await tester.ensureVisible(_profileTab('动态新栏'));
    await tester.tap(_profileTab('动态新栏'));
    await tester.pumpAndSettle();
    expect(find.text('此栏目暂用微博网页版打开'), findsOneWidget);
    expect(find.text('在微博中打开'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('late section result does not replace selected post list',
      (tester) async {
    final pending = Completer<Map<String, dynamic>>();
    Future<Map<String, dynamic>> get(Uri uri) async {
      if (uri.path == '/ajax/profile/info')
        return {
          'ok': 1,
          'data': {
            'user': {'id': 12},
            'tabList': [
              {'name': 'feed', 'tabName': '微博'},
              {'name': 'audio', 'tabName': '音频'}
            ]
          }
        };
      if (uri.path == '/ajax/profile/getAudioList') return pending.future;
      if (uri.queryParameters['containerid'] == 'posts')
        return {
          'ok': 1,
          'data': {
            'statuses': [post('1', '原微博列表')]
          }
        };
      return {
        'ok': 1,
        'data': {
          'userInfo': {'id': 12, 'screen_name': 'Alice'},
          'tabsInfo': {
            'tabs': [
              {'tab_type': 'weibo', 'title': '微博', 'containerid': 'posts'}
            ]
          }
        }
      };
    }

    await tester.pumpWidget(profile(get));
    await tester.pumpAndSettle();
    await tester.tap(_profileTab('音频'));
    await tester.pump();
    await tester.tap(_profileTab('微博'));
    await tester.pumpAndSettle();
    pending.complete({
      'ok': 1,
      'data': {
        'list': [post('9', '旧请求音频')],
        'next_cursor': -1
      }
    });
    await tester.pumpAndSettle();
    expect(find.text('原微博列表'), findsOneWidget);
    expect(find.text('旧请求音频'), findsNothing);
  });
}

Finder _profileTab(String label) => find.descendant(
    of: find.byType(HomeStyleTabs<String>), matching: find.text(label));
