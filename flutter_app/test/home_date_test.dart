import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/ui/app.dart';

import 'editor_test.dart' show MemoryStore, NoAds;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CharacterCatalog catalog;
  late DateTime now;
  const written = '2026-12-16';
  final button = find.byKey(const ValueKey('home-write'));
  setUpAll(() async {
    catalog = CharacterCatalog(
      jsonMap(
        jsonDecode(await rootBundle.loadString('assets/characters.json')),
      ),
    );
  });
  Future<MemoryStore> mount(WidgetTester t, DateTime time) async {
    now = time;
    final store = MemoryStore();
    store.current = store.current.copy(
      draft: {'targetDate': '2026-12-15', 'content': '以前の下書き', 'score': '64'},
    );
    await t.pumpWidget(
      DiaryApp(store: store, catalog: catalog, ads: NoAds(), clock: () => now),
    );
    await t.pumpAndSettle();
    return store;
  }

  Future<void> tapHome(WidgetTester t) async {
    await t.tap(button);
    await t.pumpAndSettle();
  }

  testWidgets('morning uses today for greeting, score, save and reread', (
    t,
  ) async {
    final store = await mount(t, DateTime(2026, 12, 17, 5));
    final previous = store.state.entries[written];
    final speech = jsonMap(catalog.speech['serina']);
    expect(
      speech['morningGreetings'],
      contains(
        t.widget<SpeechBubble>(find.byKey(const ValueKey('home-comment'))).text,
      ),
    );
    await tapHome(t);
    expect(t.widget<DiaryEditor>(find.byType(DiaryEditor)).date, '2026-12-17');
    expect(
      speech['askTodayScore'],
      contains(t.widget<DiarySceneFrame>(find.byType(DiarySceneFrame)).message),
    );
    await t.tap(find.text('この点数で次へ'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('skip-content')));
    await t.pumpAndSettle();
    expect(store.attempts.single.date, '2026-12-17');
    expect(store.state.entries[written], same(previous));
    expect(store.state.drafts['2026-12-15']!['content'], '以前の下書き');
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    await tapHome(t);
    expect(
      t.widget<SavedDiaryView>(find.byType(SavedDiaryView)).entry.date,
      '2026-12-17',
    );
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('visible home rolls over at local midnight without a tap', (
    t,
  ) async {
    await mount(t, DateTime(2026, 12, 16, 23, 59, 50));
    expect(find.text('書いた日記を見る'), findsOneWidget);
    now = DateTime(2026, 12, 17);
    await t.pump(const Duration(seconds: 10));
    await t.pumpAndSettle();
    expect(find.text('日記を書く'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'resume refreshes home and keeps an open diary pinned to its date',
    (t) async {
      await mount(t, DateTime(2026, 12, 15, 23));
      for (final day in [16, 17]) {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await t.pump();
        now = DateTime(2026, 12, day, 10, 59);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
        if (day == 16) {
          expect(find.text('書いた日記を見る'), findsOneWidget);
          await tapHome(t);
        }
        expect(
          t.widget<SavedDiaryView>(find.byType(SavedDiaryView)).entry.date,
          written,
        );
      }
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final day in [15, 16]) {
    testWidgets(
      'tap rechecks date and record before timer fires from day $day',
      (t) async {
        await mount(t, DateTime(2026, 12, day, 23));
        now = DateTime(2026, 12, day + 1, 6);
        await tapHome(t);
        if (day == 15) {
          expect(
            t.widget<SavedDiaryView>(find.byType(SavedDiaryView)).entry.date,
            written,
          );
        } else {
          expect(
            t.widget<DiaryEditor>(find.byType(DiaryEditor)).date,
            '2026-12-17',
          );
        }
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('midnight does not retarget an active save or calendar draft', (
    t,
  ) async {
    final store = await mount(t, DateTime(2026, 12, 17, 23, 59, 50));
    await tapHome(t);
    now = DateTime(2026, 12, 18);
    await t.pump(const Duration(seconds: 10));
    await t.tap(find.text('この点数で次へ'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('skip-content')));
    await t.pumpAndSettle();
    expect(store.attempts.single.date, '2026-12-17');
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.text('日記を書く'), findsOneWidget);
    await t.tap(find.text('カレンダー').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('calendar-date-2026-12-15')));
    await t.pumpAndSettle();
    final editor = t.widget<DiaryEditor>(find.byType(DiaryEditor));
    expect(editor.date, '2026-12-15');
    expect(editor.restored!['content'], '以前の下書き');
    await t.pumpWidget(const SizedBox());
  });
}
