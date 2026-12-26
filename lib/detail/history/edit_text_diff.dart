import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

@visibleForTesting
enum EditDiffOp { equal, insert, delete }

@visibleForTesting
class EditTextDiffSegment {
  const EditTextDiffSegment(this.op, this.text);
  final EditDiffOp op;
  final String text;
}

final _diffToken = RegExp(r'https?://\S+|\[[^\][\s]{1,16}\]|[A-Za-z0-9_]+');

List<String> _tokenizeForDiff(String text) {
  // Walk whole graphemes even at regex boundaries (e.g. a digit with a keycap).
  final tokens = <String>[];
  final matches = _diffToken.allMatches(text).iterator;
  var hasMatch = matches.moveNext();
  var start = 0;
  var end = 0;
  var tokenEnd = 0;
  for (final cluster in text.characters) {
    end += cluster.length;
    while (hasMatch && matches.current.start < end) {
      tokenEnd = matches.current.end;
      hasMatch = matches.moveNext();
    }
    if (end >= tokenEnd) {
      tokens.add(text.substring(start, end));
      start = end;
    }
  }
  return tokens;
}

@visibleForTesting
List<EditTextDiffSegment> computeEditTextDiff(String previous, String current) {
  if (previous == current) {
    return [
      if (current.isNotEmpty) EditTextDiffSegment(EditDiffOp.equal, current),
    ];
  }
  final a = _tokenizeForDiff(previous);
  final b = _tokenizeForDiff(current);
  var start = 0;
  while (start < a.length && start < b.length && a[start] == b[start]) {
    start++;
  }
  var endA = a.length, endB = b.length;
  while (endA > start && endB > start && a[endA - 1] == b[endB - 1]) {
    endA--;
    endB--;
  }

  final result = <EditTextDiffSegment>[];
  final buffer = StringBuffer();
  var op = EditDiffOp.equal;
  void flush() {
    if (buffer.isEmpty) return;
    result.add(EditTextDiffSegment(op, buffer.toString()));
    buffer.clear();
  }

  void append(EditDiffOp next, String value) {
    if (op != next) flush();
    op = next;
    buffer.write(value);
  }

  void appendRange(EditDiffOp next, List<String> tokens, int from, int to) {
    if (from >= to) return;
    if (op != next) flush();
    op = next;
    for (var k = from; k < to; k++) {
      buffer.write(tokens[k]);
    }
  }

  appendRange(EditDiffOp.equal, a, 0, start);
  final m = endA - start, n = endB - start;
  if (m == 0 || n == 0 || m * n > 400000) {
    appendRange(EditDiffOp.delete, a, start, endA);
    appendRange(EditDiffOp.insert, b, start, endB);
  } else {
    // Suffix LCS lengths. A flat table bounds allocations for very skewed inputs.
    final stride = n + 1;
    final lengths = Uint32List((m + 1) * stride);
    for (var i = m - 1; i >= 0; i--) {
      for (var j = n - 1; j >= 0; j--) {
        final k = i * stride + j;
        final down = lengths[k + stride], right = lengths[k + 1];
        lengths[k] = a[start + i] == b[start + j]
            ? 1 + lengths[k + stride + 1]
            : (down >= right ? down : right);
      }
    }
    var i = 0, j = 0;
    while (i < m || j < n) {
      final k = i * stride + j;
      if (i < m && j < n && a[start + i] == b[start + j]) {
        append(EditDiffOp.equal, a[start + i++]);
        j++;
      } else if (j == n || (i < m && lengths[k + stride] >= lengths[k + 1])) {
        append(EditDiffOp.delete, a[start + i++]);
      } else {
        append(EditDiffOp.insert, b[start + j++]);
      }
    }
  }
  appendRange(EditDiffOp.equal, a, endA, a.length);
  flush();
  return result;
}
