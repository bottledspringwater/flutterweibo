import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import '../emoji/safe_emoji_text.dart';
import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import '../messages/chat_api.dart';
import '../reading/cached_image.dart';
import '../ui/app_haptics.dart';
import '../ui/app_section.dart';

/// A separate explicit send step; selecting a recipient never transmits content.
class ChatSharePage extends StatefulWidget {
  const ChatSharePage(
      {super.key,
      required this.api,
      required this.chat,
      required this.text,
      this.photo});
  final ChatApi api;
  final ChatConversation chat;
  final String text;
  final File? photo;
  @override
  State<ChatSharePage> createState() => _ChatSharePageState();
}

class _ChatSharePageState extends State<ChatSharePage> {
  bool _sending = false, _attempted = false;
  String? _error;
  Future<void> _send() async {
    if (_sending || _attempted) return;
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
    if (widget.api.isCurrent?.call() == false) {
      setState(() => _error = strings.shareAccountChanged);
      return;
    }
    setState(() {
      _sending = true;
      _attempted = true;
      _error = null;
    });
    try {
      if (widget.photo case final photo?) {
        await widget.api.sendPhoto!(widget.chat, photo, widget.text);
      } else {
        await widget.api.sendText(widget.chat, widget.text);
      }
      if (widget.api.isCurrent?.call() == false)
        throw StateError('Account changed');
      if (mounted) {
        unawaited(AppHaptics.medium(context));
        Navigator.of(context).pop(true);
      }
    } catch (_) {
      if (mounted) setState(() => _error = strings.shareSendFailed);
      // No retry button: the server may have accepted an unconfirmed write.
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
    return PopScope(
        canPop: !_sending,
        child: Scaffold(
          appBar: AppBar(title: Text(strings.share), actions: [
            TextButton(
                onPressed: _sending || _attempted ? null : _send,
                child: _sending
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const UiText(Copy.send)),
          ]),
          body: SafeArea(
              top: false,
              child: ListView(padding: const EdgeInsets.all(16), children: [
                AppRow(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    showChevron: false,
                    leading: CachedAvatar(url: widget.chat.avatar),
                    title: strings.shareSendTo(widget.chat.title)),
                const SizedBox(height: 12),
                if (widget.photo case final photo?)
                  Image.file(photo,
                      height: 240,
                      fit: BoxFit.contain,
                      errorBuilder: (_, __, ___) =>
                          const Icon(Icons.broken_image_outlined)),
                if (widget.text.isNotEmpty) SafeEmojiText(widget.text),
                if (_error != null)
                  Padding(
                      padding: const EdgeInsets.only(top: 16),
                      child: Text(_error!,
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error))),
              ])),
        ));
  }
}
