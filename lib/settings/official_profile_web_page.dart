import 'package:flutter_inappwebview/flutter_inappwebview.dart';
import 'package:material_ui/material_ui.dart';

/// Official advanced editor shares the existing native WebView cookie jar.
/// No session reset, credential extraction or automatic account writes.
class OfficialProfileWebPage extends StatelessWidget {
  const OfficialProfileWebPage(
      {super.key,
      required this.identity,
      required this.isCurrent,
      required this.userAgent});
  final Listenable identity;
  final bool Function() isCurrent;
  final String userAgent;
  @override
  Widget build(BuildContext context) {
    final zh = Localizations.localeOf(context).languageCode == 'zh';
    return Scaffold(
        appBar: AppBar(title: Text(zh ? '官网资料编辑' : 'Official profile editor')),
        body: SafeArea(
            child: ListenableBuilder(
                listenable: identity,
                builder: (context, _) {
                  if (!isCurrent())
                    return Center(
                        child: Text(
                            zh ? '账号已变化，请返回。' : 'Account changed. Go back.'));
                  return InAppWebView(
                      initialUrlRequest: URLRequest(
                          url: WebUri('https://weibo.com/set/index')),
                      initialSettings: InAppWebViewSettings(
                          userAgent: userAgent,
                          useShouldOverrideUrlLoading: true),
                      shouldOverrideUrlLoading: (_, action) async {
                        final url = action.request.url;
                        return isCurrent() &&
                                url?.scheme == 'https' &&
                                url?.host == 'weibo.com' &&
                                url?.path == '/set/index'
                            ? NavigationActionPolicy.ALLOW
                            : NavigationActionPolicy.CANCEL;
                      });
                })));
  }
}
