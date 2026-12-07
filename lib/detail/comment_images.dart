import 'package:flutter/widgets.dart';

import '../feed/feed_data.dart';
import '../feed/post_card.dart';

class CommentImages extends StatelessWidget {
  const CommentImages({super.key, required this.images});

  final List<PostImage> images;

  @override
  Widget build(BuildContext context) {
    final maxWidth =
        switch (images.length) { 1 => 144.0, 2 => 240.0, _ => 264.0 };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Align(
        alignment: AlignmentDirectional.topStart,
        widthFactor: 1,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxWidth),
          child: PostImages(images: images, squarePreview: true),
        ),
      ),
    );
  }
}
