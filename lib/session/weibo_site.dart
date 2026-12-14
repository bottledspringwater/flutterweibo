enum WeiboSite {
  mobile('m.weibo.cn', 'weibo.cn', '移动微博'),
  desktop('weibo.com', 'weibo.com', '桌面微博');

  const WeiboSite(this.host, this.cookieDomain, this.label);
  final String host;
  final String cookieDomain;
  final String label;
  String get origin => 'https://$host/';
  bool acceptsDomain(String? domain) {
    final value = domain?.replaceFirst(RegExp(r'^\.'), '') ?? host;
    return value == host || value == cookieDomain;
  }

  static const desktopUserAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/145.0.0.0 Safari/537.36';
  static const mobileUserAgent =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1';
  static const acceptLanguage = 'zh-CN,zh;q=0.9';
}
