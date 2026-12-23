import 'dart:async';

import 'billing_fixture.dart' show verifiedMembership;

import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/domain/diary_speech.dart';
import 'package:oshaberi_nikki/domain/home_speech.dart';
import 'package:oshaberi_nikki/ui/app.dart';

import 'character_access_test.dart' show PresentedAds;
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
  Future<MemoryStore> mount(
    WidgetTester t,
    DateTime time, [
    List<String> also = const [],
    bool fullScreenAd = false,
  ]) async {
    now = time;
    final store = MemoryStore();
    store.current = store.current.copy(
      entries: {
        ...store.current.entries,
        for (final day in also)
          day: DiaryEntry({...entryFields(date: day), 'id': day}),
      },
      draft: {'targetDate': '2026-12-15', 'content': '以前の下書き', 'score': '64'},
    );
    await t.pumpWidget(
      DiaryApp(
        store: store,
        catalog: catalog,
        ads: fullScreenAd ? PresentedAds(store) : NoAds(),
        clock: () => now,
      ),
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
    await t.pump(const Duration(seconds: 2));
    await t.pumpAndSettle();
  }

  testWidgets('Jun invites only on a missing local night', (t) async {
    await verifiedMembership();
    const greeting = 'おかえり\n今日はどんな一日だった？';
    final lines = homeLines['jun']![HomeLine.invitation]!;
    expect(lines, contains(greeting));
    expect(lines, isNot(contains('何点なら納得できそう？')));
    for (final entry in homeLines['jun']!.entries) {
      if (entry.key != HomeLine.invitation) {
        expect(entry.value, isNot(contains(greeting)));
      }
    }
    expect(jsonEncode(catalog.speech['jun']), isNot(contains('今日はどんな一日だった？')));
    for (final day in [16, 17]) {
      final store = MemoryStore();
      await store.updateSettings((_) => {'selectedCharacterId': 'jun'});
      final local = DateTime(2026, 12, day, 21);
      if (day == 17) {
        catalog.pick('jun', 'home-${HomeLine.invitation}', [lines.first]);
      }
      await t.pumpWidget(
        DiaryApp(
          store: store,
          catalog: catalog,
          ads: NoAds(),
          clock: () => local,
        ),
      );
      await t.pumpAndSettle();
      await settleGreeting(t);
      expect(find.text('ジュン'), findsOneWidget);
      if (day == 17) {
        expect(line(t), greeting);
      } else {
        expect(line(t), isNot(greeting));
      }
      await t.pumpWidget(const SizedBox());
    }
  });

  test('all 82 home scripts pair strong coaching only with the two designated lines', () {
    expect(homeLines, hasLength(82));
    final strong = <String>{};
    for (final character in homeLines.entries) {
      for (final kind in HomeLine.values) {
        for (final text in character.value[kind]!) {
          for (final score in [0, 40, 41, 69, 70, 79, 80, 89, 90, 100]) {
            final face = homeExpression(kind, character.key, text, score);
            if (face == 'anger') {
              strong.add('${character.key}:$text');
              continue;
            }
            expect(face, switch (kind) {
              HomeLine.gentle => 'worry',
              HomeLine.bright => 'happy',
              HomeLine.comfort =>
                score <= 40
                    ? 'worry'
                    : score < 70
                    ? 'normal'
                    : score < 90
                    ? 'content'
                    : 'happy',
              HomeLine.morningChat ||
              HomeLine.breakTime ||
              HomeLine.invitation => 'content',
              _ => 'normal',
            });
          }
        }
      }
    }
    expect(strong, isEmpty);
  });
  testWidgets('greeting and expression change together only after decode', (
    t,
  ) async {
    final ready = Completer<void>();
    final images = <ImageProvider>{};
    await t.pumpWidget(
      PortraitPreparation(
        load: (image, context) {
          images.add(image);
          return ready.future;
        },
        child: DiaryApp(
          store: MemoryStore(),
          catalog: catalog,
          ads: NoAds(),
          clock: () => DateTime(2026, 12, 17, 12),
        ),
      ),
    );
    await t.pumpAndSettle();
    final portrait = find.byKey(const ValueKey('home-portrait'));
    String face() => t.widget<CharacterPortrait>(portrait).expression;
    final box = t.getRect(portrait);
    expect(images, hasLength(5));
    expect(face(), 'normal');
    final first = line(t);
    await t.pump(const Duration(milliseconds: 2100));
    expect(line(t), first);
    expect(face(), 'normal');
    ready.complete();
    await t.pump();
    await t.pump();
    expect(face(), 'content');
    expect(line(t), isNot(first));
    final second = line(t);
    expect(t.getRect(portrait), box);
    await t.pump(const Duration(seconds: 3));
    expect(line(t), second);
    expect(face(), 'content');
    await t.pumpWidget(const SizedBox());
  });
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
                  : saved || hour < 5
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
      final store = await mount(t, DateTime(2026, 12, 16, 15));
      final before = jsonEncode(store.state.toJson());
      final copy = line(t);
      final bubble = find.byKey(const ValueKey('home-comment'));
      final bounds = t.getRect(bubble);
      final action = t.getRect(button);
      expectLine(t, HomeLine.noon);
      await t.pump(const Duration(milliseconds: 1000));
      expect(line(t), copy);
      await t.pump(const Duration(milliseconds: 1000));
      expect(
        line(t),
        isIn(jsonMap(catalog.speech['serina'])['normalScoreReactions'] as List),
      );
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

  testWidgets('immediate tab tap cancels the pending home greeting', (t) async {
    await mount(t, DateTime(2026, 12, 16, 8));
    expectLine(t, HomeLine.morning);
    await t.tap(find.text('カレンダー').last);
    await t.pumpAndSettle();
    final calendar = find.byTooltip('次の月');
    expect(button.hitTestable(), findsNothing);
    expect(calendar, findsOneWidget);
    await t.pump(const Duration(seconds: 3));
    expect(calendar, findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'calendar unlocks the new local day across midnight, month and resume',
    (t) async {
      await mount(t, DateTime(2026, 12, 31, 23, 59, 50));
      await t.tap(find.text('カレンダー').last);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('次の月'));
      await t.pumpAndSettle();
      Finder date(String d) => find.byKey(ValueKey('calendar-date-2027-01-$d'));
      Color? ink(String d) => t.widget<Text>(date(d)).style!.color;
      final jan1 = ink('01'), jan2 = ink('02');
      await t.tap(date('01'));
      await t.pumpAndSettle();
      expect(find.byType(DiaryEditor), findsNothing);
      now = DateTime(2027, 1, 1);
      await t.pump(const Duration(seconds: 10));
      await t.pumpAndSettle();
      expect(ink('01'), isNot(jan1));
      expect(ink('02'), jan2);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump();
      now = DateTime(2027, 1, 2, 9);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(ink('02'), isNot(jan2));
      await t.tap(date('02'));
      await t.pumpAndSettle();
      expect(find.byType(DiaryEditor), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'daypart, local midnight, return from background and visible character changes',
    (t) async {
      final store = await mount(t, DateTime(2026, 12, 16, 10, 59, 50), [
        '2026-12-15',
      ]);
      expectLine(t, HomeLine.morning);
      now = DateTime(2026, 12, 16, 11);
      await t.pump(const Duration(seconds: 10));
      expectLine(t, HomeLine.noon);
      await settleGreeting(t);
      final savedLine = line(t);
      expect(
        savedLine,
        isIn(jsonMap(catalog.speech['serina'])['normalScoreReactions'] as List),
      );
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      now = DateTime(2026, 12, 16, 23, 59, 50);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(line(t), savedLine);
      await settleGreeting(t);
      expect(line(t), savedLine);
      now = DateTime(2026, 12, 17);
      await t.pump(const Duration(seconds: 10));
      // The button still opens the 16th, so its reaction also stays.
      expect(line(t), savedLine);
      expect(find.text('昨日の日記を見る'), findsOneWidget);
      await t.tap(find.text('キャラクター').last);
      await t.pumpAndSettle();
      await store.updateSettings((_) => {'selectedCharacterId': 'miria'});
      await t.pump(const Duration(seconds: 3));
      await t.tap(find.text('ホーム').last);
      await t.pumpAndSettle();
      expectLine(t, HomeLine.night, 'miria');
      await settleGreeting(t);
      expectLine(t, HomeLine.comfort, 'miria');
      now = DateTime(2026, 12, 17, 5);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expectLine(t, HomeLine.morning, 'miria');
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
      final actual = t
          .widget<SpeechBubble>(find.byKey(const ValueKey('editor-comment')))
          .text;
      await t.pump(const Duration(seconds: 4));
      await t.pumpAndSettle();
      expect(line(t), actual);
      final copy = line(t);
      await settleGreeting(t);
      expect(line(t), copy);
      expect(store.attempts.single.date, '2026-12-18');
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'after nine a written yesterday leaves today for greeting, score, save and reread',
    (t) async {
      final store = await mount(t, DateTime(2026, 12, 17, 9));
      final previous = store.state.entries[written];
      final speech = jsonMap(catalog.speech['serina']);
      expect(
        homeLines['serina']![HomeLine.morning]!,
        contains(
          t
              .widget<SpeechBubble>(find.byKey(const ValueKey('home-comment')))
              .text,
        ),
      );
      await tapHome(t);
      expect(
        t.widget<DiaryEditor>(find.byType(DiaryEditor)).date,
        '2026-12-17',
      );
      expect(
        speech['askTodayScore'],
        contains(
          t.widget<DiarySceneFrame>(find.byType(DiarySceneFrame)).message,
        ),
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
    },
  );
  test('home day follows nine, fifteen and whether yesterday is written', () {
    const today = '2027-01-01', yesterday = '2026-12-31';
    DiaryEntry entry(String day) => DiaryEntry(entryFields(date: day));
    for (final (hour, minute, blank, written) in [
      (0, 0, yesterday, yesterday),
      (8, 59, yesterday, yesterday),
      (9, 0, yesterday, today),
      (14, 59, yesterday, today),
      (15, 0, today, today),
      (23, 59, today, today),
    ]) {
      final at = DateTime(2027, 1, 1, hour, minute);
      const old = '2026-12-01';
      expect(homeDate(at, {old: entry(old)}), blank, reason: '$at');
      expect(homeDate(at, {yesterday: entry(yesterday)}), written);
      // Someone whose first diary is today has no yesterday to fill in.
      final first = hour < 9 ? yesterday : today;
      expect(homeDate(at, {}), first);
      expect(homeDate(at, {today: entry(today)}), first);
    }
  });
  testWidgets('unwritten yesterday moves to today at fifteen or once saved', (
    t,
  ) async {
    final store = await mount(
      t,
      DateTime(2026, 12, 18, 14, 59, 50),
      const [],
      true,
    );
    expect(find.text('昨日の日記を書く'), findsOneWidget);
    now = DateTime(2026, 12, 18, 15);
    await t.pump(const Duration(seconds: 10));
    await t.pumpAndSettle();
    expect(find.text('今日の日記を書く'), findsOneWidget);
    now = DateTime(2026, 12, 18, 12);
    await tapHome(t);
    expect(t.widget<DiaryEditor>(find.byType(DiaryEditor)).date, '2026-12-17');
    expect(
      jsonMap(catalog.speech['serina'])['askYesterdayScore'],
      contains(t.widget<DiarySceneFrame>(find.byType(DiarySceneFrame)).message),
    );
    await t.tap(find.text('この点数で次へ'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('skip-content')));
    await t.pumpAndSettle();
    expect(store.attempts.single.date, '2026-12-17');
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    // The new diary stays readable until the app is left.
    expect(find.text('昨日の日記を見る'), findsOneWidget);
    await tapHome(t);
    expect(
      t.widget<SavedDiaryView>(find.byType(SavedDiaryView)).entry.date,
      '2026-12-17',
    );
    await t.tap(find.byKey(const ValueKey('nav-action-0')));
    await t.pumpAndSettle();
    Future<void> leave(List<AppLifecycleState> states) async {
      for (final state in [...states, AppLifecycleState.resumed]) {
        t.binding.handleAppLifecycleStateChanged(state);
        await t.pump();
      }
      await t.pumpAndSettle();
    }

    // A system dialog only makes the app inactive.
    await leave([AppLifecycleState.inactive]);
    expect(find.text('昨日の日記を見る'), findsOneWidget);
    final ads = t.widget<DiaryShell>(find.byType(DiaryShell)).ads;
    expect(ads, isA<PresentedAds>());
    const background = [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
    ];
    // So does a full-screen ad, even when Android pauses the app behind it.
    await leave(background);
    expect(find.text('昨日の日記を見る'), findsOneWidget);
    (ads as PresentedAds).presentingFullScreen = false;
    await leave(background);
    expect(find.text('今日の日記を書く'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('a just written yesterday still becomes today at fifteen', (
    t,
  ) async {
    await mount(t, DateTime(2026, 12, 18, 14, 59, 50));
    await tapHome(t);
    await t.tap(find.text('この点数で次へ'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('skip-content')));
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 4));
    await t.pumpAndSettle();
    expect(find.text('昨日の日記を見る'), findsOneWidget);
    now = DateTime(2026, 12, 18, 15);
    await t.pump(const Duration(seconds: 10));
    await t.pumpAndSettle();
    expect(find.text('今日の日記を書く'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('visible home rolls over at local midnight without a tap', (
    t,
  ) async {
    await mount(t, DateTime(2026, 12, 16, 23, 59, 50));
    expect(find.text('今日の日記を見る'), findsOneWidget);
    now = DateTime(2026, 12, 17);
    await t.pump(const Duration(seconds: 10));
    await t.pumpAndSettle();
    expect(find.text('昨日の日記を見る'), findsOneWidget);
    now = DateTime(2026, 12, 17, 9);
    await t.pump(const Duration(hours: 9));
    await t.pumpAndSettle();
    expect(find.text('今日の日記を書く'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'resume refreshes home and keeps an open diary pinned to its date',
    (t) async {
      await mount(t, DateTime(2026, 12, 15, 23));
      for (final day in [16, 17]) {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await t.pump();
        now = DateTime(2026, 12, day, 15);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
        if (day == 16) {
          expect(find.text('今日の日記を見る'), findsOneWidget);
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
        // Before nine the button still opens the day that just ended.
        if (day == 16) {
          expect(
            t.widget<SavedDiaryView>(find.byType(SavedDiaryView)).entry.date,
            written,
          );
        } else {
          expect(
            t.widget<DiaryEditor>(find.byType(DiaryEditor)).date,
            '2026-12-15',
          );
        }
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  for (final content in ['', '静かな夜に散歩した']) {
    testWidgets(
      'Shizuru 30 points survives return, greeting race and restart body=${content.isNotEmpty}',
      (t) async {
        final date = DateTime(2026, 12, 22, 20);
        final day = dateKey(date);
        final store = MemoryStore();
        final entry = DiaryEntry(
          entryFields(date: day, text: content, score: 30),
        );
        store.current = DiaryState(
          settings: DiarySettings({
            'selectedCharacterId': 'shizuru',
            'unlockedCharacterIds': ['shizuru'],
          }),
          entries: {day: entry},
        );
        Future<void> open() async {
          await t.pumpWidget(
            DiaryApp(
              store: store,
              catalog: catalog,
              ads: NoAds(),
              clock: () => date,
            ),
          );
          await t.pumpAndSettle();
          expectLine(t, HomeLine.night, 'shizuru');
        }

        await open();
        await tapHome(t);
        final reply = t
            .widget<SpeechBubble>(find.byKey(const ValueKey('saved-comment')))
            .text;
        expect(
          jsonMap(catalog.speech['shizuru'])['lowScoreReactions'],
          contains(reply),
        );
        expect(find.byTooltip('戻る'), findsNothing);
        await t.tap(find.byKey(const ValueKey('nav-action-0')));
        await t.pumpAndSettle();
        expect(line(t), reply);
        await t.pump(const Duration(seconds: 5));
        expect(line(t), reply);
        await t.pumpWidget(const SizedBox());
        await open();
        await settleGreeting(t);
        expectLine(t, HomeLine.comfort, 'shizuru');
        expect(line(t), isNot(matches(RegExp('言葉が|待ちます'))));
        expect(
          t
              .widget<CharacterPortrait>(
                find.byKey(const ValueKey('home-portrait')),
              )
              .expression,
          'worry',
        );
        await tapHome(t);
        final last = t
            .widget<SpeechBubble>(find.byKey(const ValueKey('saved-comment')))
            .text;
        store.current = store.current.copy(
          entries: {
            day: DiaryEntry({
              ...entry.fields,
              'score': 95,
              'updatedAt': '2026-12-22T11:01:00.000Z',
            }),
          },
        );
        await t.tap(find.byKey(const ValueKey('nav-action-0')));
        await t.pumpAndSettle();
        expect(line(t), isNot(last));
        expect(
          t
              .widget<CharacterPortrait>(
                find.byKey(const ValueKey('home-portrait')),
              )
              .expression,
          'happy',
        );
        store.current = store.current.copy(entries: {});
        await t.tap(find.text('カレンダー').last);
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('nav-action-0')));
        await t.pumpAndSettle();
        expectLine(t, HomeLine.invitation, 'shizuru');
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('midnight keeps the save date and calendar ignores old drafts', (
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
    expect(find.text('昨日の日記を見る'), findsOneWidget);
    await t.tap(find.text('カレンダー').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('calendar-date-2026-12-15')));
    await t.pumpAndSettle();
    final editor = t.widget<DiaryEditor>(find.byType(DiaryEditor));
    expect(editor.date, '2026-12-15');
    expect(t.widget<Slider>(find.byType(Slider)).value, 50);
    expect(store.draftWrites, 0);
    await t.pumpWidget(const SizedBox());
  });
}
