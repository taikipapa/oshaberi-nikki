import 'billing_fixture.dart' show verifiedMembership;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/additional_cast.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/domain/monthly_scores.dart';
import 'package:oshaberi_nikki/domain/ui_theme.dart';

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
      for (final family in [
        'Roboto',
        'Ahem',
        'CupertinoSystemText',
        'CupertinoSystemDisplay',
        '.SF UI Text',
        '.SF UI Display',
      ]) {
        await (FontLoader(family)..addFont(Future.value(bytes))).load();
      }
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  final dec = DateTime(2026, 12, 19);
  const values = [
    68,
    78,
    72,
    81,
    90,
    86,
    64,
    75,
    83,
    68,
    79,
    92,
    88,
    70,
    82,
    85,
    76,
    83,
  ];
  final sample = ThemeStore().state.entries.values.single;
  Map<String, DiaryEntry> entries(Map<int, int> points, {int month = 12}) => {
    for (final e in points.entries)
      dateKey(DateTime(2026, month, e.key)): DiaryEntry({
        ...sample.fields,
        'targetDate': dateKey(DateTime(2026, month, e.key)),
        'id': 'day-${e.key}',
        'score': e.value,
        'content': 'この本文は表示しない',
      }),
  };
  final records = entries({for (final e in values.indexed) e.$1 + 1: e.$2});
  test(
    'calendar preview data match mean, range, weekdays and weighted comparison',
    () {
      final scores = MonthlyScores(dec, {
        ...records,
        ...entries({20: 100}),
        ...entries({1: 0}, month: 11),
      }, dec);
      expect(scores.byDay.values, values);
      expect(scores.average, '79');
      expect(scores.dayOf(scores.high), 12);
      expect(scores.dayOf(scores.low), 7);
      expect(scores.means, [87, 67, 75, 82, 72, 81, 91]);
      expect(scores.comparison, [76, 89]);
      expect(scores.difference, 13);
      expect(scores.commentOnWeek, '12月の土曜日は平均91点');
    },
  );
  test('zero, gaps, weekend holiday, substitute and bridge days are not double counted', () {
    final a = MonthlyScores(
      DateTime(2026, 5),
      entries({3: 0, 6: 100, 7: 50}, month: 5),
      dec,
    );
    expect(a.byDay.keys, [3, 6, 7]);
    expect(a.holidays, [0, 100]);
    expect(a.workdays, [50]);
    expect(a.means[1], null);
    expect(a.conclusion, '平日と土日祝の平均は同じ');
    final b = MonthlyScores(DateTime(2026, 9), entries({22: 0}, month: 9), dec);
    expect(b.holidays, [0]);
    expect(b.average, '0');
    expect(b.difference, isNull);
  });
  test(
    'monthly averages cover ties, single days and years without holiday data',
    () {
      final same = MonthlyScores(dec, entries({1: 100, 2: 100}), dec);
      expect(same.commentOnDay, '記録した日はすべて100点');
      expect(same.commentOnWeek, '火水は平均100点で同率');
      expect(
        MonthlyScores(dec, entries({1: 0}), dec).commentOnWeek,
        '曜日の比較は次の記録から',
      );
      expect(
        MonthlyScores(dec, entries({1: 55, 8: 72}), dec).commentOnWeek,
        '記録があるのは火曜日だけ',
      );
      expect(same.speech(7, 'miria'), isNot(contains('たくさん')));
      expect(MonthlyScores(DateTime(2028), {}, dec).comparisonTitle, '土日');
    },
  );
  test('round groups before comparing, drawing and choosing tied weekdays', () {
    final s = MonthlyScores(
      dec,
      entries({
        for (final d in [1, 2, 3, 4, 7, 8, 9, 5, 6, 12, 13, 19, 20])
          d: d == 1 || d == 5 ? 51 : 50,
      }),
      DateTime(2026, 12, 31),
    );
    expect(s.comparison, [50, 50]);
    expect(s.difference, 0);
    expect(s.conclusion, contains('同じ'));
    expect(s.means[2], 51);
    expect(s.bestDays, [2]);
    final tied = MonthlyScores(dec, entries({1: 51, 8: 50, 5: 51}), dec);
    expect(tied.bestDays, [2, 6]);
    expect(tied.commentOnWeek, '火土は平均51点で同率');
    expect(averagePoints([49, 50]), 50);
    final b = MonthlyScores(
      dec,
      entries({1: 50, 2: 51, 5: 50, 6: 50, 12: 51}),
      dec,
    );
    expect(b.difference, -1);
    expect(b.conclusion, contains('1点低め'));
  });
  test('monthly greetings keep the address and record count on two lines', () {
    final month = MonthlyScores(
      dec,
      entries({for (int i = 1; i <= 31; i++) i: 100}),
      DateTime(2026, 12, 31),
    );
    expect(month.speech(1, 'himari'), '先輩！\n12月の31日分を一緒に見ましょう');
    expect(month.speech(1, 'jiiyamaru'), '殿！\n12月の31日分を見てまいりましょう');
  });
  test('all character lines fit two lines of 18 without punctuation', () {
    for (final e in [
      records,
      entries({}),
      entries({1: 0}),
      entries({for (int i = 1; i <= 7; i++) i: 100}),
      entries({1: 99, 2: 99, 8: 100, 9: 100}),
      entries({5: 100, 6: 99, 11: 0, 14: 0}),
      entries({for (int i = 1; i <= 31; i++) i: i % 2 * 100}),
    ]) {
      final s = MonthlyScores(dec, e, DateTime(2026, 12, 31));
      for (final id in {
        ...catalog.characters.map((c) => c['id'] as String),
        ...additionalAnalysis.keys,
      }) {
        for (final page in [1, 3, 5, 7]) {
          final message = s.speech(page, id);
          expect(message, isNot(contains('日とも')));
          expect(message.split('\n').length, 2);
          expect(message.contains(RegExp('[、。]')), false);
          for (final line in message.split('\n')) {
            expect(
              line,
              isNot(matches(RegExp(r'[！？].'))),
              reason: '$id page $page',
            );
            expect(line.characters.length, lessThanOrEqualTo(18), reason: line);
          }
        }
      }
    }
  });
  final icon = find.byKey(const ValueKey('calendar-analysis'));
  Future<ThemeStore> mount(
    WidgetTester t, {
    bool premium = true,
    bool small = false,
    bool empty = false,
  }) async {
    t.view.physicalSize = small ? const Size(640, 1136) : const Size(788, 1708);
    t.view.devicePixelRatio = 2;
    final padding = FakeViewPadding(
      top: small ? 40 : 116,
      bottom: small ? 0 : 68,
    );
    t.view.padding = padding;
    t.view.viewPadding = padding;
    t.platformDispatcher.textScaleFactorTestValue = small ? 1.6 : 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPadding);
    addTearDown(t.view.resetViewPadding);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final store = ThemeStore();
    store.current = store.state.copy(
      entries: empty
          ? {}
          : small
          ? entries({5: 0}, month: 11)
          : records,
    );
    await verifiedMembership(paid: premium);
    if (small) {
      await store.updateSettings(
        (s) => {
          'selectedCharacterId': 'pochi',
          'uiTheme': uiThemeUpdate(null, UiThemeKind.dark),
        },
      );
    }
    await t.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('snapshot'),
        child: DiaryApp(
          store: store,
          catalog: catalog,
          ads: PreviewAds(store),
          clock: () => dec,
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('カレンダー').last);
    await t.pumpAndSettle();
    return store;
  }

  Future<void> capture(WidgetTester t, int n, bool small) async {
    final dir = Platform.environment['ANALYSIS_QA'];
    if (dir == null) return;
    for (final image in find.byType(Image).evaluate()) {
      final provider = (image.widget as Image).image;
      await t.runAsync(() async {
        await precacheImage(provider, image);
      });
    }
    await t.pumpAndSettle();
    final boundary = t.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('snapshot')),
    );
    await t.runAsync(() async {
      final shot = await boundary.toImage(pixelRatio: 2);
      final data = await shot.toByteData(format: ui.ImageByteFormat.png);
      await File('$dir/${small ? "small-" : ""}0$n.png')
          .writeAsBytes(data!.buffer.asUint8List());
      shot.dispose();
    });
  }

  for (final small in [false, true]) {
    testWidgets(
      'all seven taps, original month and fixed footer small=$small',
      (t) async {
        final store = await mount(t, small: small);
        final before = jsonEncode(store.state.toJson());
        if (small) {
          await t.tap(find.byTooltip('前の月'));
          await t.pumpAndSettle();
        }
        final month = small ? '2026年11月' : '2026年12月';
        expect(find.text(month), findsOneWidget);
        final footer = t.getRect(find.byType(NavigationBar));
        expect(find.byKey(const ValueKey('calendar-grid')), findsOneWidget);
        await capture(t, 0, small);
        await t.tap(icon);
        await t.pumpAndSettle();
        double dailyHeight = 0;
        for (int page = 1; page <= 7; page++) {
          expect(find.byKey(ValueKey('analysis-page-$page')), findsOneWidget);
          expect(t.getRect(find.byType(NavigationBar)), footer);
          expect(find.textContaining('この本文'), findsNothing);
          if (page.isOdd) {
            expect(
              t
                  .widget<CharacterPortrait>(find.byType(CharacterPortrait))
                  .aboveComment,
              isTrue,
            );
            expect(find.text(small ? 'ポチまる' : 'ミリア'), findsOneWidget);
          } else {
            expect(
              find.byKey(ValueKey('analysis-chart-$page')),
              findsOneWidget,
            );
          }
          if (page.isEven) {
            expect(find.textContaining('記録日数'), findsNothing);
            expect(find.textContaining('最高'), findsNothing);
            expect(find.textContaining('日分'), findsNothing);
            final height = t
                .getSize(find.byKey(ValueKey('analysis-chart-$page')))
                .height;
            if (page == 2) dailyHeight = height;
            if (page == 4) {
              expect(height, greaterThan(dailyHeight * 1.2));
              expect(find.text('91'), findsNothing);
            }
            if (page == 6) {
              expect(find.text('平日と土日祝の差'), findsOneWidget);
              expect(height, closeTo(dailyHeight, 1));
              if (!small) expect(find.text('13'), findsOneWidget);
            }
          }
          if (page == 2) {
            expect(find.text(small ? '0' : '79'), findsOneWidget);
          }
          if (page == 6 && small) {
            expect(find.text('比較する記録が不足'), findsOneWidget);
          }
          await capture(t, page, small);
          expect(t.takeException(), isNull);
          await t.tapAt(
            page.isOdd ? const Offset(2, 50) : const Offset(140, 215),
          );
          await t.pumpAndSettle();
        }
        expect(find.text(month), findsOneWidget);
        expect(icon, findsOneWidget);
        expect(jsonEncode(store.state.toJson()), before);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  for (final small in [false, true]) {
    testWidgets(
      'analysis offer preserves month and requires explicit opt-in small=$small',
      (t) async {
        final store = await mount(t, premium: false, small: small);
        final before = jsonEncode(store.state.toJson());
        await t.tap(find.byTooltip('前の月'));
        await t.pumpAndSettle();
        final month = find.text('2026年11月');
        final join = find.text('プレミアムプランに加入する');
        final toggle = find.byKey(const ValueKey('premium-test-switch'));
        for (final action in ['close', 'back', 'enable']) {
          expect(month, findsOneWidget);
          await t.tap(icon);
          await t.pumpAndSettle();
          expect(find.text('プレミアムプランの特典です'), findsOneWidget);
          expect(join.hitTestable(), findsOneWidget);
          expect(find.text('閉じる').hitTestable(), findsOneWidget);
          if (action == 'close') {
            await capture(t, 8, small);
            await t.tap(find.text('閉じる'));
          } else {
            await t.tap(join);
            await t.pumpAndSettle();
            expect(toggle, findsNothing);
            expect(jsonEncode(store.state.toJson()), before);
            if (action == 'enable') {
              await verifiedMembership();
              await t.pumpAndSettle();
            }
            if (action == 'enable') {
              await t.tap(find.byType(BackButton));
            } else {
              await t.binding.handlePopRoute();
            }
          }
          await t.pumpAndSettle();
          expect(month, findsOneWidget);
          expect(t.takeException(), isNull);
        }
        await t.tap(icon);
        await t.pumpAndSettle();
        expect(join, findsNothing);
        expect(
          find.textContaining('まだ記録が').evaluate().isNotEmpty ||
              find
                  .byKey(const ValueKey('analysis-comment'))
                  .evaluate()
                  .isNotEmpty,
          isTrue,
        );
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  for (var tab = 0; tab < 4; tab++) {
    for (final small in [false, true]) {
      testWidgets('analysis exits to tab $tab from every stage small=$small', (
        t,
      ) async {
        await mount(t, small: small);
        if (small) {
          await t.tap(find.byTooltip('前の月'));
          await t.pumpAndSettle();
        }
        for (var stage = 1; stage <= 7; stage++) {
          await t.tap(icon);
          await t.pumpAndSettle();
          for (var page = 1; page < stage; page++) {
            expect(find.byKey(ValueKey('analysis-page-$page')), findsOneWidget);
            await t.tapAt(const Offset(110, 185));
            await t.pumpAndSettle();
          }
          expect(find.byKey(ValueKey('analysis-page-$stage')), findsOneWidget);
          final target = t.getCenter(find.byKey(ValueKey('nav-surface-$tab')));
          await t.tapAt(target);
          if (small) {
            await t.tapAt(const Offset(110, 185));
            await t.tapAt(target);
          }
          final current = find.byKey(ValueKey('analysis-page-$stage'));
          double previous = 0;
          for (var frame = 0; frame <= 26; frame++) {
            await t.pump(
              frame == 0 ? Duration.zero : const Duration(milliseconds: 16),
            );
            if (tab == 1) {
              if (current.evaluate().isNotEmpty) {
                final x = t.getTopLeft(current).dx;
                expect(x, greaterThanOrEqualTo(previous));
                previous = x;
              }
            } else {
              expect(current, findsNothing);
              expect(find.byKey(const ValueKey('calendar-grid')), findsNothing);
              expect(
                t
                    .widget<NavigationBar>(find.byType(NavigationBar))
                    .selectedIndex,
                tab,
              );
              expect(t.getTopLeft(find.byType(NavigationBar)).dx, 0);
            }
          }
          if (tab == 1) expect(previous, greaterThan(200));
          await t.pumpAndSettle();
          expect(
            t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
            tab,
          );
          for (var page = 1; page <= 7; page++) {
            expect(
              find.byKey(ValueKey('analysis-page-$page'), skipOffstage: false),
              findsNothing,
            );
          }
          if (tab != 1) {
            await t.tap(find.byKey(const ValueKey('nav-surface-1')));
            await t.pumpAndSettle();
          }
          expect(find.text(small ? '2026年11月' : '2026年12月'), findsOneWidget);
          expect(t.takeException(), isNull);
        }
        await t.pumpWidget(const SizedBox());
      });
    }
  }
  testWidgets('empty month also exits directly through each tab', (t) async {
    await mount(t, empty: true);
    for (var tab = 0; tab < 4; tab++) {
      await t.tap(icon);
      await t.pumpAndSettle();
      expect(find.textContaining('まだ記録が'), findsOneWidget);
      await t.tap(find.byKey(ValueKey('nav-surface-$tab')));
      await t.pumpAndSettle();
      expect(
        t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        tab,
      );
      expect(
        find.byKey(const ValueKey('analysis-page-1'), skipOffstage: false),
        findsNothing,
      );
      if (tab != 1) {
        await t.tap(find.byKey(const ValueKey('nav-surface-1')));
        await t.pumpAndSettle();
      }
      expect(icon, findsOneWidget);
    }
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('empty returns on first tap and free cannot read the analysis', (
    t,
  ) async {
    await mount(t, empty: true);
    await t.tap(icon);
    await t.pumpAndSettle();
    expect(find.textContaining('まだ記録が'), findsOneWidget);
    await t.tapAt(const Offset(40, 100));
    await t.pumpAndSettle();
    expect(icon, findsOneWidget);
    await t.pumpWidget(const SizedBox());
    await mount(t, premium: false);
    await t.tap(icon);
    await t.pumpAndSettle();
    expect(find.textContaining('プレミアムプランの特典'), findsOneWidget);
    expect(find.byKey(const ValueKey('analysis-comment')), findsNothing);
    await t.tap(find.text('閉じる'));
    await t.pumpAndSettle();
    expect(icon, findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
