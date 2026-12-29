import 'package:material_ui/material_ui.dart';

typedef ArticleHtmlLoader = Future<String?> Function(Uri);

class PostEmbedScope extends InheritedWidget {
  const PostEmbedScope({
    super.key,
    this.getJson,
    this.loadArticle,
    required this.onOpenWeb,
    this.onOpenArticleWeb,
    this.resolveShortLink,
    this.sessionGeneration,
    this.sessionChanges,
    required super.child,
  });

  final Future<Map<String, dynamic>> Function(Uri)? getJson;
  final ArticleHtmlLoader? loadArticle;
  final void Function(BuildContext, Uri) onOpenWeb;
  final void Function(BuildContext, Uri)? onOpenArticleWeb;
  final Future<Uri?> Function(Uri)? resolveShortLink;
  final int Function()? sessionGeneration;
  final Listenable? sessionChanges;

  static PostEmbedScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PostEmbedScope>();

  @override
  bool updateShouldNotify(PostEmbedScope oldWidget) =>
      getJson != oldWidget.getJson ||
      loadArticle != oldWidget.loadArticle ||
      onOpenWeb != oldWidget.onOpenWeb ||
      onOpenArticleWeb != oldWidget.onOpenArticleWeb ||
      resolveShortLink != oldWidget.resolveShortLink ||
      sessionGeneration != oldWidget.sessionGeneration ||
      sessionChanges != oldWidget.sessionChanges;
}
