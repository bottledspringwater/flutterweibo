import 'dart:convert';
import 'package:xml/xml.dart';

/// Only finite, fully described presentations are accepted. Networking and trust
/// decisions remain with the caller; every resolved URI is checked before use.
class StreamManifestLimits {
  const StreamManifestLimits(
      {this.maxManifestBytes = 2 * 1024 * 1024,
      this.maxSegments = 10000,
      this.maxDepth = 4,
      this.maxDuration = const Duration(hours: 24)});
  final int maxManifestBytes, maxSegments, maxDepth;
  final Duration maxDuration;
}

enum StreamTrackKind { video, audio, muxed }

class StreamByteRange {
  const StreamByteRange(this.start, this.length);
  final int start, length;
  int get end => start + length - 1;
}

class StreamResource {
  const StreamResource(this.uri, {this.range});
  final Uri uri;
  final StreamByteRange? range;
}

class StreamEncryptionKey {
  const StreamEncryptionKey(this.uri, {this.iv});
  final Uri uri;
  final String? iv;
}

class StreamSegment extends StreamResource {
  const StreamSegment(super.uri,
      {required this.duration,
      super.range,
      this.initialization,
      this.initializationKey,
      this.key,
      this.discontinuity = false});
  final Duration duration;
  final StreamResource? initialization;
  final StreamEncryptionKey? initializationKey;
  final StreamEncryptionKey? key;
  final bool discontinuity;
}

/// A complete MP4 resource. The index range describes metadata inside it.
class StreamSegmentBase extends StreamSegment {
  const StreamSegmentBase(super.uri,
      {required super.duration, super.initialization, this.indexRange});

  final StreamByteRange? indexRange;
}

class StreamTrackPlan {
  const StreamTrackPlan(
      {required this.kind,
      required this.segments,
      this.mediaSequence = 0,
      this.audioDeclared = false});
  final StreamTrackKind kind;
  final List<StreamSegment> segments;
  final int mediaSequence;
  final bool audioDeclared;
  Duration get duration =>
      segments.fold(Duration.zero, (d, s) => d + s.duration);
}

