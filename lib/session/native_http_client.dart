/// Public facade of the native (Cronet / URLSession) HTTP client.
///
/// The implementation is split across single-responsibility libraries under
/// `http/`; only the public classes are re-exported here.
library;

export 'http/native_http_headers.dart' show NativeHttpHeaders;
export 'http/native_http_request.dart' show NativeHttpClientRequest;
export 'http/native_http_response.dart' show NativeHttpClientResponse;
export 'http/native_weibo_http_client.dart' show NativeWeiboHttpClient;
