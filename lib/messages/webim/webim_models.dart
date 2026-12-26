/// Cookie header plus a fingerprint of the scoped cookie set it came from.
class WebImJar {
  const WebImJar(this.header, this.fingerprint);
  final String header, fingerprint;
}

/// One verified WebIM identity: account, session generation, cookies and UA.
class WebImContext {
  const WebImContext(this.uid, this.generation, this.jar, this.userAgent);
  final String uid, userAgent;
  final int generation;
  final WebImJar jar;
}

typedef WebImCachedIdentity = ({WebImContext context, DateTime expiresAt});
