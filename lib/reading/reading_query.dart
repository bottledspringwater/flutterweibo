import '../feed/feed_data.dart';

final _whitespace = RegExp(r'\s+');

class ReadingQuery {
  ReadingQuery([String text = '', this.mediaOnly = false])
      : _terms = text
            .trim()
            .toLowerCase()
            .split(_whitespace)
            .where((term) => term.isNotEmpty)
            .toList();

  final List<String> _terms;
  final bool mediaOnly;
  bool get active => _terms.isNotEmpty || mediaOnly;

  bool matches(WeiboPost post) {
    if (!active) return true;
    final fields = <String>[];
    var hasMedia = false;
    for (WeiboPost? current = post;
        current != null;
        current = current.retweet) {
      fields.addAll([current.author.toLowerCase(), current.text.toLowerCase()]);
      hasMedia |= current.images.isNotEmpty || current.videos.isNotEmpty;
    }
    return (!mediaOnly || hasMedia) &&
        _terms.every((term) => fields.any((field) => field.contains(term)));
  }
}
