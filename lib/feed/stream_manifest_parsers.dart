import 'package:xml/xml.dart';

import '../performance/fast_patterns.dart';

final _xmlEntities = RegExp(r'<!DOCTYPE|<!ENTITY', caseSensitive: false);
final _dashAudioContainer = RegExp(r'\.(mp4|m4a)$', caseSensitive: false);
final _dashVideoContainer = RegExp(r'\.mp4$', caseSensitive: false);
final _dashVideoCodec = RegExp(r'^(avc[13]|hev1|hvc1|av01)(\.[a-z0-9]+)*$');
final _dashAudioCodec = RegExp(r'^mp4a(\.[a-z0-9]+)*$');
final _dashTemplateToken =
    RegExp(r'\$(RepresentationID|Bandwidth|Number|Time)(?:%0(\d+)d)?\$');
final _hlsAttribute = RegExp(r'([A-Z0-9-]+)=("[^"\r\n]*"|[^,\r\n]+)(?:,|$)');
final _isoDurationPattern = RegExp(
    r'^P(?:(\d+(?:\.\d+)?)D)?(?:T(?:(\d+(?:\.\d+)?)H)?(?:(\d+(?:\.\d+)?)M)?(?:(\d+(?:\.\d+)?)S)?)?$');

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
  Duration get duration {
    var micros = 0;
    for (final segment in segments) {
      micros += segment.duration.inMicroseconds;
    }
    return Duration(microseconds: micros);
  }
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

/// Resolves DASH tracks using the caller's URI and presentation limits.
class DashManifestParser {
  DashManifestParser(this.limits, this._uri, this._duration, this._count);

  final StreamManifestLimits limits;
  final Uri Function(Uri, String) _uri;
  final void Function(Duration) _duration;
  final void Function() _count;

  List<StreamTrackPlan> parse(Uri uri, String text) {
    if (_xmlEntities.hasMatch(text)) _fail('XML entities unsupported');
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
    for (final kind in const [StreamTrackKind.video, StreamTrackKind.audio]) {
      final available = choices[kind];
      if (available == null) continue;
      available.sort((a, b) =>
          (positiveManifestInt(b.$2.getAttribute('bandwidth')) ?? 0).compareTo(
              positiveManifestInt(a.$2.getAttribute('bandwidth')) ?? 0));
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
    final timescale = positiveManifestInt(attrs['timescale'] ?? '1');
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
      final entries = _children(timeline, 'S').toList(growable: false);
      for (var i = 0; i < entries.length; i++) {
        final entry = entries[i];
        final d = positiveManifestInt(entry.getAttribute('d'));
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
      final d = positiveManifestInt(attrs['duration']);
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
    List<XmlElement> urls = const [];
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
          .firstWhere((l) => l.isNotEmpty, orElse: () => const <XmlElement>[])
          .toList(growable: false);
      if (urls.length != timings.length)
        _fail('DASH segment list is incomplete');
    }
    final segments = <StreamSegment>[];
    for (var i = 0; i < timings.length; i++) {
      final (time, d) = timings[i];
      final media = usesTemplate
          ? expand(
              requiredManifestAttribute(attrs, 'media'), startNumber + i, time)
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
            ? !(audio ? _dashAudioContainer : _dashVideoContainer)
                .hasMatch(base.path)
            : mime != (audio ? 'audio/mp4' : 'video/mp4'))) {
      _fail('Unsupported DASH SegmentBase container');
    }

    final codecs = representation.getAttribute('codecs') ??
        adaptation.getAttribute('codecs');
    final videoCodec = _dashVideoCodec;
    final audioCodec = _dashAudioCodec;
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
      final entry = _optionalChild(
          node, 'Initialization', 'Ambiguous DASH initialization');
      if (entry != null) {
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
    final child = _optionalChild(
        element, 'BaseURL', 'Multiple DASH BaseURLs unsupported');
    return child == null ? base : _uri(base, child.innerText);
  }

  XmlElement? _optionalChild(XmlElement element, String name, String error) {
    XmlElement? result;
    for (final child in element.childElements) {
      if (child.name.local != name) continue;
      if (result != null) _fail(error);
      result = child;
    }
    return result;
  }

  Iterable<XmlElement> _children(XmlElement element, String name) =>
      element.childElements.where((e) => e.name.local == name);
  String _template(
      String template, String id, String bandwidth, int number, int time) {
    final escaped = template.replaceAll(r'$$', '\u0001');
    final result = escaped.replaceAllMapped(_dashTemplateToken, (m) {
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
    final parts = value.split('-');
    if (parts.length != 2 ||
        !isAsciiDigits(parts[0]) ||
        !isAsciiDigits(parts[1])) {
      _fail('Invalid DASH byte range');
    }
    final start = int.tryParse(parts[0]), end = int.tryParse(parts[1]);
    if (start == null ||
        end == null ||
        end < start ||
        end == 0x7fffffffffffffff) _fail('Invalid DASH byte range');
    return StreamByteRange(start, end - start + 1);
  }
}

StreamByteRange parseHlsRange(String value, int? implicitStart) {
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

Map<String, String> parseHlsAttributes(String text) {
  final result = <String, String>{};
  var position = 0;
  for (final match in _hlsAttribute.allMatches(text)) {
    if (match.start != position) _fail('Invalid HLS attributes');
    var value = match[2]!;
    if (value.startsWith('"')) value = value.substring(1, value.length - 1);
    final name = match[1]!;
    if (result.containsKey(name)) _fail('Duplicate HLS attribute');
    result[name] = value;
    position = match.end;
  }
  if (position != text.length) _fail('Invalid HLS attributes');
  return result;
}

String requiredManifestAttribute(Map<String, String> attrs, String key) {
  final value = attrs[key];
  if (value == null || value.isEmpty) _fail('Missing $key');
  return value;
}

int? positiveManifestInt(String? value) {
  final n = int.tryParse(value ?? '');
  return n != null && n > 0 ? n : null;
}

Duration _isoDuration(String? value) {
  if (value == null) _fail('Missing finite DASH duration');
  final m = _isoDurationPattern.firstMatch(value);
  if (m == null || m.groups([1, 2, 3, 4]).every((v) => v == null))
    _fail('Invalid DASH duration');
  double n(int i) => double.tryParse(m[i] ?? '0') ?? 0;
  final seconds = n(1) * 86400 + n(2) * 3600 + n(3) * 60 + n(4);
  if (!seconds.isFinite) _fail('Invalid DASH duration');
  return Duration(microseconds: (seconds * 1000000).round());
}

Never _fail(String reason) => throw FormatException(reason);
