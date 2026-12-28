import 'dart:async';

import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../session/web_dark_mode.dart';
import '../ui/app_ui.dart';

bool isOfficialProfileUri(Uri? uri) =>
    uri != null &&
    uri.scheme == 'https' &&
    uri.host == 'weibo.com' &&
    uri.port == 443 &&
    uri.userInfo.isEmpty &&
    uri.path == '/set/index';

/// Official advanced editor shares the existing native WebView cookie jar.
/// No session reset, credential extraction or automatic account writes.
class OfficialProfileWebPage extends StatefulWidget {
  const OfficialProfileWebPage(
      {super.key,
      required this.identity,
      required this.isCurrent,
      required this.userAgent});
  final Listenable identity;
  final bool Function() isCurrent;
  final String userAgent;

  @override
  State<OfficialProfileWebPage> createState() => _OfficialProfileWebPageState();
}

class _OfficialProfileWebPageState extends State<OfficialProfileWebPage> {
  final _dark = WebDarkModeController();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dark.syncTheme(Theme.of(context), _buildSettings);
  }

  @override
  void dispose() {
    _dark.dispose();
    super.dispose();
  }

  InAppWebViewSettings _buildSettings(Color underPageColor) =>
      InAppWebViewSettings(
        userAgent: widget.userAgent,
        useShouldOverrideUrlLoading: true,
        allowFileAccess: false,
        allowContentAccess: false,
        thirdPartyCookiesEnabled: false,
        mixedContentMode: MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
        forceDark: ForceDark.OFF,
        algorithmicDarkeningAllowed: false,
        underPageBackgroundColor: underPageColor,
      );

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(
            Localizations.maybeLocaleOf(context) ?? const Locale('zh'));
    return Scaffold(
      appBar: AppPageBar(
        title: Text(strings.officialProfileWebTitle),
        actions: [
          ListenableBuilder(
            listenable: widget.identity,
            builder: (context, _) => widget.isCurrent()
                ? WebDarkModeToggleButton(
                    controller: _dark,
                    buildSettings: _buildSettings,
                    strings: strings,
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: widget.identity,
          builder: (context, _) {
            if (!widget.isCurrent()) {
              return AppStateView(
                title: strings.officialProfileAccountChangedTitle,
                detail: strings.officialProfileAccountChangedBody,
              );
            }
            return WebDarkModeView(
              controller: _dark,
              initialUrlRequest: URLRequest(
                url: WebUri('https://weibo.com/set/index'),
              ),
              buildSettings: _buildSettings,
              onLoadStart: (web, url) {
                if (!widget.isCurrent() ||
                    !isOfficialProfileUri(url?.uriValue)) {
                  unawaited(web.stopLoading().catchError((Object _) {}));
                }
              },
              shouldOverrideUrlLoading: (_, action) async {
                return widget.isCurrent() &&
                        isOfficialProfileUri(action.request.url?.uriValue)
                    ? NavigationActionPolicy.ALLOW
                    : NavigationActionPolicy.CANCEL;
              },
            );
          },
        ),
      ),
    );
  }
}
