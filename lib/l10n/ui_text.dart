import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_text.dart';
import '../performance/fast_patterns.dart';
import 'app_localizations.dart';
import 'copy.dart';
import 'legacy_copy.dart';

export 'copy.dart';

String translateUi(Object source, Locale locale,
        [List<Object?> args = const []]) =>
    resolveCopy(source, lookupAppLocalizations(locale), args);

String resolveCopy(Object source, AppLocalizations strings,
    [List<Object?> args = const []]) {
  if (source is CopyMessage) return source.resolve(strings);
  final key = source is Copy ? source : legacyCopy[source];
  return key == null ? source.toString() : key.resolve(strings, args);
}

String ui(BuildContext context, Object source,
        [List<Object?> args = const []]) =>
    resolveCopy(
        source,
        AppLocalizations.of(context) ??
            lookupAppLocalizations(
                Localizations.maybeLocaleOf(context) ?? const Locale('zh')),
        args);

/// Explicit system-text widget, so const callers rebuild on locale changes
/// without recreating routes, scroll controllers, or authenticated sessions.
class UiText extends StatelessWidget {
  const UiText(this.source,
      {super.key,
      this.args = const [],
      this.style,
      this.textAlign,
      this.maxLines,
      this.overflow,
      this.softWrap,
      this.textScaler});
  final Object source;
  final List<Object?> args;
  final TextStyle? style;
  final TextAlign? textAlign;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool? softWrap;
  final TextScaler? textScaler;
  @override
  Widget build(BuildContext context) => SafeEmojiText(ui(context, source, args),
      style: style,
      textAlign: textAlign,
      maxLines: maxLines,
      overflow: overflow,
      softWrap: softWrap,
      textScaler: textScaler);
}

final RegExp _cjkCountPattern = RegExp(r'^(\d+(?:\.\d+)?)(万|亿)$');
const List<(int, String)> _countUnits = [
  (1000000000, 'B'),
  (1000000, 'M'),
  (1000, 'K'),
];

String uiCount(BuildContext context, Object? value) {
  final raw = '${value ?? '—'}';
  if ((Localizations.maybeLocaleOf(context)?.languageCode ?? 'zh') == 'zh')
    return raw;
  final match = _cjkCountPattern.firstMatch(raw);
  final number = match == null
      ? num.tryParse(raw)
      : num.parse(match[1]!) * (match[2] == '万' ? 10000 : 100000000);
  if (number == null) return raw;
  for (final unit in _countUnits) {
    if (number >= unit.$1) {
      final text = (number / unit.$1).toStringAsFixed(1);
      return '${trimTrailingPointZero(text)}${unit.$2}';
    }
  }
  return number.toString();
}
