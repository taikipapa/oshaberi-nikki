import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/domain/japan_holidays.dart';
import 'package:oshaberi_nikki/domain/ui_theme.dart';
import 'package:oshaberi_nikki/ui/theme.dart';
import 'package:oshaberi_nikki/ui/theme_catalog.dart';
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
  testWidgets(
    'title reads local month at tap time and leaves this month untouched',
    (t) async {
      var now = DateTime(2026, 12, 31, 23, 59);
      DateTime? analyzed;
      await t.pumpWidget(
        MaterialApp(
          home: DiaryCalendar(
            entries: const {},
            clock: () => now.toUtc(),
            onAnalysis: (value) => analyzed = value,
            onDate: (_) async => fail('title must not open a diary'),
          ),
        ),
      );
      final title = find.text('カレンダー');
      final rect = t.getRect(title);
      final grid = find.byKey(const ValueKey('calendar-grid'));
      Future<void> noChange() async {
        final original = t.widget(grid);
        await t.tap(title);
        await t.pump();
        expect(t.widget(grid), same(original));
        expect(t.binding.hasScheduledFrame, isFalse);
      }

      await noChange();
      await t.tap(find.byTooltip('次の月'));
      await t.pumpAndSettle();
      expect(find.text('2027年1月'), findsOneWidget);
      await t.tap(find.text('2027年1月'));
      await t.pumpAndSettle();
      expect(find.text('2027年1月'), findsOneWidget);
      await t.tap(title);
      await t.pumpAndSettle();
      expect(find.text('2026年12月'), findsOneWidget);
      now = DateTime(2027, 1, 1, 0, 1);
      await t.tap(title);
      await t.pumpAndSettle();
      expect(find.text('2027年1月'), findsOneWidget);
      await noChange();
      await t.tap(find.byTooltip('前の月'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('calendar-analysis')));
      await t.pumpAndSettle();
      expect(analyzed, DateTime(2026, 12));
      await t.drag(title, const Offset(-140, 0));
      await t.pumpAndSettle();
      expect(find.text('2027年1月'), findsOneWidget);
      expect(t.getRect(title), rect);
      now = DateTime(2027, 1, 2);
      await noChange();
      expect(analyzed, DateTime(2026, 12));
    },
  );

  Finder item(String type, String date) =>
      find.byKey(ValueKey('calendar-$type-$date'));
  test(
    'future date ink has reduced contrast and remains readable across palettes',
    () {
      for (final palette in themeBases.values) {
        final surface = Color(palette.first);
        for (final day in [1, 6, 7]) {
          final base = calendarInk(day, surface) ?? uiForeground(surface);
          final muted = futureCalendarInk(base, surface);
          expect(uiContrast(muted, surface), greaterThanOrEqualTo(3.5));
          expect(
            uiContrast(muted, surface),
            lessThan(uiContrast(base, surface)),
          );
          if (day == 6) expect(muted.b, greaterThan(muted.r));
          if (day == 7) expect(muted.r, greaterThan(muted.b));
        }
      }
    },
  );
  test(
    'Cabinet Office holidays, substitutes, bridge days and special moves',
    () {
      for (final date in [
        '1955-01-01',
        '2019-04-30',
        '2019-05-01',
        '2021-08-09',
        '2026-05-06',
        '2026-09-22',
        '2027-11-23',
      ]) {
        expect(isJapanHoliday(DateTime.parse(date)), isTrue, reason: date);
      }
      for (final date in ['2021-07-19', '2026-12-23', '2026-09-24']) {
        expect(isJapanHoliday(DateTime.parse(date)), isFalse, reason: date);
      }
    },
  );
  test(
    'red takes priority over blue and both contrast on all theme surfaces',
    () {
      for (final kind in <UiThemeKind?>[null, ...UiThemeKind.values]) {
        final theme = DiaryTheme.forKind(kind);
        for (final bg in [
          theme.scaffoldBackgroundColor,
          theme.extension<DiaryColours>()!.selected,
        ]) {
          final red = calendarInk(7, bg)!, blue = calendarInk(6, bg)!;
          expect(red.r, greaterThan(red.b));
          expect(blue.b, greaterThan(blue.r));
          expect(calendarInk(6, bg, holiday: true), red);
          for (final ink in [red, blue]) {
            expect(
              uiContrast(ink, bg),
              greaterThanOrEqualTo(4.5),
              reason: '$kind',
            );
          }
        }
      }
    },
  );
  test('holiday names distinguish legal categories', () {
    for (final e in const {
      '1987-05-04': '振替休日',
      '1988-05-04': '国民の休日',
      '2019-04-30': '国民の休日',
      '2019-05-01': '天皇の即位の日',
      '2026-05-06': '振替休日',
      '2026-09-22': '国民の休日',
    }.entries) {
      expect(japanHolidayName(DateTime.parse(e.key)), e.value);
    }
    expect(japanHolidayName(DateTime(2026, 5, 10)), isNull);
  });
  testWidgets(
    'six-week May keeps enlarged holiday between date and 100 points',
    (t) async {
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      const d = '2026-05-06';
      final entry = DiaryEntry({
        ...ThemeStore().state.entries.values.single.fields,
        'id': d,
        'targetDate': d,
        'score': 100,
      });
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DiaryCalendar(
              entries: {d: entry},
              clock: () => DateTime(2026, 5, 31),
              onDate: (_) async {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final title = item('holiday', d);
      expect(t.widget<Text>(title).data, '振替休日');
      expect(item('holiday', '2026-05-10'), findsNothing);
      expect(
        t.getTopLeft(title).dy,
        greaterThanOrEqualTo(t.getBottomRight(item('date', d)).dy - .01),
      );
      expect(
        t.getBottomRight(title).dy,
        lessThanOrEqualTo(t.getTopLeft(item('score', d)).dy + .01),
      );
      expect(
        t.getCenter(title).dx,
        closeTo(t.getCenter(item('score', d)).dx, .01),
      );
    },
  );
  testWidgets('long holiday name accessible without opening the entry', (
    t,
  ) async {
    t.view.physicalSize = const Size(320, 568);
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final taps = <String>[];
    const date = '2019-10-22';
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DiaryCalendar(
            entries: const {},
            clock: () => DateTime(2019, 10, 31),
            onDate: (d) async => taps.add(d),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.longPress(item('holiday', date));
    await t.pump(const Duration(milliseconds: 200));
    expect(find.text('即位礼正殿の儀の行われる日'), findsOneWidget);
    expect(taps, isEmpty);
    Tooltip.dismissAllToolTips();
    await t.pumpAndSettle();
    await t.tap(item('holiday', date));
    await t.pumpAndSettle();
    expect(taps, [date]);
  });
  testWidgets(
    'one pixel above and below day boundary opens the matching date',
    (t) async {
      final taps = <String>[];
      await t.pumpWidget(
        MaterialApp(
          home: DiaryCalendar(
            entries: const {},
            clock: () => DateTime(2026, 12, 31),
            onDate: (date) async => taps.add(date),
          ),
        ),
      );
      await t.pumpAndSettle();
      final a = t.getRect(item('cell', '2026-12-17'));
      final b = t.getRect(item('cell', '2026-12-24'));
      expect(a.bottom, closeTo(b.top, .01));
      for (final dy in [-1.0, 1.0]) {
        await t.tapAt(b.topCenter + Offset(0, dy));
        await t.pumpAndSettle();
      }
      expect(taps, ['2026-12-17', '2026-12-24']);
    },
  );
  testWidgets(
    'Saturday holiday overrides Saturday blue even for future dates',
    (t) async {
      await t.pumpWidget(
        MaterialApp(
          home: DiaryCalendar(
            entries: const {},
            clock: () => DateTime(2024, 2, 1),
            onDate: (_) => fail('future date'),
          ),
        ),
      );
      await t.pumpAndSettle();
      Color? ink(String date) =>
          t.widget<Text>(item('date', date)).style?.color;
      expect(
        ink('2024-02-10'),
        isNot(t.widget<Text>(find.text('土')).style!.color),
      );
      expect(
        ink('2024-02-12'),
        isNot(t.widget<Text>(find.text('日')).style!.color),
      );
      await t.tap(find.byTooltip('次の月'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('次の月'));
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('次の月'));
      await t.pumpAndSettle();
      expect(
        ink('2024-05-04'),
        isNot(t.widget<Text>(find.text('日')).style!.color),
      );
      await t.tap(item('cell', '2024-05-04'));
      await t.pumpAndSettle();
    },
  );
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
            for (final date in [
              '2026-12-17',
              '2026-12-18',
              '2026-09-22',
              '2026-08-31',
            ])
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
        if (!small) {
          final title = find.text('2026年12月');
          final header = t.getCenter(title);
          final blank = Offset(
            t.getCenter(find.text('日').first).dx,
            t.getCenter(item('date', '2026-12-01')).dy,
          );
          for (final origin in [
            header,
            t.getCenter(find.text('カレンダー').first),
            t.getCenter(find.text('水').first),
            blank,
            t.getCenter(item('date', '2026-12-16')),
            t.getCenter(item('score', '2026-12-17')),
          ]) {
            final right = origin == blank;
            await t.dragFrom(origin, Offset(right ? 240 : -240, 0));
            await t.pumpAndSettle();
            expect(find.text(right ? '2026年11月' : '2027年1月'), findsOneWidget);
            expect(find.byType(DiaryEditor), findsNothing);
            expect(find.byType(SavedDiaryView), findsNothing);
            await t.dragFrom(header, Offset(right ? -100 : 100, 0));
            await t.pumpAndSettle();
            expect(title, findsOneWidget);
          }
          for (final delta in [const Offset(35, 0), const Offset(-65, 140)]) {
            await t.dragFrom(header, delta);
            await t.pumpAndSettle();
            expect(title, findsOneWidget);
          }
          final gesture = await t.startGesture(header);
          await gesture.moveBy(const Offset(-100, 0));
          await gesture.cancel();
          await t.pumpAndSettle();
          expect(title, findsOneWidget);
          for (final footer in [
            find.byType(NavigationBar),
            find.byKey(const ValueKey('diary-banner-slot')),
          ]) {
            await t.dragFrom(t.getCenter(footer), const Offset(-120, 0));
            await t.pumpAndSettle();
            expect(title, findsOneWidget);
          }
        }
        await t.drag(find.text("2026年12月"), const Offset(100, 0));
        await t.pumpAndSettle();
        expect(find.text("2026年11月"), findsOneWidget);
        await t.tap(find.byTooltip("次の月"));
        await t.pumpAndSettle();
        expect(find.text("2026年12月"), findsOneWidget);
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
        expect(y, closeTo(cell.top + 3 + 9 * (small ? 1.3 : 1), .01));
        final score = t.getCenter(item('score', '2026-12-17')).dy;
        expect(score, closeTo(y + cell.height / 2, .01));
        expect(t.getRect(item('cell', '2026-12-19')).height, cell.height);
        expect(find.byType(Scrollable), findsNothing);
        if (!small) {
          expect(
            score,
            closeTo((y + t.getCenter(item('date', '2026-12-24')).dy) / 2, .01),
          );
          expect(
            t.widget<Text>(item('date', '2026-12-19')).style!.color,
            t.widget<Text>(find.text('土').first).style!.color,
          );
          expect(
            t.widget<Text>(item('date', '2026-12-20')).style!.color,
            isNot(t.widget<Text>(find.text('日').first).style!.color),
          );
          Future<void> capture(String name) async {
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
                await File('$dir/$name.png')
                    .writeAsBytes(bytes!.buffer.asUint8List());
                image.dispose();
              });
            }
          }

          final scoreInk = t
              .widget<Text>(item('score', '2026-12-17'))
              .style!
              .color;
          await capture('december');
          for (var i = 0; i < 3; i++) {
            await t.tap(find.byTooltip('前の月'));
            await t.pumpAndSettle();
          }
          for (final day in [21, 22, 23]) {
            expect(
              t.widget<Text>(item('date', '2026-09-$day')).style!.color,
              t.widget<Text>(find.text('日').first).style!.color,
            );
          }
          expect(
            t.widget<Text>(item('score', '2026-09-22')).style!.color,
            scoreInk,
          );
          const holidayDate = '2026-09-22';
          final title = item('holiday', holidayDate);
          expect(
            t.widget<Text>(title).style!.color,
            t.widget<Text>(item('date', holidayDate)).style!.color,
          );
          expect(
            t.getTopLeft(title).dy,
            greaterThanOrEqualTo(
              t.getBottomRight(item('date', holidayDate)).dy - .01,
            ),
          );
          expect(
            t.getBottomRight(title).dy,
            lessThanOrEqualTo(
              t.getTopLeft(item('score', holidayDate)).dy + .01,
            ),
          );
          await capture('september');
          for (var i = 0; i < 3; i++) {
            await t.tap(find.byTooltip('次の月'));
            await t.pumpAndSettle();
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
