import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../settings/app_preferences_store.dart';

enum ReadingTextSize {
  system(null),
  small(.875),
  standard(1),
  large(1.2),
  extraLarge(1.45);

  const ReadingTextSize(this.factor);
  final double? factor;

  TextScaler? get scaler => factor == null ? null : TextScaler.linear(factor!);

  String label(AppLocalizations strings) => switch (this) {
        system => strings.systemDefault,
        small => strings.readingTextSmall,
        standard => strings.readingTextStandard,
        large => strings.readingTextLarge,
        extraLarge => strings.readingTextExtraLarge,
      };
}

class ReadingTextSettings extends ValueNotifier<ReadingTextSize> {
  ReadingTextSettings() : super(ReadingTextSize.system);

  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(resetOnError: false, storageNamespace: 'weibo_ui'),
    iOptions: IOSOptions(accountName: 'weibo_ui'),
  );
  static const _key = 'weibo.appearance.reading_text_size';
  late final _restored = _restore();
  Future<void> _writes = Future.value();
  bool _disposed = false;
  bool _edited = false;

  Future<void> initialize() => _restored;

  Future<void> _restore() async {
    try {
      final stored =
          await AppPreferencesStore.instance.read(_key, legacy: _storage);
      if (!_disposed && !_edited) {
        value = ReadingTextSize.values
                .where((size) => size.name == stored)
                .firstOrNull ??
            ReadingTextSize.system;
      }
    } catch (_) {
      // Use system text size when settings cannot be read.
    }
  }

  Future<void> select(ReadingTextSize size) {
    if (_disposed) return Future.value();
    _edited = true;
    value = size;
    final write = _writes.then((_) => AppPreferencesStore.instance
        .write(_key, size.name, legacy: _storage));
    _writes = write.catchError((Object _) {});
    return write;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

class ReadingTextScope extends InheritedNotifier<ReadingTextSettings> {
  const ReadingTextScope({
    super.key,
    required ReadingTextSettings settings,
    required super.child,
  }) : super(notifier: settings);

  static ReadingTextSettings? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ReadingTextScope>()?.notifier;
}
