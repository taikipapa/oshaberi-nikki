import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/data/diary_store.dart';
import 'package:oshaberi_nikki/domain/japan_holidays.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/domain/monthly_scores.dart';
import 'package:oshaberi_nikki/ui/app.dart';

import 'billing_fixture.dart' show verifiedMembership;
import 'fixtures.dart';
import 'theme_test.dart' show PreviewAds, ThemeStore;

DiaryEntry record(
  String date,
  int score, [
  String text = '',
  int version = 1,
]) => DiaryEntry({
  'id': 'day-$date',
  'targetDate': date,
  'score': score,
  'content': text,
  'createdAt': '${date}T09:00:00.000Z',
  'updatedAt':
      '${date}T10:${(version ~/ 60 % 60).toString().padLeft(2, '0')}:${(version % 60).toString().padLeft(2, '0')}.000Z',
});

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
      await (FontLoader('Roboto')..addFont(Future.value(bytes))).load();
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  const texts = [
    '',
    '海まで散歩した。\n夕焼けがきれいだった😊',
    '  前後の空白も そのまま  ',
    '引用"と\\と{括弧}と👨‍👩‍👧',
  ];
  for (final seed in [1, 2, 3]) {
    test(
      'two years of random writing, editing and deleting seed=$seed',
      () async {
        final random = Random(seed);
        final root = await Directory.systemTemp.createTemp('diary-sim-');
        addTearDown(() => root.delete(recursive: true));
        final folder = Directory('${root.path}/store');
        var store = DiaryStore(folder, FakeLegacy({}));
        await store.open();
        final model = <String, DiaryEntry>{};
        var day = DateTime.utc(2027, 2, 20), version = 0;
        for (var step = 0; step < 260; step++) {
          day = day.add(Duration(days: 1 + random.nextInt(5)));
          final past = day.subtract(Duration(days: random.nextInt(40)));
          final date = dateKey(random.nextInt(4) == 0 ? past : day);
          final old = model[date];
          if (old != null && random.nextBool()) {
            await store.delete(date, old.updatedAt);
            model.remove(date);
          } else {
            final entry = record(
              date,
              [0, 100, random.nextInt(101)][random.nextInt(3)],
              texts[random.nextInt(texts.length)],
              ++version,
            );
            await store.save(entry, expectedUpdatedAt: old?.updatedAt);
            model[date] = entry;
          }
          if (random.nextInt(12) == 0) {
            store = DiaryStore(folder, FakeLegacy({}));
            await store.open();
          }
          expect(
            {
              for (final e in store.state.entries.entries)
                e.key: e.value.fields,
            },
            {for (final e in model.entries) e.key: e.value.fields},
          );
        }
        for (var m = 0; m < 36; m++) {
          final month = DateTime(2027, 1 + m);
          final scores = MonthlyScores(month, store.state.entries, day);
          final expected = [
            for (final e in model.values)
              if (e.date.startsWith(dateKey(month).substring(0, 7)) &&
                  e.date.compareTo(dateKey(day)) <= 0)
                e,
          ]..sort((a, b) => a.date.compareTo(b.date));
          expect(scores.byDay.values, expected.map((e) => e.score));
          if (expected.isEmpty) continue;
          double mean(Iterable<DiaryEntry> list) =>
              (list.fold(0, (s, e) => s + e.score) / list.length)
                  .roundToDouble();
          for (var w = 0; w < 7; w++) {
            final same = expected.where(
              (e) => DateTime.parse(e.date).weekday % 7 == w,
            );
            expect(scores.means[w], same.isEmpty ? null : mean(same));
          }
          bool off(DiaryEntry e) {
            final d = DateTime.parse(e.date);
            return d.weekday > 5 || isJapanHoliday(d);
          }

          final rest = expected.where(off),
              work = expected.where((e) => !off(e));
          expect(scores.comparison, [
            work.isEmpty ? null : mean(work),
            rest.isEmpty ? null : mean(rest),
          ]);
        }
      },
    );
  }

  final months = <String, (DateTime, Map<int, int>)>{
    'full-wave': (
      DateTime(2026, 12),
      {for (var d = 1; d <= 31; d++) d: 50 + (45 * sin(d / 3)).round()},
    ),
    'all-100': (DateTime(2026, 12), {for (var d = 1; d <= 31; d++) d: 100}),
    'all-0': (DateTime(2026, 12), {for (var d = 1; d <= 31; d++) d: 0}),
    'zigzag': (
      DateTime(2026, 12),
      {for (var d = 1; d <= 31; d++) d: d.isOdd ? 100 : 0},
    ),
    'one-day-0': (DateTime(2026, 12), {31: 0}),
    'one-day-100': (DateTime(2026, 12), {1: 100}),
    'two-ends': (DateTime(2026, 12), {1: 20, 31: 80}),
    'neighbours': (DateTime(2026, 12), {14: 49, 15: 50}),
    'low-3': (DateTime(2026, 12), {1: 60, 2: 3, 3: 70, 4: 72, 8: 40}),
    'low-first': (DateTime(2026, 12), {1: 10, 2: 60, 3: 90, 4: 92}),
    'islands': (
      DateTime(2026, 12),
      {2: 60, 5: 30, 6: 90, 11: 45, 20: 75, 21: 20},
    ),
    'leap-feb': (
      DateTime(2028, 2),
      {for (var d = 1; d <= 29; d++) d: (d * 37) % 101},
    ),
    'weekdays': (DateTime(2026, 11), {4: 70, 5: 71, 6: 72, 9: 30, 10: 100}),
    'weekend': (DateTime(2026, 11), {1: 70, 3: 40, 7: 55, 8: 90}),
  };
  for (final item in months.entries) {
    for (final small in [false, true]) {
      testWidgets('chart ${item.key} small=$small', (t) async {
        t.view.physicalSize = small
            ? const Size(640, 1136)
            : const Size(804, 1748);
        t.view.devicePixelRatio = 2;
        addTearDown(t.view.reset);
        final (month, points) = item.value;
        final store = ThemeStore();
        store.current = store.state.copy(
          entries: {
            for (final p in points.entries)
              dateKey(DateTime(month.year, month.month, p.key)): record(
                dateKey(DateTime(month.year, month.month, p.key)),
                p.value,
              ),
          },
        );
        await verifiedMembership();
        await t.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('snapshot'),
            child: DiaryApp(
              store: store,
              catalog: catalog,
              ads: PreviewAds(store),
              clock: () => DateTime(month.year, month.month + 1, 0, 18),
            ),
          ),
        );
        await t.pumpAndSettle();
        await t.tap(find.text('カレンダー').last);
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('calendar-analysis')));
        await t.pumpAndSettle();
        for (var page = 1; page <= 7; page++) {
          expect(find.byKey(ValueKey('analysis-page-$page')), findsOneWidget);
          final dir = Platform.environment['CHART_QA'];
          if (dir != null && page.isEven) {
            final boundary = t.renderObject<RenderRepaintBoundary>(
              find.byKey(const ValueKey('snapshot')),
            );
            await t.runAsync(() async {
              final shot = await boundary.toImage(pixelRatio: 1.5);
              final data = await shot.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File('$dir/${item.key}-$page${small ? "-small" : ""}.png')
                  .writeAsBytes(data!.buffer.asUint8List());
              shot.dispose();
            });
          }
          expect(t.takeException(), isNull);
          await t.tapAt(const Offset(140, 215));
          await t.pumpAndSettle();
        }
        await t.pumpWidget(const SizedBox());
      });
    }
  }
}
