Uri _installUri(String scheme, Uri ipa) {
  if (ipa.scheme != 'https' || ipa.host.isEmpty || ipa.userInfo.isNotEmpty) {
    throw const FormatException('Expected HTTPS IPA');
  }
  return Uri(
      scheme: scheme,
      host: 'install',
      queryParameters: {'url': ipa.toString()});
}

Uri sideStoreInstallUri(Uri ipa) => _installUri('sidestore', ipa);
Uri altStoreInstallUri(Uri ipa) => _installUri('altstore', ipa);
