import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/ui/fixed_pages.dart';

void main() {
  test('pagination preserves every grapheme, newline and trailing space', () {
    final source = List.filled(40, '先頭\n👩‍👩‍👧‍👦がっこうe\u0301 終わり\n ').join();
    for (final scale in [1.0, 1.3, 1.8, 2.0]) {
      final pages = textPages(
        source,
        const TextStyle(fontSize: 17, height: 1.4),
        248,
        60,
        TextScaler.linear(scale),
        TextDirection.ltr,
        const Locale('ja'),
      );
      expect(pages.length, greaterThan(1));
      expect(pages.join(), source);
      expect(pages.every((p) => p.characters.isNotEmpty), true);
      final sourceClusters = source.characters.toList();
      expect(pages.expand((p) => p.characters).toList(), sourceClusters);
    }
  });
  testWidgets(
    'long text remains fixed and every page is reachable without scroll',
    (t) async {
      final source = List.filled(30, '全文を残すテキスト\n').join();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 280,
              height: 180,
              child: FixedTextPages(text: source),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final seen = StringBuffer();
      for (var i = 0; i < 300; i++) {
        expect(find.byType(Scrollable), findsNothing);
        final column = t.widget<Column>(
          find
              .descendant(
                of: find.byType(FixedTextPages),
                matching: find.byType(Column),
              )
              .first,
        );
        final pageText = (column.children.first as Expanded).child as Text;
        seen.write(pageText.data);
        final next = t.widget<IconButton>(
          find.ancestor(
            of: find.byTooltip('次のページ'),
            matching: find.byType(IconButton),
          ),
        );
        if (next.onPressed == null) break;
        await t.tap(find.byTooltip('次のページ'));
        await t.pump();
      }
      expect(seen.toString(), source);
      expect(t.takeException(), isNull);
    },
  );
}
