import '../../performance/fast_patterns.dart';

/// Zero-allocation equivalent of `RegExp(r'^[1-9]\d*$')` for ASCII digits.
bool isPositiveDecimalId(String value) => isPositiveNumericId(value);