class StreamDownloadPlan {
  const StreamDownloadPlan(
      {required this.tracks,
      required this.duration,
      required this.expectsAudio,
      required this.expectsVideo});
  final List<StreamTrackPlan> tracks;
  final Duration duration;
  final bool expectsAudio, expectsVideo;
}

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
    for (final track in tracks) {
      _duration(track.duration);
      if ((track.duration - duration).abs() > const Duration(seconds: 10)) {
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
    if (trimmed.startsWith('<')) return _dash(canonical, trimmed);
    _fail('Unsupported stream manifest');
  }

  Future<List<StreamTrackPlan>> _hls(Uri uri, String text, int depth,
      Set<Uri> ancestors, StreamTrackKind? kind) async {
    final lines = const LineSplitter()
        .convert(text)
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
        final attrs = _attrs(line.substring(13));
        if (attrs['TYPE'] == 'AUDIO') audio.add(attrs);
      }
      if (line.startsWith('#EXT-X-STREAM-INF:')) {
        if (i + 1 >= lines.length || lines[i + 1].startsWith('#'))
          _fail('Missing variant URI');
        variants.add((_attrs(line.substring(18)), lines[++i]));
      }
    }
    if (variants.isNotEmpty) {
      variants.sort((a, b) => (_positive(b.$1['BANDWIDTH']) ?? 0)
          .compareTo(_positive(a.$1['BANDWIDTH']) ?? 0));
      final chosen = variants.first;
      final group = chosen.$1['AUDIO'];
      final matching = audio.where((a) => a['GROUP-ID'] == group).toList();
      matching.sort((a, b) => (b['DEFAULT'] == 'YES' ? 1 : 0)
          .compareTo(a['DEFAULT'] == 'YES' ? 1 : 0));
      final external = matching.isNotEmpty ? matching.first['URI'] : null;
      if (group != null && matching.isEmpty) _fail('Missing audio rendition');
      final video = await _resolve(_uri(uri, chosen.$2), depth + 1, ancestors,
          kind: external != null ? StreamTrackKind.video : kind);
      if (external == null) {
        final audioCodec = RegExp(
                r'(?:^|,)(?:mp4a|ac-3|ec-3|opus|vorbis|flac)(?:[.,]|$)',
                caseSensitive: false)
            .hasMatch(chosen.$1['CODECS'] ?? '');
        return video
            .map((t) => StreamTrackPlan(
                kind: t.kind,
                segments: t.segments,
                mediaSequence: t.mediaSequence,
                audioDeclared:
                    t.audioDeclared || audioCodec || matching.isNotEmpty))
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
        final seconds = double.tryParse(line.substring(8).split(',').first);
        if (seconds == null || !seconds.isFinite || seconds <= 0)
          _fail('Invalid segment duration');
        duration = Duration(microseconds: (seconds * 1000000).round());
      } else if (line.startsWith('#EXT-X-BYTERANGE:')) {
        if (pendingRange != null) _fail('Missing byte range segment');
        pendingRange = line.substring(17);
      } else if (line.startsWith('#EXT-X-MAP:')) {
        final attrs = _attrs(line.substring(11));
        final mapUri = _uri(uri, _required(attrs, 'URI'));
        initialization = StreamResource(mapUri,
            range: attrs['BYTERANGE'] == null
                ? null
                : _range(attrs['BYTERANGE']!, null));
        if (key != null && key.iv == null)
          _fail('Encrypted initialization requires explicit IV');
        initializationKey = key;
      } else if (line.startsWith('#EXT-X-KEY:')) {
        final attrs = _attrs(line.substring(11));
        if (attrs['METHOD'] == 'NONE') {
          key = null;
          continue;
        }
        if (attrs['METHOD'] != 'AES-128' ||
            (attrs['KEYFORMAT'] != null && attrs['KEYFORMAT'] != 'identity')) {
          _fail('DRM or unsupported HLS encryption');
        }
        final iv = attrs['IV'];
        if (iv != null && !RegExp(r'^0[xX][0-9a-fA-F]{32}$').hasMatch(iv))
          _fail('Invalid AES IV');
        key = StreamEncryptionKey(_uri(uri, _required(attrs, 'URI')), iv: iv);
      } else if (line == '#EXT-X-DISCONTINUITY') {
        discontinuity = true;
      } else if (!line.startsWith('#')) {
        if (duration == null) _fail('Missing segment duration');
        final segmentUri = _uri(uri, line);
        final range = pendingRange == null
            ? null
            : _range(pendingRange,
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

  List<StreamTrackPlan> _dash(Uri uri, String text) {
    if (RegExp(r'<!DOCTYPE|<!ENTITY', caseSensitive: false).hasMatch(text))
      _fail('XML entities unsupported');
    XmlDocument document;
    try {
      document = XmlDocument.parse(text);
    } catch (_) {
      _fail('Invalid DASH XML');
    }
    final mpd = document.rootElement;
    if (mpd.name.local != 'MPD' ||
        (mpd.getAttribute('type') ?? 'static') != 'static')
      _fail('Live DASH unsupported');
    if (mpd.descendants
        .whereType<XmlElement>()
        .any((e) => e.name.local == 'ContentProtection'))
      _fail('DRM DASH unsupported');
    final periods = _children(mpd, 'Period');
    if (periods.length != 1)
      _fail('Multiple or missing DASH periods unsupported');
    final period = periods.single;
    if (period.getAttribute('start') != null &&
        _isoDuration(period.getAttribute('start')) != Duration.zero)
      _fail('Nonzero period start unsupported');
    final duration = _isoDuration(period.getAttribute('duration') ??
        mpd.getAttribute('mediaPresentationDuration'));
    _duration(duration);
    final base = _base(_base(uri, mpd), period);
    final choices = <StreamTrackKind, List<(XmlElement, XmlElement, Uri)>>{};
    for (final adaptation in _children(period, 'AdaptationSet')) {
      final adaptationBase = _base(base, adaptation);
      for (final representation in _children(adaptation, 'Representation')) {
        final mime = representation.getAttribute('mimeType') ??
            adaptation.getAttribute('mimeType') ??
            '';
        final content = representation.getAttribute('contentType') ??
            adaptation.getAttribute('contentType') ??
            mime.split('/').first;
        final kind = content == 'audio'
            ? StreamTrackKind.audio
            : content == 'video'
                ? StreamTrackKind.video
                : null;
        if (kind == null) continue;
        choices.putIfAbsent(kind, () => []).add((
          adaptation,
          representation,
          _base(adaptationBase, representation)
        ));
      }
    }
    if (choices.isEmpty) _fail('No supported DASH tracks');
    final tracks = <StreamTrackPlan>[];
    for (final kind in [StreamTrackKind.video, StreamTrackKind.audio]) {
      final available = choices[kind];
      if (available == null) continue;
      available.sort((a, b) => (_positive(b.$2.getAttribute('bandwidth')) ?? 0)
          .compareTo(_positive(a.$2.getAttribute('bandwidth')) ?? 0));
      final (adaptation, representation, trackBase) = available.first;
      tracks.add(_dashTrack(
          trackBase, uri, period, adaptation, representation, kind, duration));
    }
    return tracks;
  }

  StreamTrackPlan _dashTrack(
      Uri base,
      Uri manifestUri,
      XmlElement period,
      XmlElement adaptation,
      XmlElement representation,
      StreamTrackKind kind,
      Duration duration) {
    const modes = {'SegmentBase', 'SegmentTemplate', 'SegmentList'};
    final nodes = <XmlElement>[];
    String? mode;
    for (final level in [period, adaptation, representation]) {
      final entries =
          level.childElements.where((e) => modes.contains(e.name.local));
      if (entries.isEmpty) continue;
      if (entries.length != 1) _fail('Ambiguous DASH segmentation');
      final node = entries.single;
      if (mode != node.name.local) {
        if (mode != null &&
            mode != 'SegmentBase' &&
            node.name.local != 'SegmentBase') {
          _fail('Ambiguous DASH segmentation');
        }
        mode = node.name.local;
        nodes.clear();
      }
      nodes.add(node);
    }
    if (mode == null) _fail('Missing DASH segmentation');
    if (mode == 'SegmentBase') {
      return _dashBaseTrack(
          base, manifestUri, nodes, adaptation, representation, kind, duration);
    }
    final usesTemplate = mode == 'SegmentTemplate';
    final attrs = <String, String>{};
    for (final node in nodes) {
      for (final attr in node.attributes) {
        attrs[attr.name.local] = attr.value;
      }
    }
    final timescale = _positive(attrs['timescale'] ?? '1');
    final startNumber = int.tryParse(attrs['startNumber'] ?? '1');
    final offset = int.tryParse(attrs['presentationTimeOffset'] ?? '0');
    if (timescale == null ||
        startNumber == null ||
        startNumber < 0 ||
        offset == null ||
        offset < 0) _fail('Invalid DASH timescale');
    final timeline = nodes.reversed
        .expand((n) => _children(n, 'SegmentTimeline'))
        .firstOrNull;
    final timings = <(int, int)>[];
    final totalUnits = (duration.inMicroseconds * timescale / 1000000).ceil();
    if (timeline != null) {
      var time = 0;
      final entries = _children(timeline, 'S');
      for (var i = 0; i < entries.length; i++) {
        final entry = entries[i];
        final d = _positive(entry.getAttribute('d'));
        final explicit = entry.getAttribute('t');
        if (explicit != null) {
          final parsed = int.tryParse(explicit);
          if (parsed == null ||
              parsed < 0 ||
              (timings.isNotEmpty && parsed != time))
            _fail('Invalid DASH timeline');
          time = parsed;
        }
        var repeats = int.tryParse(entry.getAttribute('r') ?? '0');
        if (d == null || repeats == null || repeats < -1)
          _fail('Invalid DASH timeline');
        if (repeats == -1) {
          final next = i + 1 < entries.length
              ? int.tryParse(entries[i + 1].getAttribute('t') ?? '')
              : totalUnits + offset;
          if (next == null || next <= time) _fail('Unbounded DASH repeat');
          repeats = ((next - time) / d).ceil() - 1;
        }
        if (repeats + 1 > limits.maxSegments) _fail('Too many DASH segments');
        for (var j = 0; j <= repeats; j++) {
          if (time < offset || time >= totalUnits + offset)
            _fail('DASH timeline outside presentation');
          timings.add((time, d));
          time += d;
          if (timings.length > limits.maxSegments)
            _fail('Too many DASH segments');
        }
      }
      if (timings.isEmpty ||
          timings.first.$1 != offset ||
          time < totalUnits + offset) _fail('Incomplete DASH timeline');
    } else {
      final d = _positive(attrs['duration']);
      if (d == null) _fail('Missing DASH segment duration');
      final count = (totalUnits / d).ceil();
      if (count > limits.maxSegments) _fail('Too many DASH segments');
      for (var i = 0; i < count; i++) {
        timings.add((offset + i * d, d));
      }
    }
    StreamResource? initialization;
    final id = representation.getAttribute('id') ?? '';
    final bandwidth = representation.getAttribute('bandwidth') ?? '';
    String expand(String template, int number, int time) =>
        _template(template, id, bandwidth, number, time);
    List<XmlElement> urls = [];
    if (usesTemplate) {
      final init = attrs['initialization'];
      if (init != null)
        initialization =
            StreamResource(_uri(base, expand(init, startNumber, offset)));
    } else {
      final init = nodes.reversed
          .expand((n) => _children(n, 'Initialization'))
          .firstOrNull;
      if (init != null) {
        initialization = StreamResource(
            _uri(base, init.getAttribute('sourceURL') ?? base.toString()),
            range: _dashRange(init.getAttribute('range')));
      }
      urls = nodes.reversed
          .map((n) => _children(n, 'SegmentURL'))
          .firstWhere((l) => l.isNotEmpty, orElse: () => []);
      if (urls.length != timings.length)
        _fail('DASH segment list is incomplete');
    }
    final segments = <StreamSegment>[];
    for (var i = 0; i < timings.length; i++) {
      final (time, d) = timings[i];
      final media = usesTemplate
          ? expand(_required(attrs, 'media'), startNumber + i, time)
          : urls[i].getAttribute('media') ?? base.toString();
      if (media.isEmpty) _fail('Missing DASH media URL');
      final remaining = totalUnits + offset - time;
      segments.add(StreamSegment(_uri(base, media),
          duration: Duration(
              microseconds:
                  ((d < remaining ? d : remaining) * 1000000 / timescale)
                      .round()),
          initialization: initialization,
          range: usesTemplate
              ? null
              : _dashRange(urls[i].getAttribute('mediaRange'))));
      _count();
    }
    if (segments.isEmpty) _fail('Missing DASH segments');
    return StreamTrackPlan(kind: kind, segments: List.unmodifiable(segments));
  }

  StreamTrackPlan _dashBaseTrack(
      Uri base,
      Uri manifestUri,
      List<XmlElement> nodes,
      XmlElement adaptation,
      XmlElement representation,
      StreamTrackKind kind,
      Duration duration) {
    final audio = kind == StreamTrackKind.audio;
    final mime = representation.getAttribute('mimeType') ??
        adaptation.getAttribute('mimeType');
    if (base == manifestUri ||
        base.path.endsWith('/') ||
        (mime == null
            ? !RegExp(audio ? r'\.(mp4|m4a)$' : r'\.mp4$', caseSensitive: false)
                .hasMatch(base.path)
            : mime != (audio ? 'audio/mp4' : 'video/mp4'))) {
      _fail('Unsupported DASH SegmentBase container');
    }

    final codecs = representation.getAttribute('codecs') ??
        adaptation.getAttribute('codecs');
    final videoCodec = RegExp(r'^(avc[13]|hev1|hvc1|av01)(\.[a-z0-9]+)*$');
    final audioCodec = RegExp(r'^mp4a(\.[a-z0-9]+)*$');
    var audioDeclared = false;
    for (final value in codecs?.split(',') ?? const <String>[]) {
      final codec = value.trim().toLowerCase();
      if (audioCodec.hasMatch(codec)) {
        audioDeclared = true;
      } else if (audio || !videoCodec.hasMatch(codec)) {
        _fail('Unsupported DASH SegmentBase codec');
      }
    }

    StreamByteRange? indexRange;
    StreamResource? initialization;
    for (final node in nodes) {
      if (_children(node, 'RepresentationIndex').isNotEmpty) {
        _fail('Separate DASH representation index unsupported');
      }
      indexRange = _dashRange(node.getAttribute('indexRange')) ?? indexRange;
      final entries = _children(node, 'Initialization');
      if (entries.length > 1) _fail('Ambiguous DASH initialization');
      if (entries.isNotEmpty) {
        final entry = entries.single;
        initialization = StreamResource(
            _uri(base, entry.getAttribute('sourceURL') ?? ''),
            range: _dashRange(entry.getAttribute('range')));
      }
    }
    _count();
    return StreamTrackPlan(kind: kind, audioDeclared: audioDeclared, segments: [
      StreamSegmentBase(base,
          duration: duration,
          indexRange: indexRange,
          initialization: initialization),
    ]);
  }

  Uri _base(Uri base, XmlElement element) {
    final bases = _children(element, 'BaseURL');
    if (bases.length > 1) _fail('Multiple DASH BaseURLs unsupported');
    return bases.isEmpty ? base : _uri(base, bases.single.innerText);
  }

  List<XmlElement> _children(XmlElement element, String name) =>
      element.childElements.where((e) => e.name.local == name).toList();
  String _template(
      String template, String id, String bandwidth, int number, int time) {
    final escaped = template.replaceAll(r'$$', '\u0001');
    final result = escaped.replaceAllMapped(
        RegExp(r'\$(RepresentationID|Bandwidth|Number|Time)(?:%0(\d+)d)?\$'),
        (m) {
      final value = switch (m[1]) {
        'RepresentationID' => id,
        'Bandwidth' => bandwidth,
        'Number' => '$number',
        _ => '$time'
      };
      final width = m[2] == null ? 0 : int.parse(m[2]!);
      if (width > 20 || value.isEmpty) _fail('Invalid DASH template');
      return value.padLeft(width, '0');
    });
    if (result.contains(r'$')) _fail('Unsupported DASH template');
    return result.replaceAll('\u0001', r'$');
  }

  StreamByteRange? _dashRange(String? value) {
    if (value == null) return null;
    final match = RegExp(r'^([0-9]+)-([0-9]+)$').firstMatch(value);
    if (match == null) _fail('Invalid DASH byte range');
    final start = int.tryParse(match[1]!), end = int.tryParse(match[2]!);
    if (start == null ||
        end == null ||
        end < start ||
        end == 0x7fffffffffffffff) _fail('Invalid DASH byte range');
    return StreamByteRange(start, end - start + 1);
  }

  StreamByteRange _range(String value, int? implicitStart) {
    final parts = value.split('@');
    final length = int.tryParse(parts.first);
    final start = parts.length == 1 ? implicitStart : int.tryParse(parts[1]);
    if (parts.length > 2 ||
        length == null ||
        length <= 0 ||
        start == null ||
        start < 0) _fail('Invalid HLS byte range');
    return StreamByteRange(start, length);
  }

  Map<String, String> _attrs(String text) {
    final result = <String, String>{};
    var position = 0;
    final regex = RegExp(r'([A-Z0-9-]+)=("[^"\r\n]*"|[^,\r\n]+)(?:,|$)');
    for (final match in regex.allMatches(text)) {
      if (match.start != position) _fail('Invalid HLS attributes');
      var value = match[2]!;
      if (value.startsWith('"')) value = value.substring(1, value.length - 1);
      if (result.containsKey(match[1])) _fail('Duplicate HLS attribute');
      result[match[1]!] = value;
      position = match.end;
    }
    if (position != text.length) _fail('Invalid HLS attributes');
    return result;
  }

  String _required(Map<String, String> attrs, String key) {
    final value = attrs[key];
    if (value == null || value.isEmpty) _fail('Missing $key');
    return value;
  }

  int? _positive(String? value) {
    final n = int.tryParse(value ?? '');
    return n != null && n > 0 ? n : null;
  }

  Duration _isoDuration(String? value) {
    if (value == null) _fail('Missing finite DASH duration');
    final m = RegExp(
            r'^P(?:(\d+(?:\.\d+)?)D)?(?:T(?:(\d+(?:\.\d+)?)H)?(?:(\d+(?:\.\d+)?)M)?(?:(\d+(?:\.\d+)?)S)?)?$')
        .firstMatch(value);
    if (m == null || m.groups([1, 2, 3, 4]).every((v) => v == null))
      _fail('Invalid DASH duration');
    double n(int i) => double.tryParse(m[i] ?? '0') ?? 0;
    final seconds = n(1) * 86400 + n(2) * 3600 + n(3) * 60 + n(4);
    if (!seconds.isFinite) _fail('Invalid DASH duration');
    return Duration(microseconds: (seconds * 1000000).round());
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
