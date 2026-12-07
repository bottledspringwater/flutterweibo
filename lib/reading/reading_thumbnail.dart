import 'package:material_ui/material_ui.dart';

import 'cached_image.dart';
import 'reading_store.dart';

class ReadingThumbnail extends StatelessWidget {
  const ReadingThumbnail({
    super.key,
    required this.store,
    required this.uid,
    required this.uri,
    required this.fit,
    required this.alignment,
    required this.cacheWidth,
    required this.placeholder,
    required this.fallback,
  });

  final ReadingStore store;
  final String uid;
  final Uri uri;
  final BoxFit fit;
  final Alignment alignment;
  final int cacheWidth;
  final Widget placeholder;
  final Widget fallback;

  @override
  Widget build(BuildContext context) {
    final url = uri.toString();
    if (ReadingStore.thumbnailUri(url) == null) return fallback;
    return CachedImage(
      url,
      key: ValueKey((store, uid)),
      cacheStore: store,
      cacheOwner: uid,
      thumbnail: true,
      placeholder: placeholder,
      cacheFailure: fallback,
      fit: fit,
      alignment: alignment,
      cacheWidth: cacheWidth,
    );
  }
}
