import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/profile/profile_api.dart';
import 'package:flutterweibo/profile/profile_sections.dart';

void main() {
  test(
      'mobile discovery keeps per-user sections and nested filters, ignores hidden items',
      () async {
    final api = ProfileApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'userInfo': {'id': 12, 'screen_name': 'Alice'},
                'tabsInfo': {
                  'tabs': [
                    {
                      'tabKey': 'weibo',
                      'tab_type': 'weibo',
                      'title': '微博',
                      'containerid': '10760312'
                    },
                    {
                      'tabKey': 'album',
                      'title': '相册',
                      'containerid': '10780312',
                      'filter_group': [
                        {'title': '头像专辑', 'containerid': '10780312_avatar'}
                      ]
                    },
                    {
                      'tabKey': 'future',
                      'title': '新栏目',
                      'containerid': '12345'
                    },
                    {
                      'tabKey': 'hidden',
                      'title': '不显示',
                      'containerid': '99',
                      'hidden': 1
                    }
                  ]
                }
              }
            });
    final profile = await api.fetch('12');
    expect(profile.sections.map((s) => s.id), ['feed', 'album', 'future']);
    expect(profile.sections[1].filters.single.label, '头像专辑');
    expect(profile.containerId, '10760312');
  });
  test(
      'desktop tabList supplies order and additional sections without dropping unknown types',
      () async {
    final api = ProfileApi(
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'user': {'id': 12},
                'tabList': [
                  {'name': 'home', 'tabName': '精选'},
                  {'name': 'feed', 'tabName': '微博'},
                  {'name': 'newVideo', 'tabName': '视频'},
                  {'name': 'future', 'tabName': '其他栏目'}
                ]
              }
            });
    final data = await api.fetchDesktop('12');
    expect(
        data.sections.map((s) => s.id), ['home', 'feed', 'newVideo', 'future']);
    expect(data.sections.last.desktopName, 'future');
  });
  test('optional video filters do not delay catalogue discovery', () async {
    final calls = <String>[];
    final api = ProfileApi(getJson: (uri) async {
      calls.add(uri.path);
      if (uri.path == '/ajax/profile/info')
        return {
          'ok': 1,
          'data': {
            'user': {'id': 12},
            'tabList': [
              {'name': 'newVideo', 'tabName': '视频'}
            ]
          }
        };
      return {
        'ok': 1,
        'data': {
          'attitude_visible': 1,
          'playlists': [
            {'id_str': '42', 'name': '合集'},
            {'id_str': '42', 'name': '合集'}
          ]
        }
      };
    });
    final catalogue = await api.fetchDesktop('12');
    expect(calls, ['/ajax/profile/info']);
    expect(catalogue.sections.single.filters, isEmpty);
    final filters = await api.fetchVideoFilters('12');
    expect(
        filters.map((f) => f.desktopName), ['videoLikes', 'videoCollection']);
    expect(filters.last.container, '42');
  });

  test(
      'mergeProfileSections preserves mobile container as fallbackContainer for desktop-backed tabs',
      () {
    final merged = mergeProfileSections(
      const [
        ProfileSection(id: 'home', label: '精选', container: '23028312'),
        ProfileSection(id: 'album', label: '相册', container: '10780312'),
        ProfileSection(id: 'newVideo', label: '视频', container: '23156712'),
        ProfileSection(id: 'unknownTab', label: '动态栏', container: '998877'),
      ],
      const [
        ProfileSection(id: 'home', label: '精选', desktopName: 'home'),
        ProfileSection(id: 'album', label: '相册', desktopName: 'album'),
        ProfileSection(id: 'newVideo', label: '视频', desktopName: 'video'),
        ProfileSection(
            id: 'unknownTab', label: '动态栏', desktopName: 'unknownDesktop'),
      ],
    );
    expect(merged.map((s) => s.id), ['home', 'album', 'newVideo', 'unknownTab']);
    final home = merged[0];
    expect(home.container, isNull);
    expect(home.fallbackContainer, '23028312');
    final album = merged[1];
    expect(album.container, isNull);
    expect(album.fallbackContainer, '10780312');
    final video = merged[2];
    expect(video.container, '23156712');
    expect(video.fallbackContainer, isNull);
    final unknown = merged[3];
    expect(unknown.container, '998877');
    expect(unknown.fallbackContainer, isNull);
  });
}
