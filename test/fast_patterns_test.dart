import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/performance/fast_patterns.dart';

void main() {
  test('ASCII digits and positive IDs match their original patterns', () {
    final digits = RegExp(r'^\d+$');
    final positive = RegExp(r'^[1-9]\d*$');
    final huge = '9' * 10000;
    for (final value in <String?>[
      null,
      '',
      '0',
      '00',
      '0123',
      '1',
      '9',
      '10',
      '1234567890',
      '-1',
      '+1',
      '1.0',
      ' 1',
      '1 ',
      '1\n',
      '1\x00',
      '١٢٣',
      '१२३',
      '１２３',
      '1٢',
      '𝟙',
      huge,
      '${huge}x',
      '0$huge',
    ]) {
      expect(isAsciiDigits(value), value != null && digits.hasMatch(value));
      expect(isPositiveNumericId(value),
          value != null && positive.hasMatch(value));
    }
  });

  test('only one exact terminal .0 is removed', () {
    for (final entry in const {
      '': '',
      '0': '0',
      '.0': '',
      '0.0': '0',
      '-2.0': '-2',
      '1.00': '1.00',
      '1.01': '1.01',
      '1.0.0': '1.0',
      '1.0\n': '1.0\n',
      'text.0': 'text',
      '1.０': '1.０',
    }.entries) {
      expect(trimTrailingPointZero(entry.key), entry.value);
    }
  });

  test('whitespace agrees with Dart RegExp for every UTF-16 code unit', () {
    final whitespace = RegExp(r'\s');
    for (var unit = 0; unit <= 0xffff; unit++) {
      final expected = whitespace.hasMatch(String.fromCharCode(unit));
      if (isWhitespaceChar(unit) != expected) {
        fail(
            'Unexpected whitespace classification at U+${unit.toRadixString(16)}');
      }
    }
  });
}
