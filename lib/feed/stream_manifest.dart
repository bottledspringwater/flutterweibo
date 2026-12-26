import 'dart:convert';

import 'stream_manifest_parsers.dart';

export 'stream_manifest_parsers.dart'
    show
        StreamManifestLimits,
        StreamTrackKind,
        StreamByteRange,
        StreamResource,
        StreamEncryptionKey,
        StreamSegment,
        StreamSegmentBase,
        StreamTrackPlan,
        StreamDownloadPlan;

final _hlsAudioCodecs = RegExp(
    r'(?:^|,)(?:mp4a|ac-3|ec-3|opus|vorbis|flac)(?:[.,]|$)',
    caseSensitive: false);
final _hlsIv = RegExp(r'^0[xX][0-9a-fA-F]{32}$');

class StreamManifestResolver {
  StreamManifestResolver(
      {required this.fetchManifest,
      required this.validateUri,
      this.canonicalUri,
      this.limits = const StreamManifestLimits()});
  final Future<String> Function(Uri) fetchManifest;
  final Uri Function(Uri)? canonicalUri;
  final void Function(Uri) validateUri;
  final StreamManifestLimits limits;
  int _segmentCount = 0;

  Future<StreamDownloadPlan> resolve(Uri uri) async {
    _segmentCount = 0;
    final tracks = await _resolve(uri, 0, <Uri>{});
    if (tracks.isEmpty || tracks.length > 2) _fail('Unsupported track layout');
    final duration = tracks.first.duration;
    _duration(duration);
    // Separate tracks can differ by at most one normal segment at the end.
    for (var i = 1; i < tracks.length; i++) {
      final other = tracks[i].duration;
      _duration(other);
      if ((other - duration).abs() > const Duration(seconds: 10)) {
        _fail('Audio and video durations do not match');
      }
    }
    return StreamDownloadPlan(
        tracks: List.unmodifiable(tracks),
        duration: duration,
        expectsAudio: tracks
            .any((t) => t.kind == StreamTrackKind.audio || t.audioDeclared),
        expectsVideo: tracks.any((t) => t.kind != StreamTrackKind.audio));
  }

  Uri _uri(Uri base, String value) {
    final result = base.resolve(value.trim());
    if (result.scheme != 'https' ||
        result.host.isEmpty ||
        result.userInfo.isNotEmpty ||
        result.fragment.isNotEmpty ||
        (result.hasPort && result.port != 443)) {
      _fail('Unsafe stream URL');
    }
    validateUri(result);
    return result;
  }

  Future<List<StreamTrackPlan>> _resolve(Uri uri, int depth, Set<Uri> ancestors,
      {StreamTrackKind? kind}) async {
    _uri(uri, uri.toString());
    if (depth > limits.maxDepth || ancestors.contains(uri))
      _fail('Manifest recursion limit');
    final text = await fetchManifest(uri);
    if (utf8.encode(text).length > limits.maxManifestBytes)
      _fail('Manifest too large');
    final canonical = canonicalUri?.call(uri) ?? uri;
    _uri(canonical, canonical.toString());
    if (canonical != uri && ancestors.contains(canonical))
      _fail('Manifest recursion limit');
    final trimmed = text.trimLeft().replaceFirst('\uFEFF', '');
    if (trimmed.startsWith('#EXTM3U')) {
      return _hls(
          canonical, trimmed, depth, {...ancestors, uri, canonical}, kind);
    }
    if (trimmed.startsWith('<')) {
      return DashManifestParser(limits, _uri, _duration, _count)
          .parse(canonical, trimmed);
    }
    _fail('Unsupported stream manifest');
  }

