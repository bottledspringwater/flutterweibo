import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/detail/action_composer.dart';
import 'package:flutterweibo/detail/composer/composer_state.dart';
import 'package:flutterweibo/detail/composer_entity_picker.dart';
import 'package:flutterweibo/detail/original_post_draft.dart';
import 'package:flutterweibo/emoji/emoji_catalog_store.dart';
import 'package:flutterweibo/emoji/emoji_text.dart';
import 'package:flutterweibo/feed/feed_data.dart';
import 'package:flutterweibo/feed/home_boards.dart';
import 'package:flutterweibo/identity/user_identity.dart';
import 'package:flutterweibo/l10n/app_localizations.dart';
import 'package:flutterweibo/l10n/copy.dart';
import 'package:flutterweibo/performance/background_work.dart';
import 'package:flutterweibo/profile/api/profile_section_parsing.dart';
import 'package:flutterweibo/profile/groups/follow_group_parsing.dart';
import 'package:flutterweibo/profile/profile_sections.dart';
import 'package:flutterweibo/reading/db/document_codec.dart';
import 'package:material_ui/material_ui.dart';

const _minimalGifBase64 =
    'R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7';

List<int> _minimalPngBytes() => const [
      0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, // PNG signature
      0x00, 0x00, 0x00, 0x0d, // IHDR length
      0x49, 0x48, 0x44, 0x52, // IHDR
    ];

List<int> _minimalWebpBytes() => [
      ...'RIFF'.codeUnits,
      0x04,
      0x00,
      0x00,
      0x00,
      ...'WEBP'.codeUnits,
      ...'VP8 '.codeUnits,
    ];

List<int> _minimalBmpBytes() => [
      ...'BM'.codeUnits,
      0x10,
      0x00,
      0x00,
      0x00,
      0x00,
      0x00,
      0x00,
      0x00,
      0x00,
      0x00,
    ];

void _mockChannel(String name, Future<Object?> Function(MethodCall) handler) {
  final channel = MethodChannel(name);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, handler);
  addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
}

Widget _composerHarness(Widget home, {EmojiCatalogStore? emoji}) {
  final app = MaterialApp(
    locale: const Locale('en'),
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...GlobalMaterialLocalizations.delegates,
    ],
    home: home,
  );
  return emoji == null ? app : EmojiScope(store: emoji, child: app);
}

Future<void> _openComposer(WidgetTester tester, ActionComposer composer,
    {EmojiCatalogStore? emoji, ValueSetter<bool?>? onClosed}) async {
  await tester.pumpWidget(
    _composerHarness(
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async {
              final result = await Navigator.of(context).push<bool>(
                MaterialPageRoute(builder: (_) => composer),
              );
              onClosed?.call(result);
            },
            child: const Text('Open'),
          ),
        ),
      ),
      emoji: emoji,
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

Map<String, dynamic> _docPost(
  String id, {
  String text = 'hello',
  Map<String, dynamic>? retweet,
  bool? pinned,
  int? pinnedObservedAt,
  int? visibilityType,
  String? visibilityLabel,
  bool? canRepost,
  int? visibilityObservedAt,
}) =>
    {
      'id': id,
      'author': 'Author $id',
      'text': text,
      'images': <Object?>[],
      'videos': <Object?>[],
      if (retweet != null) 'retweet': retweet,
      if (pinned != null) 'pinned': pinned,
      if (pinnedObservedAt != null) 'pinnedObservedAt': pinnedObservedAt,
      if (visibilityType != null) 'visibilityType': visibilityType,
      if (visibilityLabel != null) 'visibilityLabel': visibilityLabel,
      if (canRepost != null) 'canRepost': canRepost,
      if (visibilityObservedAt != null)
        'visibilityObservedAt': visibilityObservedAt,
    };

