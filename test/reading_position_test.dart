import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutterweibo/reading/reading_position.dart';

void main() {
  testWidgets(
      'variable-height lazy rows restore identity and offset after insertions and deletion',
      (tester) async {
    final reading = ReadingViewport();
    final scroll = ScrollController();
    var ids = List.generate(100, (i) => '$i');
    double height(String id) => 60 + int.parse(id) % 5 * 35;
    late StateSetter rebuild;
    await tester.pumpWidget(
        MaterialApp(home: StatefulBuilder(builder: (context, setState) {
      rebuild = setState;
      return ListView.builder(
          controller: scroll,
          itemCount: ids.length,
          itemBuilder: (_, i) => reading.item(ids[i],
              SizedBox(height: height(ids[i]), child: Text('row ${ids[i]}'))));
    })));
    scroll.jumpTo(ids.take(50).fold<double>(0, (v, id) => v + height(id)) + 17);
    await tester.pumpAndSettle();
    final saved = reading.capture(scroll, ids)!;
    expect(saved.id, '50');
    expect(saved.leading, closeTo(-17, 1));
    rebuild(() => ids = [...List.generate(15, (i) => '${100 + i}'), ...ids]);
    await tester.pumpAndSettle();
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    bool? restored;
    reading
        .restore(saved, scroll, ids, isCurrent: () => true)
        .then((v) => restored = v);
    await tester.pumpAndSettle();
    expect(restored, isTrue);
    expect(reading.capture(scroll, ids)!.id, '50');
    expect(reading.capture(scroll, ids)!.leading, closeTo(-17, 1));
    rebuild(() => ids.remove('50'));
    await tester.pumpAndSettle();
    scroll.jumpTo(0);
    restored = null;
    reading
        .restore(saved, scroll, ids, isCurrent: () => true)
        .then((v) => restored = v);
    await tester.pumpAndSettle();
    expect(restored, isTrue);
    expect(reading.capture(scroll, ids)!.id, '51');
    expect(reading.capture(scroll, ids)!.leading, closeTo(-17, 1));
    final before = scroll.offset;
    restored = null;
    reading
        .restore(saved, scroll, ids, isCurrent: () => false)
        .then((v) => restored = v);
    await tester.pumpAndSettle();
    expect(restored, isFalse);
    expect(scroll.offset, before);
    await tester.pumpWidget(const SizedBox.shrink());
    scroll.dispose();
  });
  testWidgets('grid restores the same tile when the column count changes',
      (tester) async {
    final reading = ReadingViewport(), scroll = ScrollController();
    final ids = List.generate(300, (i) => '$i');
    var columns = 1;
    late StateSetter rebuild;
    await tester
        .pumpWidget(MaterialApp(home: StatefulBuilder(builder: (_, update) {
      rebuild = update;
      return GridView.builder(
          controller: scroll,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: columns, mainAxisExtent: 100),
          itemCount: ids.length,
          itemBuilder: (_, i) => reading.item(ids[i], Text('tile ${ids[i]}')));
    })));
    scroll.jumpTo(15000 + 17);
    await tester.pumpAndSettle();
    final saved = reading.capture(scroll, ids)!;
    expect(saved.id, '150');
    rebuild(() => columns = 3);
    await tester.pumpAndSettle();
    scroll.jumpTo(0);
    bool? restored;
    reading
        .restore(saved, scroll, ids, isCurrent: () => true)
        .then((v) => restored = v);
    await tester.pumpAndSettle();
    expect(restored, isTrue);
    expect(reading.capture(scroll, ids)!.id, '150');
    expect(reading.capture(scroll, ids)!.leading, closeTo(-17, 1));
    await tester.pumpWidget(const SizedBox.shrink());
    scroll.dispose();
  });
}
