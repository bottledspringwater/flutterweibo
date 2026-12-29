/// WebIM cookie access delegates to the shared native cookie queue so WebIM,
/// session restore and SSO capture share one iOS WebKit keep-alive.
library;

export '../../session/native_cookie_access.dart'
    show
        nativeWebImCookies,
        readCookiesWithRetry,
        registerNativeWebImTransport,
        releaseNativeWebImTransport,
        webImCookieAttemptTimeout,
        webImCookieMaxAttempts;
