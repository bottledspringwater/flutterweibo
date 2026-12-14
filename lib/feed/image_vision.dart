import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../detail/post_actions.dart';
import '../detail/post_detail_api.dart';
import '../detail/post_detail_page.dart';
import '../detail/text_translation.dart';
import '../emoji/safe_emoji_text.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../messages/chat_links.dart';
import '../profile/profile_page.dart';
import '../reading/media_cache.dart';
import '../reading/reading_history.dart';
import '../ui/app_ui.dart';
import 'feed_data.dart';
import 'media_saver.dart';

enum ImageVisionOperation { barcodes, text }

const _channel = MethodChannel('weibo/image_vision');

Future<void> recognizeViewerImage(
  BuildContext context,
  PostImage image,
  ImageVisionOperation operation, {
  required bool Function() active,
  Future<File> Function(PostImage)? loadFile,
}) async {
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));
  final store = ReadingScope.of(context);
  final owner = store?.owner.value;
  final api = PostActions.maybeOf(context);
  final generation = api?.generation?.call();
  bool current() => active() && api?.generation?.call() == generation;
  final scan = operation == ImageVisionOperation.barcodes;

  Future<Object?> recognize(File file) async {
    if (!current()) throw const MediaCacheCancelled();
    return _channel.invokeMethod<Object?>(
      scan ? 'scanBarcodes' : 'recognizeText',
      {'path': file.path},
    );
  }

  Future<Object?> fromCache() async {
    if (store == null || owner == null) return null;
    for (final url in {image.fullUrl, image.viewerUrl, image.thumbnailUrl}) {
      final lease = await store.media.cachedLease(owner, url);
      if (lease == null) continue;
      Directory? staging;
      try {
        if (await lease.file.length() > 64 * 1024 * 1024) continue;
        staging =
            await (await getTemporaryDirectory()).createTemp('weibo-vision-');
        final file = await lease.file.copy('${staging.path}/image');
        return await recognize(file);
      } finally {
        lease.release();
        await staging?.delete(recursive: true);
      }
    }
    return null;
  }

  try {
    final result = loadFile != null
        ? await recognize(await loadFile(image))
        : (await fromCache()) ??
            await MediaSaver(store: store, isActive: current)
                .withDownloadedFile(
              image.viewerUrl,
              (file, _) => recognize(file),
            );
    if (!current() ||
        !context.mounted ||
        ModalRoute.isCurrentOf(context) == false) return;
    if (scan) {
      final codes = (result as List)
          .whereType<String>()
          .where((code) => code.trim().isNotEmpty && code.length <= 8192)
          .take(20)
          .toSet()
          .toList();
      if (codes.isEmpty) {
        showAppToast(context, strings.imageVisionNoCodes);
      } else {
        await _showCodes(context, codes, strings, api, current);
      }
    } else {
      final text = (result as String).trim();
      if (text.isEmpty) {
        showAppToast(context, strings.imageVisionNoText);
      } else {
        await _showText(context, text, strings, current);
      }
    }
  } on MediaCacheCancelled {
    // The originating image or account is no longer active.
  } catch (error) {
    if (!current() ||
        !context.mounted ||
        ModalRoute.isCurrentOf(context) == false) return;
    showAppToast(
      context,
      error is MissingPluginException ||
              error is PlatformException && error.code == 'vision_unavailable'
          ? strings.imageVisionUnavailable
          : strings.imageVisionFailed,
      tone: AppToastTone.error,
    );
  }
}

Future<void> _copy(
    BuildContext context, String text, AppLocalizations strings) async {
  try {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) {
      showAppToast(context, strings.shareCopied, tone: AppToastTone.success);
    }
  } catch (_) {
    if (context.mounted) {
      showAppToast(context, strings.shareFailed, tone: AppToastTone.error);
    }
  }
}

Future<void> _showText(BuildContext context, String text,
        AppLocalizations strings, bool Function() current) =>
    showAppBottomSheet<void>(
      context,
      title: strings.imageVisionText,
      builder: (sheet) => ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        children: [
          AppSection(children: [
            AppRow(
                icon: Icons.copy_outlined,
                title: strings.imageVisionCopyAll,
                onTap: () {
                  if (current()) _copy(sheet, text, strings);
                }),
            AppRow(
                icon: Icons.translate,
                title: strings.translateText,
                onTap: () {
                  if (current()) showTextTranslation(sheet, text);
                }),
            Padding(
              padding: const EdgeInsets.all(14),
              child: SafeEmojiSelectableText(text),
            ),
          ]),
        ],
      ),
    );

Future<void> _showCodes(
        BuildContext context,
        List<String> codes,
        AppLocalizations strings,
        PostActionsApi? api,
        bool Function() current) =>
    showAppBottomSheet<void>(
      context,
      title: strings.imageVisionCodes,
      builder: (sheet) => ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        itemCount: codes.length,
        separatorBuilder: (_, __) => const SizedBox(height: 12),
        itemBuilder: (sheet, index) {
          final code = codes[index], link = codes[index].trim();
          final uri = Uri.tryParse(webUrl(link) ?? '');
          final external =
              uri != null && uri.host.isNotEmpty && uri.userInfo.isEmpty;
          final post = sharedWeiboPostId(link);
          final profile = sharedWeiboProfileId(link);
          return AppSection(children: [
            Padding(
                padding: const EdgeInsets.all(14), child: SelectableText(code)),
            if (api != null && (post != null || profile != null))
              AppRow(
                icon: post != null
                    ? Icons.article_outlined
                    : Icons.person_outline,
                title: post != null
                    ? strings.imageVisionOpenPost
                    : strings.imageVisionOpenProfile,
                onTap: () {
                  if (!current()) return;
                  final navigator = Navigator.of(sheet);
                  final author = ui(sheet, Copy.weiboUser);
                  navigator.pop();
                  navigator.push<void>(MaterialPageRoute(
                    builder: (_) => post != null
                        ? PostDetailPage(
                            initial:
                                WeiboPost(id: post, author: author, text: ''),
                            api: PostDetailApi(getJson: api.getJson),
                          )
                        : ProfilePage(uid: profile!, getJson: api.getJson),
                  ));
                },
              ),
            AppRow(
                icon: Icons.copy_outlined,
                title: strings.imageVisionCopyCode,
                onTap: () {
                  if (current()) _copy(sheet, code, strings);
                }),
            if (external)
              AppRow(
                icon: Icons.open_in_new,
                title: strings.imageVisionOpenExternal,
                onTap: () async {
                  if (!current()) return;
                  try {
                    if (await launchUrl(uri,
                        mode: LaunchMode.externalApplication)) return;
                  } catch (_) {}
                  if (sheet.mounted && current()) {
                    showAppToast(sheet, ui(sheet, Copy.unableToOpenLink),
                        tone: AppToastTone.error);
                  }
                },
              ),
          ]);
        },
      ),
    );
