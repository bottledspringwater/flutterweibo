import '../feed/feed_data.dart';
import '../l10n/copy.dart';

enum HotSearchBoard {
  realtime('/ajax/side/hotSearch'),
  entertainment('/ajax/statuses/entertainment'),
  social('/ajax/statuses/social'),
  technology('/ajax/statuses/technology'),
  life('/ajax/statuses/life'),
  sports('/ajax/statuses/sport'),
  acg('/ajax/statuses/acg');

  const HotSearchBoard(this.path);
  final String path;
}

typedef HotSearchEntry = ({
  String title,
  String query,
  int rank,
  String? badge
});

class HotSearchApi {
  const HotSearchApi(this.getJson);
  final Future<Map<String, dynamic>> Function(Uri) getJson;

  Future<List<HotSearchEntry>> fetch(HotSearchBoard board) async {
    final response = await getJson(Uri.https('weibo.com', board.path));
    requireSuccess(response);
    final data = asMap(response['data']);
    final rows =
        data[board == HotSearchBoard.realtime ? 'realtime' : 'band_list'];
    if (rows is! List) {
      throw const FeedException(Copy.unableToReadSearchResultsTryAgain);
    }

    final entries = <String, HotSearchEntry>{};
    for (final (index, raw) in rows.indexed) {
      final row = asMap(raw);
      final topic = _text(row['topic']);
      final word = _text(row['word']);
      final title = topic.isNotEmpty ? topic : word;
      if (title.isEmpty) continue;
      final isTopic = topic.isNotEmpty || integer(row['topic_flag']) == 1;
      final query = isTopic && !(title.startsWith('#') && title.endsWith('#'))
          ? '#$title#'
          : title;
      final rank = integer(row['rank']);
      final badge = _text(row['small_icon_desc'] ?? row['icon_desc']);
      entries.putIfAbsent(
          query,
          () => (
                title: title,
                query: query,
                rank: (rank != null && rank >= 0 ? rank : index) + 1,
                badge: badge.isEmpty ? null : badge,
              ));
    }
    if (rows.isNotEmpty && entries.isEmpty) {
      throw const FeedException(Copy.unableToReadSearchResultsTryAgain);
    }
    return entries.values.toList(growable: false);
  }

  String _text(Object? value) => value is String ? plainText(value).trim() : '';
}
