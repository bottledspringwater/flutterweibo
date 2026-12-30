import 'dart:io';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import '../detail/post_actions.dart';
import '../detail/post_detail_api.dart';
import '../detail/text_translation.dart';
import '../feed/batch_media_saver.dart';
import '../feed/feed_data.dart' show PostImage;
import '../feed/saved_image_tracker.dart';
import '../l10n/app_localizations.dart';
import '../reading/reading_history.dart';
import 'post_share_page.dart';
import 'share_content.dart';
import '../ui/app_ui.dart';

typedef SystemShare = Future<ShareResult> Function(ShareParams);

class ShareScope extends InheritedWidget {
  const ShareScope(
      {super.key,
      required super.child,
      this.onSendToChat,
      this.onSendPhotoToChat,
      this.systemShare});
  final Future<void> Function(BuildContext, String)? onSendToChat;
  final Future<void> Function(BuildContext, File)? onSendPhotoToChat;
  final SystemShare? systemShare;
  static ShareScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShareScope>();
  @override
  bool updateShouldNotify(ShareScope oldWidget) =>
      onSendToChat != oldWidget.onSendToChat ||
      onSendPhotoToChat != oldWidget.onSendPhotoToChat ||
      systemShare != oldWidget.systemShare;
}

enum _ShareChoice { chat, text, link, system, poster, translate, saveAllImages }

Future<void> showShareMenu(BuildContext context, ShareContent content,
    {PosterGetJson? getJson,
    List<DetailEntry> initialHotComments = const []}) async {
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('zh'));
  final scope = ShareScope.of(context);
  final post = content.post;
  final postImages = post == null
      ? const <PostImage>[]
      : collectPostOriginalImages(post);
  final store = post == null ? null : ReadingScope.of(context);
  final generation =
      post == null ? null : PostActions.maybeOf(context)?.generation;
  final session = PosterSession(store, generation);
  final navigator = Navigator.of(context);
  final choice = await showAppActionSheet<_ShareChoice>(
    context,
    title: content.author.isEmpty ? null : '@${content.author}',
    subtitle: content.excerpt.isEmpty ? null : content.excerpt,
    actions: [
      if (scope?.onSendToChat != null)
        AppSheetAction(
          value: _ShareChoice.chat,
          label: strings.shareToChat,
          icon: Icons.chat_bubble_outline,
        ),
      AppSheetAction(
        value: _ShareChoice.text,
        label: post == null ? strings.shareCopyText : strings.shareCopyPostBody,
        icon: Icons.text_snippet_outlined,
      ),
      AppSheetAction(
        value: _ShareChoice.link,
        label: strings.shareCopyLink,
        icon: Icons.link,
      ),
      if (post != null && post.text.trim().isNotEmpty)
        AppSheetAction(
          value: _ShareChoice.translate,
          label: strings.translateText,
          icon: Icons.translate,
        ),
      if (post != null)
        AppSheetAction(
          value: _ShareChoice.poster,
          label: strings.shareLongImage,
          icon: Icons.image_outlined,
        ),
      if (postImages.length >= 2)
        AppSheetAction(
          value: _ShareChoice.saveAllImages,
          label: strings.mediaSaveAllOriginalsCount(postImages.length),
          icon: Icons.collections_outlined,
        ),
    ],
    footerAction: AppSheetAction(
      value: _ShareChoice.system,
      label: strings.shareMore,
      icon: Icons.ios_share_outlined,
    ),
  );
  if (!context.mounted || choice == null) return;
  try {
    switch (choice) {
      case _ShareChoice.chat:
        await scope?.onSendToChat?.call(context, content.chatText);
      case _ShareChoice.text || _ShareChoice.link:
        await Clipboard.setData(ClipboardData(
            text: choice == _ShareChoice.text
                ? post?.text ?? content.text
                : content.link));
        if (context.mounted)
          showAppToast(context, strings.shareCopied,
              tone: AppToastTone.success);
      case _ShareChoice.translate:
        if (session.isCurrent) await showTextTranslation(context, post!.text);
      case _ShareChoice.poster:
        if (!session.isCurrent) return;
        await navigator.push<void>(MaterialPageRoute(
          builder: (_) => PostSharePage(
            initial: post!,
            getJson: getJson,
            initialHotComments: initialHotComments,
            session: session,
            systemShare: scope?.systemShare,
          ),
        ));
      case _ShareChoice.saveAllImages:
        if (!session.isCurrent) return;
        await saveAllOriginalImages(context, postImages);
      case _ShareChoice.system:
        final box = context.findRenderObject();
        final origin = box is RenderBox && box.hasSize
            ? box.localToGlobal(Offset.zero) & box.size
            : null;
        await (scope?.systemShare ?? SharePlus.instance.share)(ShareParams(
            text: content.text,
            title: content.author.isEmpty ? null : '@${content.author}',
            sharePositionOrigin: origin));
      // Choosing an app is not proof of delivery; cancellation stays silent.
    }
  } catch (_) {
    if (context.mounted)
      showAppToast(context, strings.shareFailed, tone: AppToastTone.error);
  }
}

class ShareButton extends StatefulWidget {
  const ShareButton({
    super.key,
    required this.content,
    this.getJson,
    this.hotComments,
    this.inGlassGroup = false,
    this.inPageBar = false,
  });
  final ShareContent? content;
  final bool inGlassGroup;
  final bool inPageBar;
  final PosterGetJson? getJson;
  final List<DetailEntry> Function()? hotComments;
  @override
  State<ShareButton> createState() => _ShareButtonState();
}

class _ShareButtonState extends State<ShareButton> {
  bool _busy = false;
  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    const key = ValueKey('share-button');
    const icon = Icon(Icons.ios_share_outlined, size: 18);
    final VoidCallback? onPressed = widget.content == null || _busy
        ? null
        : () async {
            setState(() => _busy = true);
            try {
              await showShareMenu(context, widget.content!,
                  getJson: widget.getJson,
                  initialHotComments: widget.hotComments?.call() ?? const []);
            } finally {
              if (mounted) setState(() => _busy = false);
            }
          };
    if (widget.inGlassGroup) {
      return GlassTopAction(
          key: key, tooltip: strings.share, icon: icon, onPressed: onPressed);
    }
    if (widget.inPageBar) {
      return IconButton(
        key: key,
        tooltip: strings.share,
        constraints: const BoxConstraints.tightFor(width: 40, height: 40),
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        style: IconButton.styleFrom(
          foregroundColor: Theme.of(context).colorScheme.onSurface,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        icon: const Icon(Icons.ios_share_outlined, size: 20),
        onPressed: onPressed,
      );
    }
    return IconButton(
      key: key,
      tooltip: strings.share,
      style: IconButton.styleFrom(
        foregroundColor: Theme.of(context).colorScheme.onSurfaceVariant,
        minimumSize: const Size(48, 48),
      ),
      icon: icon,
      onPressed: onPressed,
    );
  }
}