  Future<List<StreamTrackPlan>> _hls(Uri uri, String text, int depth,
      Set<Uri> ancestors, StreamTrackKind? kind) async {
    final lines = LineSplitter.split(text)
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (lines.any((line) => line.startsWith('#EXT-X-SESSION-KEY:'))) {
      _fail('Session-level HLS encryption unsupported');
    }
    final variants = <(Map<String, String>, String)>[];
    final audio = <Map<String, String>>[];
    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      if (line.startsWith('#EXT-X-MEDIA:')) {
        final attrs = parseHlsAttributes(line.substring(13));
        if (attrs['TYPE'] == 'AUDIO') audio.add(attrs);
      }
      if (line.startsWith('#EXT-X-STREAM-INF:')) {
        if (i + 1 >= lines.length || lines[i + 1].startsWith('#'))
          _fail('Missing variant URI');
        variants.add((parseHlsAttributes(line.substring(18)), lines[++i]));
      }
    }
    if (variants.isNotEmpty) {
      variants.sort((a, b) => (positiveManifestInt(b.$1['BANDWIDTH']) ?? 0)
          .compareTo(positiveManifestInt(a.$1['BANDWIDTH']) ?? 0));
      final chosen = variants.first;
      final group = chosen.$1['AUDIO'];
      Map<String, String>? matching;
      for (final rendition in audio) {
        if (rendition['GROUP-ID'] != group) continue;
        matching ??= rendition;
        if (rendition['DEFAULT'] == 'YES') {
          matching = rendition;
          break;
        }
      }
      final external = matching?['URI'];
      if (group != null && matching == null) _fail('Missing audio rendition');
      final video = await _resolve(_uri(uri, chosen.$2), depth + 1, ancestors,
          kind: external != null ? StreamTrackKind.video : kind);
      if (external == null) {
        final audioCodec = _hlsAudioCodecs.hasMatch(chosen.$1['CODECS'] ?? '');
        if (!audioCodec && matching == null) return video;
        return video
            .map((t) => StreamTrackPlan(
                kind: t.kind,
                segments: t.segments,
                mediaSequence: t.mediaSequence,
                audioDeclared: true))
            .toList();
      }
      final sound = await _resolve(_uri(uri, external), depth + 1, ancestors,
          kind: StreamTrackKind.audio);
      if (video.length != 1 || sound.length != 1)
        _fail('Nested external audio unsupported');
      return [...video, ...sound];
    }
    if (!lines.contains('#EXT-X-ENDLIST'))
      _fail('Live or incomplete HLS is unsupported');
    if (lines.any((l) =>
        l == '#EXT-X-GAP' ||
        l.startsWith('#EXT-X-PART:') ||
        l.startsWith('#EXT-X-SESSION-KEY:'))) {
      _fail('Incomplete or encrypted HLS is unsupported');
    }
    final segments = <StreamSegment>[];
    StreamResource? initialization;
    StreamEncryptionKey? key;
    StreamEncryptionKey? initializationKey;
    Duration? duration;
    String? pendingRange;
    Uri? previousRangeUri;
    int? previousRangeEnd;
    var discontinuity = false;
    var sequence = 0;
    for (final line in lines) {
      if (line.startsWith('#EXT-X-MEDIA-SEQUENCE:')) {
        sequence = int.tryParse(line.substring(22)) ?? -1;
        if (sequence < 0) _fail('Invalid media sequence');
      } else if (line.startsWith('#EXTINF:')) {
        if (duration != null) _fail('Missing media segment');
        final comma = line.indexOf(',', 8);
        final seconds =
            double.tryParse(line.substring(8, comma < 0 ? null : comma));
        if (seconds == null || !seconds.isFinite || seconds <= 0)
          _fail('Invalid segment duration');
        duration = Duration(microseconds: (seconds * 1000000).round());
      } else if (line.startsWith('#EXT-X-BYTERANGE:')) {
        if (pendingRange != null) _fail('Missing byte range segment');
        pendingRange = line.substring(17);
      } else if (line.startsWith('#EXT-X-MAP:')) {
        final attrs = parseHlsAttributes(line.substring(11));
        final mapUri = _uri(uri, requiredManifestAttribute(attrs, 'URI'));
        initialization = StreamResource(mapUri,
            range: attrs['BYTERANGE'] == null
                ? null
                : parseHlsRange(attrs['BYTERANGE']!, null));
        if (key != null && key.iv == null)
          _fail('Encrypted initialization requires explicit IV');
        initializationKey = key;
      } else if (line.startsWith('#EXT-X-KEY:')) {
        final attrs = parseHlsAttributes(line.substring(11));
        if (attrs['METHOD'] == 'NONE') {
          key = null;
          continue;
        }
        if (attrs['METHOD'] != 'AES-128' ||
            (attrs['KEYFORMAT'] != null && attrs['KEYFORMAT'] != 'identity')) {
          _fail('DRM or unsupported HLS encryption');
        }
        final iv = attrs['IV'];
        if (iv != null && !_hlsIv.hasMatch(iv)) _fail('Invalid AES IV');
        key = StreamEncryptionKey(
            _uri(uri, requiredManifestAttribute(attrs, 'URI')),
            iv: iv);
      } else if (line == '#EXT-X-DISCONTINUITY') {
        discontinuity = true;
      } else if (!line.startsWith('#')) {
        if (duration == null) _fail('Missing segment duration');
        final segmentUri = _uri(uri, line);
        final range = pendingRange == null
            ? null
            : parseHlsRange(pendingRange,
                previousRangeUri == segmentUri ? previousRangeEnd : null);
        segments.add(StreamSegment(segmentUri,
            duration: duration,
            range: range,
            initialization: initialization,
            initializationKey: initializationKey,
            key: key,
            discontinuity: discontinuity));
        _count();
        previousRangeUri = range == null ? null : segmentUri;
        previousRangeEnd = range == null ? null : range.end + 1;
        duration = null;
        pendingRange = null;
        discontinuity = false;
      }
    }
    if (segments.isEmpty || duration != null || pendingRange != null)
      _fail('Missing media segments');
    final track = StreamTrackPlan(
        kind: kind ?? StreamTrackKind.muxed,
        segments: List.unmodifiable(segments),
        mediaSequence: sequence);
    _duration(track.duration);
    return [track];
  }

  void _count() {
    if (++_segmentCount > limits.maxSegments) _fail('Too many media segments');
  }

  void _duration(Duration d) {
    if (d <= Duration.zero || d > limits.maxDuration)
      _fail('Invalid or excessive presentation duration');
  }

  Never _fail(String reason) => throw FormatException(reason);
}
