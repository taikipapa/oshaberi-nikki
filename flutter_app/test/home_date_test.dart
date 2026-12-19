import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/domain/home_speech.dart';
import 'package:oshaberi_nikki/ui/app.dart';

import 'fixtures.dart';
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

  String line(WidgetTester t) =>
      t.widget<SpeechBubble>(find.byKey(const ValueKey('home-comment'))).text;
  void expectLine(WidgetTester t, HomeLine kind, [String id = 'serina']) {
    expect(homeLines[id]![kind], contains(line(t)));
  }

  Future<void> settleGreeting(WidgetTester t) async {
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
  }

  test('calendar boundaries and only the previous saved score choose the morning follow-up', () {
    for (final day in [DateTime(2027, 1, 1, 5), DateTime(2028, 3, 1, 10, 59)]) {
      final prior = day.year == 2027 ? '2026-12-31' : '2028-02-29';
      final current = dateKey(day);
      for (final saved in [false, true]) {
        for (final score in [null, 0, 40, 41, 79, 80, 100]) {
          final state = DiaryState(
            entries: {
              if (saved)
                current: DiaryEntry(entryFields(date: current, score: 100)),
              if (score != null)
                prior: DiaryEntry(entryFields(date: prior, score: score)),
              '2026-01-01': DiaryEntry(
                entryFields(date: '2026-01-01', score: 0),
              ),
            },
            draft: {
              'targetDate': prior,
              'score': '0',
              'content': 'uncommitted',
            },
          );
          expect(
            homeFollowUp(day, state.entries),
            score == null
                ? HomeLine.morningChat
                : score <= 40
                ? HomeLine.gentle
                : score >= 80
                ? HomeLine.bright
                : HomeLine.morningChat,
          );
          for (final hour in [0, 4, 11, 16, 17, 23]) {
            final at = DateTime(day.year, day.month, day.day, hour, 59);
            final noon = hour == 11 || hour == 16;
            expect(homeGreeting(at), noon ? HomeLine.noon : HomeLine.night);
            expect(
              homeFollowUp(at, state.entries),
              noon
                  ? HomeLine.breakTime
                  : saved
                  ? HomeLine.comfort
                  : HomeLine.invitation,
            );
          }
        }
      }
    }
  });

  testWidgets(
    'visible greeting changes once without moving the controls or replaying on rebuild',
    (t) async {
      final store = await mount(t, DateTime(2026, 12, 16, 8));
      final before = jsonEncode(store.state.toJson());
      final copy = line(t);
      final bubble = find.byKey(const ValueKey('home-comment'));
      final bounds = t.getRect(bubble);
      final action = t.getRect(button);
      expectLine(t, HomeLine.morning);
      await t.pump(const Duration(milliseconds: 500));
      expect(line(t), copy);
      await t.pump(const Duration(milliseconds: 500));
      expectLine(t, HomeLine.morningChat);
      await t.pumpAndSettle();
      final next = line(t);
      expect(t.getRect(bubble), bounds);
      expect(t.getRect(button), action);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(line(t), next);
      await t.pump(const Duration(seconds: 5));
      expect(line(t), next);
      expect(jsonEncode(store.state.toJson()), before);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'daypart, local midnight, return from background and visible character changes',
    (t) async {
      final store = await mount(t, DateTime(2026, 12, 16, 10, 59, 50));
      expectLine(t, HomeLine.morning);
      now = DateTime(2026, 12, 16, 11);
      await t.pump(const Duration(seconds: 10));
      expectLine(t, HomeLine.noon);
      await settleGreeting(t);
      expectLine(t, HomeLine.breakTime);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      now = DateTime(2026, 12, 16, 23, 59, 50);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expectLine(t, HomeLine.night);
      await settleGreeting(t);
      expectLine(t, HomeLine.comfort);
      now = DateTime(2026, 12, 17);
      await t.pump(const Duration(seconds: 10));
      expectLine(t, HomeLine.night);
      await settleGreeting(t);
      expectLine(t, HomeLine.invitation);
      await t.tap(find.text('キャラクター').last);
      await t.pumpAndSettle();
      await store.updateSettings((_) => {'selectedCharacterId': 'miria'});
      await t.pump(const Duration(seconds: 3));
      await t.tap(find.text('ホーム').last);
      await t.pumpAndSettle();
      expectLine(t, HomeLine.night, 'miria');
      await settleGreeting(t);
      expectLine(t, HomeLine.invitation, 'miria');
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'tap during greeting opens immediately and save returns directly to comfort',
    (t) async {
      final store = await mount(t, DateTime(2026, 12, 18, 21));
      expectLine(t, HomeLine.night);
      await tapHome(t);
      expect(find.byType(DiaryEditor), findsOneWidget);
      final prompt = t
          .widget<DiarySceneFrame>(find.byType(DiarySceneFrame))
          .message;
      await t.pump(const Duration(seconds: 2));
      expect(
        t.widget<DiarySceneFrame>(find.byType(DiarySceneFrame)).message,
        prompt,
      );
      await t.tap(find.text('この点数で次へ'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('skip-content')));
      await t.pumpAndSettle();
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expectLine(t, HomeLine.comfort);
      final copy = line(t);
      await settleGreeting(t);
      expect(line(t), copy);
      expect(store.attempts.single.date, '2026-12-18');
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('morning uses today for greeting, score, save and reread', (
    t,
  ) async {
    final store = await mount(t, DateTime(2026, 12, 17, 5));
    final previous = store.state.entries[written];
    final speech = jsonMap(catalog.speech['serina']);
    expect(
      homeLines['serina']![HomeLine.morning]!,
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
