/// Nonempty ASCII digits with no leading zero, without parsing the ID.
bool isPositiveNumericId(String? value) =>
    value != null &&
    value.isNotEmpty &&
    value.codeUnitAt(0) != 0x30 &&
    isAsciiDigits(value);

bool isAsciiDigits(String? value) {
  if (value == null || value.isEmpty) return false;
  for (var i = 0; i < value.length; i++) {
    final unit = value.codeUnitAt(i);
    if (unit < 0x30 || unit > 0x39) return false;
  }
  return true;
}

String trimTrailingPointZero(String value) =>
    value.endsWith('.0') ? value.substring(0, value.length - 2) : value;

/// Matches Dart RegExp's \s, including line terminators and the BOM.
bool isWhitespaceChar(int codeUnit) =>
    codeUnit == 0x20 ||
    (codeUnit >= 0x09 && codeUnit <= 0x0d) ||
    codeUnit == 0xa0 ||
    codeUnit == 0x1680 ||
    (codeUnit >= 0x2000 && codeUnit <= 0x200a) ||
    codeUnit == 0x2028 ||
    codeUnit == 0x2029 ||
    codeUnit == 0x202f ||
    codeUnit == 0x205f ||
    codeUnit == 0x3000 ||
    codeUnit == 0xfeff;
