import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../ui/app_ui.dart';
import 'web_dark_mode.dart';

bool isWeiboContentUri(Uri? uri) =>
    uri != null &&
    uri.scheme == 'https' &&
    uri.port == 443 &&
    uri.userInfo.isEmpty &&
    const {
      'weibo.com',
      'www.weibo.com',
      'card.weibo.com',
      'm.weibo.cn',
      'weibo.cn',
      'vote.weibo.com',
      'vote.weibo.cn',
      'huodong.weibo.com',
      'video.weibo.com',
      's.weibo.com',
      'live.weibo.com',
      'photo.weibo.com',
      'lottery.media.weibo.com',
      'event.weibo.com',
      'shop.sc.weibo.com',
      'shop.e.weibo.com',
      'media.weibo.cn',
      'zhibo.weibo.com',
    }.contains(uri.host);

/// Uses the platform's existing WebView cookie store, the same store as login.
class ContentWebPage extends StatefulWidget {
  const ContentWebPage({
    super.key,
    required this.target,
    required this.sessionGeneration,
    required this.openedGeneration,
    required this.sessionChanges,
  });

  final Uri target;
  final int Function() sessionGeneration;
  final int openedGeneration;
  final Listenable sessionChanges;

  @override
  State<ContentWebPage> createState() => _ContentWebPageState();
}

class _ContentWebPageState extends State<ContentWebPage> {
  final _dark = WebDarkModeController();
  bool _closing = false;

  @override
  void initState() {
    super.initState();
    widget.sessionChanges.addListener(_checkSession);
    _checkSession();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _dark.syncTheme(Theme.of(context), _buildSettings);
  }

  @override
  void didUpdateWidget(covariant ContentWebPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionChanges != widget.sessionChanges) {
      oldWidget.sessionChanges.removeListener(_checkSession);
      widget.sessionChanges.addListener(_checkSession);
    }
    _checkSession();
  }

  @override
  void dispose() {
    widget.sessionChanges.removeListener(_checkSession);
    _dark.dispose();
    super.dispose();
  }

  InAppWebViewSettings _buildSettings(Color underPageColor) =>
      InAppWebViewSettings(
        useShouldOverrideUrlLoading: true,
        allowFileAccess: false,
        allowContentAccess: false,
        thirdPartyCookiesEnabled: false,
        mixedContentMode: MixedContentMode.MIXED_CONTENT_NEVER_ALLOW,
        forceDark: ForceDark.OFF,
        algorithmicDarkeningAllowed: false,
        underPageBackgroundColor: underPageColor,
      );

  void _checkSession() {
    if (!mounted || widget.openedGeneration == widget.sessionGeneration()) {
      return;
    }
    _close();
  }

  void _close() {
    if (!mounted || _closing) return;
    _closing = true;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final route = ModalRoute.of(context);
      if (route != null && route.isActive) route.navigator?.removeRoute(route);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_closing ||
        widget.openedGeneration != widget.sessionGeneration() ||
        !isWeiboContentUri(widget.target)) return const Scaffold();
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    return Scaffold(
      appBar: AppPageBar(
        title: Text(strings.weibo),
        actions: [
          WebDarkModeToggleButton(
            controller: _dark,
            buildSettings: _buildSettings,
            strings: strings,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: WebDarkModeView(
          controller: _dark,
          initialUrlRequest: URLRequest(url: WebUri(widget.target.toString())),
          buildSettings: _buildSettings,
          onLoadStart: (_, url) {
            if (!isWeiboContentUri(url?.uriValue)) _close();
          },
          shouldOverrideUrlLoading: (_, action) async {
            return !_closing &&
                    widget.openedGeneration == widget.sessionGeneration() &&
                    isWeiboContentUri(action.request.url?.uriValue)
                ? NavigationActionPolicy.ALLOW
                : NavigationActionPolicy.CANCEL;
          },
        ),
      ),
    );
  }
}