void main() {
  group('follow_group_parsing', () {
    test('isPeopleGroup excludes default virtual feeds but keeps people/custom',
        () {
      const virtualLabels = [
        '最新微博',
        '原创',
        '视频',
        '关注视频',
        '超话社区',
        '超话',
        'V+微博',
        '群微博',
        '热门',
      ];
      for (final label in virtualLabels) {
        expect(
          isPeopleGroup(FollowGroup(
            HomeBoard('desktop-group:10', label, HomeSource.desktopGroup, '10'),
            isDefault: true,
          )),
          isFalse,
          reason: 'default virtual label $label should be excluded',
        );
        expect(
          isPeopleGroup(FollowGroup(
            HomeBoard('desktop-group:10', label, HomeSource.desktopGroup, '10'),
            isDefault: false,
          )),
          isTrue,
          reason: 'non-default custom group named $label should be kept',
        );
      }

      for (final label in ['全部关注', '特别关注', '好友圈', '悄悄关注', '互相关注']) {
        expect(
          isPeopleGroup(FollowGroup(
            HomeBoard('mobile-group:11', label, HomeSource.mobileGroup, '11'),
            isDefault: true,
          )),
          isTrue,
        );
      }
    });

    test('isAllFollowingGroup matches 10001 prefix or known all-following labels',
        () {
      expect(
        isAllFollowingGroup(const FollowGroup(
          HomeBoard(
              'desktop-group:10001999', 'Custom', HomeSource.desktopGroup, '10001999'),
          isDefault: false,
        )),
        isTrue,
      );
      expect(
        isAllFollowingGroup(const FollowGroup(
          HomeBoard('mobile-group:200', '全部关注', HomeSource.mobileGroup, '200'),
          isDefault: true,
        )),
        isTrue,
      );
      expect(
        isAllFollowingGroup(const FollowGroup(
          HomeBoard('mobile-group:201', '关注', HomeSource.mobileGroup, '201'),
          isDefault: true,
        )),
        isTrue,
      );
      expect(
        isAllFollowingGroup(const FollowGroup(
          HomeBoard('desktop-group:211', '互相关注', HomeSource.desktopGroup, '211'),
          isDefault: true,
        )),
        isFalse,
      );
    });

    test('cachedFollowGroup handles mobile/desktop and rejects malformed rows',
        () {
      final mobile = cachedFollowGroup({
        'gid': '20123_abc-1',
        'name': ' 摄影 ',
        'desktop': false,
        'default': false,
      });
      expect(mobile, isNotNull);
      expect(mobile!.board.key, 'mobile-group:20123_abc-1');
      expect(mobile.board.source, HomeSource.mobileGroup);
      expect(mobile.board.target, '20123_abc-1');
      expect(mobile.board.label, ' 摄影 ');
      expect(mobile.isDefault, isFalse);
      expect(mobile.memberId, isNull);

      final maxGid = '1${'a' * 119}';
      final desktop = cachedFollowGroup({
        'gid': maxGid,
        'name': '互相关注',
        'desktop': true,
        'default': true,
        'memberId': '30123',
      });
      expect(desktop, isNotNull);
      expect(desktop!.board.key, 'desktop-group:$maxGid');
      expect(desktop.board.source, HomeSource.desktopGroup);
      expect(desktop.isDefault, isTrue);
      expect(desktop.memberId, '30123');

      for (final invalid in [
        null,
        [],
        'not-a-map',
        <String, dynamic>{},
        {'gid': 123, 'name': '数字ID'},
        {'gid': '', 'name': '空ID'},
        {'gid': 'abc', 'name': '非数字开头'},
        {'gid': 'more', 'name': '更多'},
        {'gid': '12/34', 'name': '斜杠'},
        {'gid': '1' * 121, 'name': '超长ID'},
        {'gid': '123', 'name': '   \t '},
        {'gid': '123', 'name': 42},
        {'gid': '123', 'name': '好组', 'memberId': ''},
        {'gid': '123', 'name': '好组', 'memberId': 30123},
        {'gid': '123', 'name': '好组', 'memberId': 'bad/member'},
      ]) {
        expect(cachedFollowGroup(invalid), isNull,
            reason: 'Expected null for $invalid');
      }
    });

    test('isValidEditableGroupId & parseEditableGroup validate IDs and fields',
        () {
      expect(isValidEditableGroupId('1'), isTrue);
      expect(isValidEditableGroupId('301_a-Z'), isTrue);
      expect(isValidEditableGroupId('0'), isFalse);
      expect(isValidEditableGroupId('more'), isFalse);
      expect(isValidEditableGroupId(''), isFalse);
      expect(isValidEditableGroupId('abc'), isFalse);
      expect(isValidEditableGroupId(' 301'), isFalse);
      expect(isValidEditableGroupId('12/34'), isFalse);
      expect(isValidEditableGroupId('1' * 121), isFalse);

      final systemGroup = parseEditableGroup({
        'list_id': ' 100 ',
        'title': '<b>全部关注</b>',
        'mode': 'SYSTEM',
        'count': '15',
        'exist': '1',
      });
      expect(systemGroup, isNotNull);
      expect(systemGroup!.listId, '100');
      expect(systemGroup.name, '全部关注');
      expect(systemGroup.isSystem, isTrue);
      expect(systemGroup.isEditable, isFalse);
      expect(systemGroup.isPublic, isFalse);
      expect(systemGroup.memberCount, 15);
      expect(systemGroup.memberExists, isTrue);

      final flagOpenGroup = parseEditableGroup({
        'gid': 302,
        'name': '旅行',
        'mode': 'private',
        'isOpen': 1,
        'member_count': 4,
        'exist': 0,
      });
      expect(flagOpenGroup, isNotNull);
      expect(flagOpenGroup!.listId, '302');
      expect(flagOpenGroup.isSystem, isFalse);
      expect(flagOpenGroup.isEditable, isTrue);
      expect(flagOpenGroup.isPublic, isTrue);
      expect(flagOpenGroup.memberCount, 4);
      expect(flagOpenGroup.memberExists, isFalse);

      final publicModeGroup = parseEditableGroup({
        'id': 303,
        'name': '设计',
        'mode': 'PUBLIC',
      });
      expect(publicModeGroup?.isPublic, isTrue);

      for (final invalid in [
        null,
        <String, dynamic>{},
        {'idstr': '0', 'name': '系统'},
        {'idstr': 'more', 'name': '更多'},
        {'idstr': 'abc', 'name': '非法ID'},
        {'idstr': '304', 'name': '<b>  </b>'},
        {'idstr': '305'},
      ]) {
        expect(parseEditableGroup(invalid), isNull);
      }
    });

    test('parseMembersPage handles valid, malformed, empty, and cursor edges',
        () {
      expect(
        () => parseMembersPage({'ok': 1, 'data': {}}, 1, '301'),
        throwsFormatException,
      );
      expect(
        () => parseMembersPage({
          'data': {
            'users': [
              null,
              {'idstr': '0', 'screen_name': '零'},
              {'idstr': '012', 'screen_name': '前导零'},
              {'idstr': '', 'id': '0', 'screen_name': '空idstr与无效id'},
              {'idstr': '   ', 'screen_name': '空白idstr无id'},
              {'idstr': '456', 'screen_name': '   '},
              {'idstr': '789', 'screen_name': '<script>x</script>'},
            ],
          },
        }, 1, '301'),
        throwsFormatException,
      );

      final empty = parseMembersPage(
        {
          'users': <Object?>[],
          'next_cursor': 99,
          'total_number': 50,
        },
        1,
        '301',
      );
      expect(empty.members, isEmpty);
      expect(empty.hasMore, isFalse);
      expect(empty.listId, '301');

      final partial = parseMembersPage(
        {
          'users': [
            {'idstr': 'bad', 'screen_name': '坏'},
            {
              'id': 901,
              'screen_name': '<b>小王</b>',
              'avatar_hd': 'https://wx1.sinaimg.cn/',
              'avatar_large': '//wx2.sinaimg.cn/large/a.jpg',
              'description': '简介<br>第二行',
              'verified': true,
              'verified_type': 0,
            },
            {
              'idstr': '902',
              'screen_name': '小李',
              'profile_image_url': 'http://wx3.sinaimg.cn/orj360/b.jpg',
            },
          ],
          'total_number': 4,
        },
        1,
        '301',
      );
      expect(partial.members, hasLength(2));
      expect(partial.members[0].uid, '901');
      expect(partial.members[0].name, '小王');
      expect(partial.members[0].avatar, 'https://wx2.sinaimg.cn/large/a.jpg');
      expect(partial.members[0].bio, '简介\n第二行');
      expect(partial.members[0].identity.verification, Verification.personal);
      expect(partial.members[1].avatar, 'https://wx3.sinaimg.cn/orj360/b.jpg');
      expect(partial.hasMore, isTrue);

      final finishedByTotal = parseMembersPage(
        {
          'data': {
            'users': [
              {'idstr': '901', 'screen_name': '小王'},
              {'idstr': '902', 'screen_name': '小李'},
            ],
            'total_number': 4,
          },
        },
        2,
        '301',
      );
      expect(finishedByTotal.hasMore, isFalse);

      final finishedByCursor = parseMembersPage(
        {
          'data': {
            'users': [
              {'idstr': '901', 'screen_name': '小王'},
            ],
            'next_cursor': '0',
          },
        },
        1,
        '301',
      );
      expect(finishedByCursor.hasMore, isFalse);

      final idstrFallback = parseMembersPage(
        {
          'users': [
            {'idstr': '', 'id': 123, 'screen_name': '空idstr'},
            {'idstr': '  \t ', 'id': '456', 'screen_name': '空白idstr'},
          ],
        },
        1,
        '301',
      );
      expect(idstrFallback.members.map((m) => (m.uid, m.name)), [
        ('123', '空idstr'),
        ('456', '空白idstr'),
      ]);
    });

    test('sanitizeServerMessage & requireGroupWriteSuccess enforce limits/urls',
        () {
      expect(sanitizeServerMessage(null), isNull);
      expect(sanitizeServerMessage(123), isNull);
      expect(sanitizeServerMessage('   '), isNull);
      expect(sanitizeServerMessage('a' * 80), 'a' * 80);
      expect(sanitizeServerMessage('a' * 81), isNull);
      expect(sanitizeServerMessage('请访问 http://example.com'), isNull);
      expect(sanitizeServerMessage('请访问 https://example.com'), isNull);
      expect(sanitizeServerMessage('<b>已达上限</b>'), '已达上限');

      requireGroupWriteSuccess({'ok': 1});
      requireGroupWriteSuccess({'ok': true, 'data': {'result': '1'}},
          requireDataResult: true);

      expect(
        () => requireGroupWriteSuccess(
          {'ok': 1, 'data': {'result': 0}, 'msg': '无法添加成员'},
          requireDataResult: true,
        ),
        throwsA(isA<FeedException>()
            .having((e) => e.displayMessage, 'displayMessage', '无法添加成员')),
      );
      expect(
        () => requireGroupWriteSuccess(
          {'ok': 1, 'data': {}},
          requireDataResult: true,
        ),
        throwsA(isA<FeedException>().having((e) => e.displayMessage,
            'displayMessage', Copy.followGroupsActionFailed)),
      );
      expect(
        () => requireGroupWriteSuccess({
          'ok': -100,
          'msg': 'should not override session expiration',
        }),
        throwsA(isA<FeedException>()
            .having((e) => e.needsSession, 'needsSession', isTrue)),
      );
      expect(
        () => requireGroupWriteSuccess({
          'ok': 0,
          'url': 'https://passport.weibo.com',
          'msg': '忽略提示',
        }),
        throwsA(isA<FeedException>()
            .having((e) => e.needsSession, 'needsSession', isTrue)),
      );
      expect(
        () => requireGroupWriteSuccess({
          'ok': 0,
          'errno': 100005,
          'message': 'https://rate.limit.invalid',
        }),
        throwsA(isA<FeedException>()
            .having((e) => e.rateLimited, 'rateLimited', isTrue)),
      );
    });

    test('HomeBoardsApi custom board discovery filters reserved and invalid',
        () async {
      var calls = 0;
      final api = HomeBoardsApi((uri) async {
        calls++;
        if (uri.path == '/api/config/list') {
          return {
            'ok': 1,
            'data': {
              'groups': [
                {'gid': '1', 'name': '全部关注'},
                {'gid': '2', 'name': '互相关注'},
                {'gid': '3', 'name': '热点'}, // reserved in homeBoards
                {'gid': 'bad/id', 'name': '非法ID'},
                {'gid': '4', 'name': '   '},
                {'gid': '501', 'name': '摄影', 'idstr': '601'},
              ],
            },
          };
        }
        if (uri.path == '/ajax/statuses/config') {
          return {'ok': 1, 'data': '123'};
        }
        if (uri.path == '/ajax/feed/allGroups') {
          return {
            'ok': 1,
            'data': {
              'groups': [
                {
                  'title': '默认分组',
                  'group': [
                    {'gid': '211', 'title': '互相关注'},
                  ],
                },
                {
                  'title': '我的分组',
                  'group': [
                    {'gid': '212', 'title': '推荐'}, // reserved in homeBoards
                    {'gid': 'abc', 'title': '坏ID'},
                    {'gid': '213', 'title': '极客', 'idstr': '313'},
                  ],
                },
                {
                  'title': '我的频道',
                  'group': [
                    {'gid': '999', 'title': '科技频道'},
                  ],
                },
              ],
            },
          };
        }
        return {'ok': 0};
      });

      expect(await api.discoverMobile(signedIn: false), isEmpty);
      expect(calls, 0);

      final mobileCustom = await api.discoverMobile(signedIn: true);
      expect(mobileCustom.map((b) => (b.key, b.label, b.target)),
          [('mobile-group:501', '摄影', '501')]);
      expect(isPersistableHomeBoardKey(mobileCustom.single.key), isTrue);

      expect(await api.discoverDesktop('456'), isEmpty);

      final desktopCustom = await api.discoverDesktop('123');
      expect(desktopCustom.map((b) => (b.key, b.label, b.target)),
          [('desktop-group:213', '极客', '213')]);
      expect(isPersistableHomeBoardKey(desktopCustom.single.key), isTrue);
      expect(isPersistableHomeBoardKey('desktop-group:bad'), isFalse);
    });
  });

  group('profile_section_parsing', () {
    test('parseIpLocation strips _ipLocationPrefix variants and cleans HTML',
        () {
      expect(parseIpLocation({'ip_location': 'IP属地：北京'}), '北京');
      expect(parseIpLocation({'ip_location': 'IP属地:上海'}), '上海');
      expect(parseIpLocation({'ip_location': 'IP 属地 : 广东 '}), '广东');
      expect(parseIpLocation({'ip_location': 'IP属地 浙江'}), '浙江');
      expect(parseIpLocation({'ip_location': 'IP属地四川'}), '四川');
      expect(
          parseIpLocation({'ip_location': '<span>IP属地：&nbsp;湖北</span>'}), '湖北');
      expect(parseIpLocation({'ip_location': '<b>IP属地：</b>江苏'}), '江苏');
      expect(parseIpLocation({'ip_location': '  IP属地：重庆  '}), '重庆');
      expect(parseIpLocation({'region_name': 'IP属地：福建'}), '福建');
      expect(
        parseIpLocation({'ip_location': '', 'region_name': 'IP属地：云南'}),
        '云南',
      );
      expect(
        parseIpLocation({'ip_location': '  \t ', 'region_name': '湖北'}),
        '湖北',
      );
      expect(
        parseIpLocation({'ip_location': 'IP属地：', 'region_name': '云南'}),
        '',
      );
      expect(parseIpLocation({'ip_location': '台湾'}), '台湾');
      expect(parseIpLocation({'ip_location': 'ip属地：北京'}), 'ip属地：北京');
      expect(parseIpLocation({'ip_location': '来自 北京'}), '来自 北京');
      expect(parseIpLocation({'ip_location': null, 'region_name': null}), '');
      expect(parseIpLocation({}), '');
    });

    test('canonicalProfileSection & canonicalProfileFilter normalize aliases',
        () {
      for (final key in [
        'video',
        'weibo_video',
        'krvideo',
        'newVideo',
        'VIDEO_123',
        '231567999',
        '231522888',
      ]) {
        expect(canonicalProfileSection(key), 'newVideo');
      }
      expect(canonicalProfileSection('custom', label: '<span>视频</span>'),
          'newVideo');
      expect(canonicalProfileSection('custom', label: ' Video '), 'newVideo');
      expect(
        canonicalProfileSection('custom',
            label: '小视频', desktopVideoLabel: '小视频'),
        'newVideo',
      );
      expect(
        canonicalProfileSection('custom', label: '', desktopVideoLabel: ''),
        'custom',
      );
      expect(canonicalProfileSection(' profile '), 'home');
      expect(canonicalProfileSection('SELECT'), 'home');
      expect(canonicalProfileSection('Weibo'), 'feed');
      expect(canonicalProfileSection('super_topic'), 'superTopic');
      expect(canonicalProfileSection('CHAOHUA'), 'superTopic');
      expect(canonicalProfileSection('Album'), 'Album');

      expect(canonicalProfileFilter('newVideo', null), isNull);
      expect(canonicalProfileFilter('newVideo', 'video_old:filter:123'),
          'newVideo:filter:123');
      expect(canonicalProfileFilter('newVideo', 'plain'), 'plain');
      expect(canonicalProfileFilter('album', 'album:filter:123'),
          'album:filter:123');
    });

    test('parseMobileProfileSections filters invalid tabs and dedupes filters',
        () {
      expect(parseMobileProfileSections(null), isEmpty);
      expect(parseMobileProfileSections('invalid'), isEmpty);

      final sections = parseMobileProfileSections([
        null,
        {
          'tabKey': 'hidden',
          'title': '隐藏',
          'containerid': '100',
          'hidden': '1',
        },
        {
          'tabKey': 'bad_container',
          'title': '坏容器',
          'containerid': '100?a=1',
        },
        {
          'tabKey': 'too_long',
          'title': '超长',
          'containerid': 'a' * 301,
        },
        {
          'tabKey': 'blank_title',
          'title': '<b></b>',
          'containerid': '101',
        },
        {
          'tab_type': 'weibo',
          'title': '<span>微博</span>',
          'containerid': '10760312',
        },
        {
          'tabKey': 'weibo',
          'title': '重复微博',
          'containerid': '10760399',
        },
        {
          'tabKey': 'tab_x',
          'tab_type': 'video_feed',
          'title': '视频',
          'containerid': '23156712',
          'filter_group': [
            {'title': '', 'containerid': 'f0'},
            {'title': 'Bad', 'containerid': 'f/bad'},
            {'name': '全部视频', 'containerid': 'f1'},
            {'title': '重复筛选', 'containerid': 'f1'},
            {'title': '<b>合集</b>', 'containerid': 'f2'},
          ],
        },
        {
          'tab_type': 'cardlist',
          'title': '专栏',
          'containerid': '23094012',
        },
      ]);

      expect(sections.map((s) => (s.id, s.label, s.container)), [
        ('feed', '微博', '10760312'),
        ('newVideo', '视频', '23156712'),
        ('23094012', '专栏', '23094012'),
      ]);
      expect(
        sections[1].filters.map((f) => (f.id, f.label, f.container)),
        [
          ('newVideo:filter:f1', '全部视频', 'f1'),
          ('newVideo:filter:f2', '合集', 'f2'),
        ],
      );
    });

    test('mergeProfileSections preserves filters, fallback, and label matching',
        () {
      final merged = mergeProfileSections(
        const [
          ProfileSection(
            id: 'custom_vid',
            label: '视频频道',
            container: '23156712',
            filters: [
              ProfileSection(
                id: 'custom_vid:filter:f1',
                label: '全部',
                container: 'f1',
              ),
            ],
          ),
          ProfileSection(
            id: 'album',
            label: '相册',
            container: '10780312',
            filters: [
              ProfileSection(
                id: 'album:filter:a1',
                label: '移动端头像',
                container: 'a1',
              ),
            ],
          ),
          ProfileSection(
            id: 'mobile_only',
            label: '专属栏',
            container: '888',
          ),
        ],
        const [
          ProfileSection(
            id: 'newVideo',
            label: '视频频道',
            desktopName: 'newVideo',
            filters: [
              ProfileSection(
                id: 'video:filter:f1',
                label: '桌面全部',
                desktopName: 'all',
              ),
            ],
          ),
          ProfileSection(
            id: 'album',
            label: '相册',
            desktopName: 'album',
          ),
          ProfileSection(
            id: 'futureDesktop',
            label: '未来栏',
            desktopName: 'futureDesktop',
          ),
        ],
      );

      expect(merged.map((s) => s.id),
          ['newVideo', 'album', 'futureDesktop', 'mobile_only']);
      expect(merged[0].container, '23156712');
      expect(merged[0].fallbackContainer, isNull);
      expect(merged[0].filters.single.id, 'newVideo:filter:f1');
      expect(merged[0].filters.single.label, '全部');

      expect(merged[1].container, isNull);
      expect(merged[1].fallbackContainer, '10780312');
      expect(merged[1].filters.single.id, 'album:filter:a1');

      expect(merged[2].isSupported, isFalse);
      expect(merged[3].container, '888');
    });

    test('ProfileSectionsApi handles empty and edge cards safely', () async {
      final apiEmpty = ProfileSectionsApi(
        getJson: (_) async => {
          'ok': 1,
          'data': {
            'cards': [
              null,
              <String, dynamic>{},
              {'card_type': 11, 'card_group': <Object?>[]},
              {'card_type': 9, 'mblog': <String, dynamic>{}},
              {
                'card_type': 8,
                'title': '坏链接',
                'scheme': 'javascript:alert(1)',
              },
              {
                'card_type': 8,
                'title': '无效app路由',
                'scheme': 'sinaweibo://userinfo?uid=12',
              },
              {
                'card_type': 8,
                'title': '空容器路由',
                'scheme': 'sinaweibo://cardlist',
              },
            ],
          },
        },
      );

      final emptyPage = await apiEmpty.fetch(
        '12',
        const ProfileSection(id: 'custom', label: '空', container: 'c1'),
      );
      expect(emptyPage.posts, isEmpty);
      expect(emptyPage.images, isEmpty);
      expect(emptyPage.links, isEmpty);
      expect(emptyPage.next, isNull);

      final apiMixed = ProfileSectionsApi(
        getJson: (_) async => {
          'ok': 1,
          'data': {
            'cards': [
              {
                'card_type': 8,
                'title': '容器卡片',
                'containerid': 'sub_c2',
                'pic': 'https://wx1.sinaimg.cn/large/cover.jpg',
              },
              {
                'card_type': 47,
                'pic_middle': 'https://wx1.sinaimg.cn/bmiddle/p.jpg',
                'pic_big': 'https://wx1.sinaimg.cn/large/p.jpg',
                'pic_id': '0',
              },
            ],
          },
        },
      );
      final mixedPage = await apiMixed.fetch(
        '12',
        const ProfileSection(id: 'custom', label: '混合', container: 'c2'),
      );
      expect(mixedPage.links.single.url,
          'https://m.weibo.cn/p/index?containerid=sub_c2');
      expect(mixedPage.images.single.fullUrl,
          'https://wx1.sinaimg.cn/large/p.jpg');
      expect(mixedPage.images.single.picId, isNull);
    });
  });

  group('composer_state', () {
    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
    });

    testWidgets(
        'draft state transitions, canSend, hasUnsavedInput, and session invalidation',
        (tester) async {
      final savedDrafts = <OriginalPostDraft>[];
      Completer<void>? saveGate = Completer<void>();
      var sessionValid = true;
      final sessionChanges = ValueNotifier<int>(0);
      addTearDown(sessionChanges.dispose);
      bool? poppedResult;

      await _openComposer(
        tester,
        ActionComposer(
          title: 'Write',
          original: const OriginalPostDraft(text: 'Start'),
          cursorAtStart: true,
          sessionChanges: sessionChanges,
          isCurrent: () => sessionValid,
          onDraftChanged: (draft) {
            savedDrafts.add(draft);
            return saveGate?.future;
          },
          sendOriginal: (_) async {},
        ),
        onClosed: (r) => poppedResult = r,
      );

      final state =
          tester.state<ComposerStateBase>(find.byType(ActionComposer));
      expect(state.maxPhotos, OriginalPostDraft.maxPhotos);
      expect(state.textController.selection,
          const TextSelection.collapsed(offset: 0));
      expect(state.hasUnsavedInput, isFalse);
      expect(state.canSend, isTrue);

      // Whitespace-only input disables sending while save is still pending.
      await tester.enterText(find.byType(TextField), '   \n\t  ');
      await tester.pump();
      expect(state.canSend, isFalse);
      expect(state.savingDraft.value, isTrue);
      expect(state.hasUnsavedInput, isTrue);
      expect(savedDrafts.last.text, '   \n\t  ');

      saveGate.complete();
      await tester.pump();
      expect(state.savingDraft.value, isFalse);
      expect(state.persisted.text, '   \n\t  ');
      expect(state.hasUnsavedInput, isFalse);

      // Async save completion clears hasUnsavedInput once persisted catches up.
      saveGate = Completer<void>();
      await tester.enterText(find.byType(TextField), 'Updated draft');
      await tester.pump();
      expect(state.savingDraft.value, isTrue);
      expect(state.hasUnsavedInput, isTrue);
      saveGate.complete();
      await tester.pump();
      expect(state.savingDraft.value, isFalse);
      expect(state.persisted.text, 'Updated draft');
      expect(state.hasUnsavedInput, isFalse);

      // Session invalidation disables toolbar/sending and skips discard prompt.
      await tester.enterText(find.byType(TextField), 'Unsaved before logout');
      await tester.pump();
      sessionValid = false;
      sessionChanges.value++;
      await tester.pump();
      expect(state.sessionCurrent, isFalse);
      expect(state.toolbarActive, isFalse);
      expect(state.canSend, isFalse);
      state.textChanged('ignored');
      state.draftChanged();
      await state.close();
      await tester.pumpAndSettle();
      expect(find.byType(ActionComposer), findsNothing);
      expect(poppedResult, isNull);
    });

    testWidgets(
        'rapid superseding draft saves and send error mapping preserve state',
        (tester) async {
      final firstFail = Completer<void>();
      final secondOk = Completer<void>();
      var call = 0;

      await _openComposer(
        tester,
        ActionComposer(
          title: 'Write 2',
          original: const OriginalPostDraft(text: ''),
          onDraftChanged: (_) {
            call++;
            return call == 1 ? firstFail.future : secondOk.future;
          },
          sendOriginal: (draft) async {
            if (draft.text == 'fail-feed') {
              throw const FeedException('Custom feed rejection');
            }
            if (draft.text == 'fail-generic') {
              throw StateError('network down');
            }
          },
        ),
      );
      final state =
          tester.state<ComposerStateBase>(find.byType(ActionComposer));
      await tester.enterText(find.byType(TextField), 'v1');
      await tester.enterText(find.byType(TextField), 'v2');
      firstFail.completeError(StateError('stale fail'));
      await tester.pump();
      secondOk.complete();
      await tester.pump();
      expect(state.persisted.text, 'v2');
      expect(state.hasUnsavedInput, isFalse);

      // Failed publish preserves state and maps FeedException vs generic errors.
      await tester.enterText(find.byType(TextField), 'fail-feed');
      await tester.pump();
      await tester.tap(find.byKey(const Key('composer-send')));
      await tester.pump();
      expect(state.composerError, 'Custom feed rejection');
      expect(state.sending, isFalse);

      await tester.enterText(find.byType(TextField), 'fail-generic');
      await tester.pump();
      await tester.tap(find.byKey(const Key('composer-send')));
      await tester.pump();
      expect(
          state.composerError, Copy.sendingFailedCheckTheResultBeforeTrying);
      expect(state.sending, isFalse);
    });

    testWidgets(
        'pickDraft handles resume, no-op reselect, non-post handoff, and save/discard',
        (tester) async {
      final tempDir = Directory.systemTemp.createTempSync('composer-drafts-');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      _mockChannel(
          'plugins.flutter.io/path_provider', (_) async => tempDir.path);

      final box = DraftsBoxStore(const FlutterSecureStorage());
      addTearDown(box.dispose);
      final post1 = await box.save(
        '7',
        kind: DraftKind.post,
        content: const OriginalPostDraft(
          text: 'Draft 1',
          visibility: PostVisibility.followers,
        ),
      );
      final post2 = await box.save(
        '7',
        kind: DraftKind.post,
        content: const OriginalPostDraft(
          text: 'Draft 2',
          visibility: PostVisibility.onlyMe,
        ),
      );
      final commentDraft = await box.save(
        '7',
        kind: DraftKind.comment,
        content: const OriginalPostDraft(text: 'Comment draft'),
        target: const DraftTarget(postId: '999'),
      );

      DraftEntry? pickedInteraction;
      await _openComposer(
        tester,
        ActionComposer(
          title: 'Compose',
          original: post1.content,
          draftsBox: box,
          draftEntry: post1,
          draftOwner: '7',
          onPickInteractionDraft: (entry) => pickedInteraction = entry,
          sendOriginal: (_) async {},
        ),
      );

      final state =
          tester.state<ComposerStateBase>(find.byType(ActionComposer));
      expect(state.textController.text, 'Draft 1');
      expect(state.postVisibility, PostVisibility.followers);

      // Re-selecting current draft leaves text unchanged.
      await tester.enterText(find.byType(TextField), 'Edited Draft 1');
      await tester.pump();
      await tester.tap(find.byTooltip('Drafts'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Draft 1'));
      await tester.pumpAndSettle();
      expect(state.textController.text, 'Edited Draft 1');

      // Switching to another post draft prompts save/discard; keep editing aborts.
      await tester.tap(find.byTooltip('Drafts'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Draft 2'));
      await tester.pumpAndSettle();
      expect(find.text('Save this draft?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(state.textController.text, 'Edited Draft 1');

      // Switching with discard resumes Draft 2 and updates visibility & selection.
      await tester.tap(find.byTooltip('Drafts'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Draft 2'));
      await tester.pumpAndSettle();
      await tester.tap(find.text("Don't save"));
      await tester.pumpAndSettle();
      expect(state.textController.text, post2.content.text);
      expect(state.persisted.text, post2.content.text);
      expect(state.textController.selection,
          TextSelection.collapsed(offset: post2.content.text.length));
      expect(state.postVisibility, post2.content.visibility);
      expect(state.hasUnsavedInput, isFalse);

      // Selecting non-post draft triggers onPickInteractionDraft.
      await tester.tap(find.byTooltip('Drafts'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Comment draft'));
      await tester.pumpAndSettle();
      expect(pickedInteraction?.id, commentDraft.id);

      // Clearing content disables "Save draft" in close action sheet.
      await tester.enterText(find.byType(TextField), '   ');
      await tester.pump();
      await tester.tap(find.byTooltip('Close'));
      await tester.pumpAndSettle();
      expect(find.text('Save this draft?'), findsOneWidget);
      await tester.tap(find.text('Save draft'));
      await tester.pumpAndSettle();
      // Sheet stays open because content.hasContent is false.
      expect(find.text('Save this draft?'), findsOneWidget);
      await tester.tap(find.text("Don't save"));
      await tester.pumpAndSettle();
      expect(find.byType(ActionComposer), findsNothing);
    });

    testWidgets(
        'photo validation rejects empty/unsupported/oversize files and caps maxPhotos',
        (tester) async {
      final dir = Directory.systemTemp.createTempSync('composer-photos-');
      addTearDown(() => dir.deleteSync(recursive: true));

      final emptyFile = File('${dir.path}/empty.jpg')..writeAsBytesSync([]);
      final badFormat = File('${dir.path}/text.png')
        ..writeAsStringSync('not-an-image');
      final badRiff = File('${dir.path}/avi.webp')
        ..writeAsBytesSync([...'RIFF'.codeUnits, 0, 0, 0, 0, ...'AVI '.codeUnits]);
      final validGif = File('${dir.path}/ok.gif')
        ..writeAsBytesSync(base64Decode(_minimalGifBase64));
      final validPng = File('${dir.path}/ok.png')
        ..writeAsBytesSync(_minimalPngBytes());
      final validWebp = File('${dir.path}/ok.webp')
        ..writeAsBytesSync(_minimalWebpBytes());
      final validBmp = File('${dir.path}/ok.bmp')
        ..writeAsBytesSync(_minimalBmpBytes());

      List<String> pickedPaths = [
        emptyFile.path,
        badFormat.path,
        badRiff.path,
        validGif.path,
        validPng.path,
        validWebp.path,
        validBmp.path,
      ];
      var pickerCalls = 0;
      _mockChannel('plugins.flutter.io/image_picker', (call) async {
        pickerCalls++;
        return switch (call.method) {
          'pickMultiImage' => pickedPaths,
          'pickImage' => pickedPaths.firstOrNull,
          _ => throw StateError('Unexpected picker method: ${call.method}'),
        };
      });

      var allowPhotoAccess = false;
      final emoji = EmojiCatalogStore(supportDirectory: () async => dir);
      addTearDown(emoji.dispose);

      await _openComposer(
        tester,
        ActionComposer(
          title: 'Post',
          original: const OriginalPostDraft(),
          checkPhotoAccess: () async {
            if (!allowPhotoAccess) {
              throw const FeedException(Copy.composerPhotoMembersOnly);
            }
          },
          sendOriginal: (_) async {},
        ),
        emoji: emoji,
      );

      final state =
          tester.state<ComposerStateBase>(find.byType(ActionComposer));

      // Denied photo access reports error cleanly.
      await tester.tap(find.byTooltip('Add photos'));
      await tester.pump();
      expect(state.composerError, Copy.composerPhotoMembersOnly);
      expect(state.picking, isFalse);

      // Multi-pick stages valid formats while setting composerError for invalid ones.
      allowPhotoAccess = true;
      await tester.tap(find.byTooltip('Add photos'));
      for (var i = 0; i < 200 && state.picking; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump();
      }
      expect(state.picking, isFalse);
      expect(state.photos, hasLength(4));
      expect(state.composerError, Copy.composerUnsupportedPhoto);
      for (var i = 0; i < 200 && state.photosTotalBytes == null; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump();
      }
      expect(
        state.photosTotalBytes,
        validGif.lengthSync() +
            validPng.lengthSync() +
            validWebp.lengthSync() +
            validBmp.lengthSync(),
      );

      // Removing photos keeps originalPhotos until the last photo is removed.
      state.originalPhotos = true;
      await tester.pump();
      await tester.tap(find.byTooltip('Remove photo').first);
      await tester.pump();
      expect(state.photos, hasLength(3));
      expect(state.originalPhotos, isTrue);
      while (state.photos.isNotEmpty) {
        await tester.tap(find.byTooltip('Remove photo').first);
        await tester.pump();
      }
      expect(state.originalPhotos, isFalse);

      // Missing photo file during refreshPhotoBytes yields null without throwing.
      state.photos.add(File('${dir.path}/missing.png'));
      await tester.runAsync(() => state.refreshPhotoBytes());
      expect(state.photosTotalBytes, isNull);
      state.photos.clear();

      // Toggle emoji vs keyboard focus hides emoji panel.
      await tester.tap(find.byTooltip('Weibo emoji'));
      await tester.pump();
      expect(state.showEmoji, isTrue);
      await tester.tap(find.byTooltip('Show keyboard'));
      await tester.pump();
      expect(state.showEmoji, isFalse);

      // Interaction composer (original == null) enforces maxPhotos == 1.
      await _openComposer(
        tester,
        ActionComposer(
          title: 'Reply',
          interaction: true,
          sendWithPhoto: (_, __) async {},
        ),
      );
      final replyState =
          tester.state<ComposerStateBase>(find.byType(ActionComposer));
      expect(replyState.maxPhotos, 1);
      pickedPaths = [validGif.path, validPng.path];
      await tester.tap(find.byTooltip('Add photos'));
      for (var i = 0; i < 200 && replyState.picking; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 5)));
        await tester.pump();
      }
      expect(replyState.photos, hasLength(1));
      final callsBefore = pickerCalls;
      await replyState.pickPhotos();
      expect(pickerCalls, callsBefore);
      final addButton = tester.widget<IconButton>(find.ancestor(
          of: find.byIcon(Icons.add_photo_alternate_outlined),
          matching: find.byType(IconButton)));
      expect(addButton.onPressed, isNull);
    });

    testWidgets(
        'character count counts grapheme clusters, blocks >2000 on send & entity insert',
        (tester) async {
      final sent = <OriginalPostDraft>[];
      await _openComposer(
        tester,
        ActionComposer(
          title: 'Count',
          original: const OriginalPostDraft(),
          sendOriginal: (draft) async => sent.add(draft),
        ),
      );

      final state =
          tester.state<ComposerStateBase>(find.byType(ActionComposer));
      final field = find.byType(TextField);

      // Complex ZWJ family emoji counts as 1 grapheme cluster despite 11 UTF-16 units.
      const zwj = '\u{1F468}\u200D\u{1F469}\u200D\u{1F467}\u200D\u{1F466}';
      expect(zwj.length, 11);
      expect(zwj.characters.length, 1);

      // Exactly 2000 grapheme clusters (including surrogate pairs) is allowed.
      final atLimit = '${'👋' * 1999}$zwj';
      await tester.enterText(field, atLimit);
      await tester.pump();
      expect(find.text('2000/2000'), findsOneWidget);

      // Entity insertion that would push >2000 characters is rejected cleanly.
      await tester.tap(find.byTooltip('@'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'alice');
      await tester.pump();
      await tester.tap(find.text('Insert @alice'));
      await tester.pumpAndSettle();
      expect(find.text('Up to 2000 characters'), findsOneWidget);
      expect(state.textController.text, atLimit);
      await tester.pump(const Duration(seconds: 5));

      // 2001 characters (even with trailing space) is blocked on send.
      await tester.enterText(field, '$atLimit ');
      await tester.pump();
      expect(find.text('2001/2000'), findsOneWidget);
      await tester.tap(find.byKey(const Key('composer-send')));
      await tester.pump();
      expect(sent, isEmpty);
      expect(find.text('Up to 2000 characters'), findsOneWidget);

      // Dropping back to 2000 succeeds.
      await tester.enterText(field, atLimit);
      await tester.pump();
      await tester.tap(find.byKey(const Key('composer-send')));
      await tester.pumpAndSettle();
      expect(sent, hasLength(1));
      expect(sent.single.text, atLimit);

      // Verify ComposerEntity name sanitization rules.
      expect(ComposerEntity.mention.name('  @alice '), 'alice');
      expect(ComposerEntity.mention.name('a b'), isNull);
      expect(ComposerEntity.mention.name('a#b'), isNull);
      expect(ComposerEntity.mention.name('@@alice'), isNull);
      expect(ComposerEntity.topic.name(' ##日常## '), '日常');
      expect(ComposerEntity.topic.name('a#b'), isNull);
      expect(ComposerEntity.topic.name('a\nb'), isNull);
      expect(ComposerEntity.topic.name('###'), isNull);
    });

    test('OriginalPostDraftStore.inspectUploadPhoto validates magic bytes & size',
        () async {
      final dir = await Directory.systemTemp.createTemp('draft-inspect-');
      addTearDown(() => dir.delete(recursive: true));

      final empty = await File('${dir.path}/empty.jpg').writeAsBytes(const []);
      await expectLater(
        OriginalPostDraftStore.inspectUploadPhoto(empty),
        throwsA(isA<FeedException>()
            .having((e) => e.displayMessage, 'msg', Copy.composerPhotoTooLarge)),
      );

      final shortInvalid =
          await File('${dir.path}/short.bin').writeAsBytes(const [0x01, 0x02]);
      await expectLater(
        OriginalPostDraftStore.inspectUploadPhoto(shortInvalid),
        throwsA(isA<FeedException>().having(
            (e) => e.displayMessage, 'msg', Copy.composerUnsupportedPhoto)),
      );

      final bmp = await File('${dir.path}/valid.bmp')
          .writeAsBytes(_minimalBmpBytes());
      final inspected = await OriginalPostDraftStore.inspectUploadPhoto(bmp);
      expect(inspected.format, 'bmp');
      expect(inspected.size, _minimalBmpBytes().length);
      expect(inspected.still, isNull);

      final oversizePng = await File('${dir.path}/oversize.png')
          .writeAsBytes([
        ..._minimalPngBytes(),
        ...List<int>.filled(
          OriginalPostDraft.maxPhotoBytes - _minimalPngBytes().length,
          0,
        ),
      ]);
      await expectLater(
        OriginalPostDraftStore.inspectUploadPhoto(oversizePng),
        throwsA(isA<FeedException>()
            .having((e) => e.displayMessage, 'msg', Copy.composerPhotoTooLarge)),
      );
    });
  });

  group('document_codec', () {
    test('utf8ByteLength handles surrogate pairs and control/quote escaping',
        () {
      final samples = <String>[
        '',
        '/',
        '\u007f',
        'A中\u{1F44B}\u{10FFFF}Z',
        '\u{1F600}\u{1F601}\u{1F602}',
        '\ud800',
        '\udfff',
        '\ud800a',
        '\udc00\ud800',
        '\ud800\ud800\udc00\udfff',
        '"\\/\b\t\n\f\r',
        '\u0000\u0001\u0007\u000b\u000e\u001b\u001f',
        '\u0080\u07ff\u0800\u2028\u2029\uffff',
      ];
      for (final text in samples) {
        expect(utf8ByteLength(text), utf8.encode(text).length,
            reason: 'raw utf8ByteLength mismatch for ${text.codeUnits}');
        expect(
          utf8ByteLength(text, jsonString: true),
          utf8.encode(jsonEncode(text)).length,
          reason: 'jsonString utf8ByteLength mismatch for ${text.codeUnits}',
        );
      }
      expect(utf8ByteLength('"', jsonString: true), 4);
      expect(utf8ByteLength('\\', jsonString: true), 4);
      expect(utf8ByteLength('/', jsonString: true), 3);
      expect(utf8ByteLength('\u0000', jsonString: true), 8);
      expect(utf8ByteLength('\u{1F600}', jsonString: false), 4);
      expect(utf8ByteLength('\u{1F600}', jsonString: true), 6);
      expect(utf8ByteLength('\ud800', jsonString: false), 3);
      expect(utf8ByteLength('\ud800', jsonString: true), 8);
    });

    test('extractDocumentPosts extracts bottom-up without mutating input', () {
      final original = {
        'posts': [
          _docPost(
            'p1',
            text: 'Parent',
            pinned: true,
            pinnedObservedAt: 100,
            visibilityType: 6,
            visibilityLabel: 'Friends',
            canRepost: false,
            visibilityObservedAt: 200,
            retweet: _docPost('p2', text: 'Child'),
          ),
          _docPost('p1', text: 'Duplicate', pinned: false),
          {'id': 123, 'author': 'NotAPost', 'text': 'x', 'images': [], 'videos': []},
        ],
        'meta': {'__postRef': 99, 'nested': _docPost('p3')},
      };
      final snapshotBefore = jsonEncode(original);

      final extracted = extractDocumentPosts(original, measure: true);
      expect(jsonEncode(original), snapshotBefore);
      expect(extracted.posts.map((p) => p.id), ['p2', 'p1', 'p1', 'p3']);

      final p1First = extracted.posts[1];
      expect(p1First.pin, isTrue);
      expect(p1First.pinObservedAt, 100);
      expect(p1First.row.containsKey('pinned'), isFalse);
      expect(p1First.row.containsKey('pinnedObservedAt'), isFalse);
      expect(p1First.row['retweet'], {
        '__postRef': 'p2',
        'pinned': null,
        'pinnedObservedAt': null,
      });
      expect(p1First.incomingAudience, {
        'visibilityType': 6,
        'visibilityLabel': 'Friends',
        'canRepost': false,
        'visibilityObservedAt': 200,
      });

      expect(references(extracted.body), {'p1', 'p3'});
      expect(references(p1First.row), {'p2'});

      final encoded = jsonEncode(extracted.body);
      expect(
        utf8ByteLength(encoded) + extracted.postDelta,
        utf8.encode(snapshotBefore).length,
      );
    });

    test('prepareDocument maxBytes & prepareBatch handle null and exact boundaries',
        () async {
      final doc = {
        'posts': [_docPost('a', retweet: _docPost('b', text: '中\n"\\'))],
        'flag': true,
        'count': 42,
        'empty': null,
      };
      final exactBytes = utf8.encode(jsonEncode(doc)).length;
      expect(await prepareDocument(doc, maxBytes: exactBytes - 1), isNull);
      final prepared = await prepareDocument(doc, maxBytes: exactBytes);
      expect(prepared, isNotNull);
      expect(prepared!.refs, {'a'});
      expect(prepared.posts, hasLength(2));

      final batch = await prepareBatch({
        'keep': doc,
        'drop': null,
      });
      expect(batch['keep'], isNotNull);
      expect(batch['drop'], isNull);
    });

    test('expandDocument resolves refs, pin precedence, and missing targets', () {
      final expanded = expandDocument((
        jsonEncode({
          'posts': [
            {'__postRef': 'p1', 'pinned': true, 'pinnedObservedAt': 50},
            {'__postRef': 'p1', 'pinned': false, 'pinnedObservedAt': 200},
            {'__postRef': 'missing'},
            {'__postRef': 'badJson'},
          ],
        }),
        [
          {
            'id': 'p1',
            'body': jsonEncode({
              ..._docPost('p1'),
              'verifiedPinned': false,
              'verifiedPinObservedAt': 100,
            }),
          },
          {'id': 'badJson', 'body': '[1,2,3]'},
        ],
      ));

      expect(expanded, isNotNull);
      final posts = expanded!['posts'] as List;
      // First placement: verified (100 >= 50) overrides placement true -> false.
      final first = posts[0] as Map<String, dynamic>;
      expect(first['pinned'], isFalse);
      expect(first['pinnedObservedAt'], 100);
      expect(first.containsKey('verifiedPinned'), isFalse);
      expect(first.containsKey('verifiedPinObservedAt'), isFalse);

      // Second placement: verified (100 < 200) does not override placement false.
      final second = posts[1] as Map<String, dynamic>;
      expect(second['pinned'], isFalse);
      expect(second['pinnedObservedAt'], 200);
      expect(second.containsKey('verifiedPinned'), isFalse);

      // Missing and non-object stored posts resolve to null.
      expect(posts[2], isNull);
      expect(posts[3], isNull);

      expect(expandDocument(('{invalid', const [])), isNull);
      expect(expandDocument(('[]', const [])), isNull);
    });

    test('expandDocument reference depth guard terminates cycles & deep nesting',
        () {
      // Self-referential cycle a -> a terminates cleanly at depth > 24.
      final selfCyclic = expandDocument((
        jsonEncode({
          'post': {'__postRef': 'a'},
        }),
        [
          {
            'id': 'a',
            'body': jsonEncode({
              'id': 'a',
              'retweet': {'__postRef': 'a'},
            }),
          },
        ],
      ));
      expect(selfCyclic, isNotNull);
      var depthCount = 0;
      Map<String, dynamic>? cursor = selfCyclic!['post'] as Map<String, dynamic>?;
      while (cursor != null) {
        depthCount++;
        cursor = cursor['retweet'] as Map<String, dynamic>?;
      }
      expect(depthCount, 11);

      // Mutual 2-node cycle a -> b -> a also terminates cleanly.
      final mutual = expandDocument((
        jsonEncode({
          'post': {'__postRef': 'a'},
        }),
        [
          {
            'id': 'a',
            'body': jsonEncode({
              'id': 'a',
              'retweet': {'__postRef': 'b'},
            }),
          },
          {
            'id': 'b',
            'body': jsonEncode({
              'id': 'b',
              'retweet': {'__postRef': 'a'},
            }),
          },
        ],
      ));
      expect(mutual, isNotNull);
      expect((mutual!['post'] as Map)['retweet']['id'], 'b');

      // Non-reference JSON nested 25 maps deep succeeds (depths 0..24).
      Map<String, dynamic> nestMaps(int count) {
        var node = <String, dynamic>{};
        for (var i = 1; i < count; i++) {
          node = {'child': node};
        }
        return node;
      }

      expect(expandDocument((jsonEncode(nestMaps(25)), const [])), isNotNull);
      // 26 nested maps exceeds depth > 24 and returns null for the document.
      expect(expandDocument((jsonEncode(nestMaps(26)), const [])), isNull);
    });

    test('decodeRow, decodeRowInBackground, and decodeRows handle batches',
        () async {
      expect(decodeRow(null), isNull);
      expect(decodeRow(42), isNull);
      expect(decodeRow(''), isNull);
      expect(decodeRow('{bad'), isNull);
      expect(decodeRow('[1, 2]'), isNull);
      expect(decodeRow('"str"'), isNull);
      expect(decodeRow('true'), isNull);
      expect(decodeRow('null'), isNull);
      expect(decodeRow('{"k":1}'), {'k': 1});

      expect(await decodeRowInBackground(null), isNull);
      expect(await decodeRowInBackground('{"small":true}'), {'small': true});
      final largeJson = jsonEncode({'big': 'x' * largeJsonThreshold});
      expect(await decodeRowInBackground(largeJson),
          {'big': 'x' * largeJsonThreshold});

      expect(await decodeRows(const {}), isEmpty);

      final smallBatch = await decodeRows({
        'ok': '{"id":"1"}',
        'array': '[1,2]',
        'primitive': '123',
        'bad': '{broken',
        'empty': '',
      });
      expect(smallBatch['ok'], {'id': '1'});
      expect(smallBatch['array'], isNull);
      expect(smallBatch['primitive'], isNull);
      expect(smallBatch['bad'], isNull);
      expect(smallBatch['empty'], isNull);

      final largeBatch = await decodeRows({
        for (var i = 0; i < 40; i++)
          'k$i': jsonEncode({'i': i, 'pad': 'y' * 500}),
        'invalid': 'not-json',
      });
      expect(largeBatch, hasLength(41));
      expect(largeBatch['k0']?['i'], 0);
      expect(largeBatch['k39']?['i'], 39);
      expect(largeBatch['invalid'], isNull);
    });
  });
}
