import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/ui/app.dart';

import 'theme_test.dart' show ThemeStore, PreviewAds;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CharacterCatalog catalog;
  setUpAll(() async {
    catalog = CharacterCatalog(
      jsonMap(
        jsonDecode(await rootBundle.loadString('assets/characters.json')),
      ),
    );
    if (Platform.isMacOS) {
      final font = Directory('/System/Library/Fonts').listSync().firstWhere(
        (f) => f.path.contains(' W3.ttc') && f.path.contains('角'),
      );
      final bytes = ByteData.sublistView(await File(font.path).readAsBytes());
      for (final family in ['Roboto', 'Ahem']) {
        await (FontLoader(family)..addFont(Future.value(bytes))).load();
      }
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  Finder item(String type, String date) =>
      find.byKey(ValueKey('calendar-$type-$date'));
  for (final small in [false, true]) {
    testWidgets(
      'calendar midpoint, full cell, final 100 and fixed footer small=$small',
      (t) async {
        t.view.physicalSize = small
            ? const Size(320, 568)
            : const Size(394, 854);
        t.view.devicePixelRatio = 1;
        final padding = FakeViewPadding(
          top: small ? 20 : 58,
          bottom: small ? 0 : 34,
        );
        t.view.padding = padding;
        t.view.viewPadding = padding;
        t.platformDispatcher.textScaleFactorTestValue = small ? 1.3 : 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPadding);
        addTearDown(t.view.resetViewPadding);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final store = ThemeStore();
        final sample = store.state.entries.values.single;
        store.current = store.state.copy(
          entries: {
            for (final date in ['2026-12-17', '2026-12-18', '2026-08-31'])
              date: DiaryEntry({
                ...sample.fields,
                'id': date,
                'targetDate': date,
                'score': date.endsWith('31') ? 100 : 50,
                'content': date.endsWith('17') ? '' : '本文',
              }),
          },
        );
        await t.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('capture'),
            child: DiaryApp(
              store: store,
              catalog: catalog,
              ads: PreviewAds(store),
              clock: () => DateTime(2026, 12, 19, 12),
            ),
          ),
        );
        await t.pumpAndSettle();
        await t.tap(find.text('カレンダー').last);
        await t.pumpAndSettle();
        final nav = t.getRect(find.byType(NavigationBar));
        final ad = t.getRect(find.byKey(const ValueKey('diary-banner-slot')));
        Future<void> reveal(String date) async {
          for (var i = 0; i < 6 && item('cell', date).evaluate().isEmpty; i++) {
            await t.tap(find.byTooltip('次のページ').last);
            await t.pumpAndSettle();
          }
        }

        await reveal('2026-12-17');
        final cell = t.getRect(item('cell', '2026-12-17'));
        final y = t.getCenter(item('date', '2026-12-17')).dy;
        expect(y, closeTo(cell.center.dy - 9 * (small ? 1.3 : 1), .01));
        final score = t.getCenter(item('score', '2026-12-17')).dy;
        expect(score, closeTo(y + cell.height / 2, .01));
        expect(t.getRect(item('cell', '2026-12-19')).height, cell.height);
        expect(find.byType(Scrollable), findsNothing);
        if (!small) {
          expect(
            score,
            closeTo((y + t.getCenter(item('date', '2026-12-24')).dy) / 2, .01),
          );
          final dir = Platform.environment['CALENDAR_QA'];
          if (dir != null) {
            final boundary = t.renderObject<RenderRepaintBoundary>(
              find.byKey(const ValueKey('capture')),
            );
            await t.runAsync(() async {
              final image = await boundary.toImage(pixelRatio: 2);
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File('$dir/december.png')
                  .writeAsBytes(bytes!.buffer.asUint8List());
              image.dispose();
            });
          }
          await t.tap(item('cell', '2026-12-24'));
          await t.pumpAndSettle();
          expect(find.byType(DiaryEditor), findsNothing);
          expect(find.byType(SavedDiaryView), findsNothing);
        }
        await t.tapAt(
          t.getTopLeft(item('cell', '2026-12-16')) + const Offset(2, 2),
        );
        await t.pumpAndSettle();
        expect(
          t.widget<DiaryEditor>(find.byType(DiaryEditor)).date,
          '2026-12-16',
        );
        await t.tap(find.text('カレンダー').last);
        await t.pumpAndSettle();
        for (var i = 0; i < 4; i++) {
          await t.tap(find.byTooltip('前の月'));
          await t.pumpAndSettle();
        }
        await reveal('2026-08-31');
        final last = t.getRect(item('cell', '2026-08-31'));
        final text = item('score', '2026-08-31');
        expect(t.widget<Text>(text).data, '100点');
        expect(t.getBottomRight(text).dy, lessThanOrEqualTo(last.bottom + .01));
        expect(t.getTopLeft(text).dx, greaterThanOrEqualTo(last.left - .01));
        expect(last.bottom, lessThanOrEqualTo(nav.top));
        expect(t.getRect(find.byType(NavigationBar)), nav);
        expect(t.getRect(find.byKey(const ValueKey('diary-banner-slot'))), ad);
        await t.tapAt(last.bottomRight - const Offset(2, 2));
        await t.pumpAndSettle();
        expect(
          t.widget<SavedDiaryView>(find.byType(SavedDiaryView)).entry.score,
          100,
        );
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
