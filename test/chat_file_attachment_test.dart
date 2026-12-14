import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/messages/chat_api.dart';

void main() {
  test('received voice video and files retain typed metadata through cache',
      () async {
    final api = ChatApi(
        uid: '1',
        sendText: (_, __) async {},
        getJson: (_) async => {
              'ok': 1,
              'data': {
                'msgs': [
                  for (final ext in ['amr', 'mp4', 'pdf'])
                    {
                      'id': {'amr': '3', 'mp4': '4', 'pdf': '5'}[ext],
                      'attachment': {
                        'fid': '123',
                        'url':
                            'https://attachment.api.weibo.com/2/mss/msget?fid=$ext',
                        'filename': 'sample.$ext',
                        'extension': ext,
                        'soundtime': 6,
                        'filesize': 1234
                      }
                    },
                  {
                    'id': '6',
                    'deleted': true,
                    'attachment': {
                      'fid': '123',
                      'extension': 'pdf',
                      'url':
                          'https://attachment.api.weibo.com/2/mss/msget?fid=secret'
                    }
                  },
                ]
              }
            });
    final items = await api.history((
      id: '2',
      group: false,
      request: false,
      title: '私信',
      preview: '',
      unread: 0,
      avatar: null,
      ext: null
    ));
    expect(
        items.reversed.take(3).map((m) => chatMessageToCache(m)['attachment']),
        everyElement(isNotNull));
    final voice = items.singleWhere((m) => m.id == '3');
    final json = chatMessageToCache(voice);
    expect(json['attachment']['extension'], 'amr');
    expect(chatMessageToCache(chatMessageFromCache(json))['attachment'],
        json['attachment']);
    expect(
        chatMessageToCache(items.singleWhere((m) => m.id == '6'))['attachment'],
        isNull);
    json.remove('attachment');
    expect(
        chatMessageToCache(chatMessageFromCache(json))['attachment'], isNull);
  });
}
