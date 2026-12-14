import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../emoji/safe_emoji_text.dart';
import '../l10n/app_localizations.dart';
import '../ui/app_ui.dart';

const _translation = MethodChannel('weibo/translation');

Future<void> showTextTranslation(BuildContext context, String value) async {
  final text = value.trim();
  if (text.isEmpty) return;
  final strings = AppLocalizations.of(context) ??
      lookupAppLocalizations(Localizations.localeOf(context));
  try {
    if (await _translation.invokeMethod<bool>('translate', text) == true) {
      return;
    }
  } on MissingPluginException {
    // The Flutter sheet also works on platforms without a native channel.
  } on PlatformException {
    // The system translation service may be unavailable.
  }
  if (!context.mounted || ModalRoute.isCurrentOf(context) == false) return;

  final targetLocale = Localizations.localeOf(context).languageCode;
  await showAppBottomSheet<void>(
    context,
    title: strings.translateText,
    subtitle: strings.translationUnavailable,
    builder: (sheetContext) => ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      children: [
        AppSection(children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: SafeEmojiSelectableText(text),
            ),
          ),
          AppRow(
            icon: Icons.copy_outlined,
            title: strings.shareCopyText,
            onTap: () async {
              try {
                await Clipboard.setData(ClipboardData(text: text));
                if (sheetContext.mounted) {
                  Navigator.of(sheetContext).pop();
                  if (context.mounted) {
                    showAppToast(context, strings.shareCopied,
                        tone: AppToastTone.success);
                  }
                }
              } catch (_) {
                if (sheetContext.mounted) {
                  showAppToast(sheetContext, strings.shareFailed,
                      tone: AppToastTone.error);
                }
              }
            },
          ),
          AppRow(
            icon: Icons.translate,
            title: strings.translationOnline,
            subtitle: strings.translationOnlineDisclosure,
            onTap: () async {
              final uri = Uri.https('translate.google.com', '/', {
                'sl': 'auto',
                'tl': targetLocale == 'zh' ? 'zh-CN' : targetLocale,
                'text': text,
                'op': 'translate',
              });
              try {
                if (await launchUrl(uri, mode: LaunchMode.inAppBrowserView)) {
                  return;
                }
              } catch (_) {
                // Keep the original text available when opening fails.
              }
              if (sheetContext.mounted) {
                showAppToast(sheetContext, strings.translationOpenFailed,
                    tone: AppToastTone.error);
              }
            },
          ),
        ]),
      ],
    ),
  );
}
