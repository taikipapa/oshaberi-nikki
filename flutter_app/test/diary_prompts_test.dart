import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/domain/reminder_copy.dart';
import 'package:oshaberi_nikki/services/character_access.dart';
import 'package:oshaberi_nikki/services/diary_prompts.dart';
import 'package:oshaberi_nikki/ui/app.dart';

import 'editor_test.dart' show MemoryStore, NoAds;
import 'fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final now = DateTime(2026, 12, 20, 18);
  late CharacterCatalog catalog;
  late MemoryStore store;
  late NoAds ads;
  late List<MethodCall> calls;
  bool permission = false, available = true, launched = true, cold = false;
  setUpAll(() async {
    catalog = CharacterCatalog(
      jsonMap(
        jsonDecode(await rootBundle.loadString('assets/characters.json')),
      ),
    );
  });
  void seed(int count, {int score = 0}) {
    final entries = <String, DiaryEntry>{};
    for (int i = 1; i <= count; i++) {
      final key = dateKey(now.subtract(Duration(days: i)));
      entries[key] = DiaryEntry({
        ...entryFields(date: key, score: score, text: ''),
        'id': key,
      });
    }
    store.current = store.current.copy(entries: entries);
  }

  setUp(() {
    store = MemoryStore();
    ads = NoAds();
    calls = [];
    permission = false;
    available = true;
    launched = true;
    cold = false;
    seed(0);
    messenger.setMockMethodCallHandler(promptChannel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'authorize' || 'authorized' => permission,
        'ready' => cold,
        'reviewAvailable' => available,
        'review' => launched,
        'schedule' => true,
        _ => throw Exception(call.method),
      };
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(promptChannel, null));
  int count(String name) => calls.where((c) => c.method == name).length;
  Future<void> mount(WidgetTester t) async {
    t.view.physicalSize = const Size(393, 852);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        locale: const Locale('ja'),
        supportedLocales: const [Locale('ja')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: DiaryShell(
          store: store,
          catalog: catalog,
          ads: ads,
          clock: () => now,
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> tap(WidgetTester t, String key) async {
    await t.tap(find.byKey(ValueKey(key)));
    await t.pumpAndSettle();
  }

  Future<void> notification(WidgetTester t) async {
    final done = Completer<void>();
    messenger.handlePlatformMessage(
      promptChannel.name,
      promptChannel.codec.encodeMethodCall(const MethodCall('home')),
      (_) => done.complete(),
    );
    await t.pumpAndSettle();
    await done.future;
    await t.pumpAndSettle();
  }

  test('all 82 voices are two short lines without diary fields', () {
    expect(
      reminderCopy.keys.toSet(),
      catalog.characters.map((c) => c['id']).toSet(),
    );
    expect(reminderCopy.length, 82);
    expect(reminderCopy.values.toSet(), hasLength(82));
    for (final body in reminderCopy.values) {
      final lines = body.split('\n');
      expect(lines, hasLength(2));
      for (final line in lines) {
        expect(line.characters.length, inInclusiveRange(1, 18), reason: line);
        expect(RegExp(r'[、。，．,.]|[？！].').hasMatch(line), isFalse, reason: line);
      }
    }
    expect(reminderCopy['miria'], 'ゆっくりなさってくださいね\n今日は何点でしたか？');
    expect(reminderCopy['kaito'], '今日もお疲れ！\nどんな一日だった？');
    expect(reminderCopy['gou'], '今日もよく頑張ったな！\n今日一日は何点だ？');
    expect(reminderCopy['maou'], 'しばしの休憩を命ずる！\nそなたの一日は何点だ？');
  });
  test('only local day flag and fixed copy leave Dart, deletion and midnight reset skip', () async {
    expect(reminderPlan(store.state, now), {'enabled': false});
    await store.updateSettings(
      (_) => {
        'dailyReminder': true,
        'selectedCharacterId': 'miria',
        'reminderMinute': -7,
      },
    );
    final key = dateKey(now);
    await store.save(
      DiaryEntry(entryFields(date: key, score: 0, text: '秘密の本文')),
    );
    expect(reminderPlan(store.state, now), {
      'enabled': true,
      'minute': 1260,
      'skip': key,
      'body': reminderCopy['miria'],
    });
    expect(
      reminderPlan(store.state, now.add(const Duration(days: 1)))['skip'],
      '',
    );
    seed(0);
    expect(reminderPlan(store.state, now)['skip'], '');
    await store.updateSettings(
      (s) => {
        ...earnedCharacterUpdate(s, 'gou', now, grantId: 'g', now: now),
        'reminderMinute': 480,
      },
    );
    final plan = reminderPlan(store.state, now);
    expect(plan['body'], reminderCopy['gou']);
    expect(plan['minute'], 480);
    expect(plan['fallback'], reminderCopy['leon']);
    expect(
      reminderPlan(
        store.state,
        DateTime.fromMillisecondsSinceEpoch(plan['until'] as int),
      )['body'],
      reminderCopy['leon'],
    );
  });
  test('seven distinct dates, no score filter, cooldown exactly 90 days and no retry on edits', () async {
    seed(6);
    expect(reviewDue(store.state, now), isFalse);
    seed(7);
    final review = ReviewRequest();
    await review.afterSave(store, now, () => false);
    expect(count('reviewAvailable'), 0);
    launched = false;
    await review.afterSave(store, now, () => true);
    expect(reviewDue(store.state, now), isTrue);
    launched = true;
    await Future.wait([
      review.afterSave(store, now, () => true),
      review.afterSave(store, now, () => true),
    ]);
    expect(count('review'), 2);
    seed(7, score: 100);
    expect(
      reviewDue(
        store.state,
        now
            .add(const Duration(days: 90))
            .subtract(const Duration(milliseconds: 1)),
      ),
      isFalse,
    );
    expect(reviewDue(store.state, now.add(const Duration(days: 90))), isTrue);
  });
  testWidgets(
    'character change reschedules the current voice without prompting',
    (t) async {
      await store.updateSettings(
        (_) => {'dailyReminder': true, 'selectedCharacterId': 'miria'},
      );
      await mount(t);
      await tap(t, 'nav-action-2');
      await tap(t, 'character-select-himari');
      expect(
        (calls.lastWhere((c) => c.method == 'schedule').arguments
            as Map)['body'],
        reminderCopy['himari'],
      );
      expect(count('authorize'), 0);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('failed save does not request a review or suppress today', (
    t,
  ) async {
    seed(7);
    store.fail = true;
    await store.updateSettings((_) => {'dailyReminder': true});
    await mount(t);
    await tap(t, 'home-write');
    await t.tap(find.text('この点数で次へ'));
    await t.pumpAndSettle();
    await tap(t, 'skip-content');
    expect(count('reviewAvailable'), 0);
    expect(
      (calls.lastWhere((c) => c.method == 'schedule').arguments as Map)['skip'],
      '',
    );
    expect(ads.returns, 0);
    await t.pumpWidget(const SizedBox());
  });
  for (final scenario in ['six', 'seven', 'cooldown', 'unavailable']) {
    testWidgets(
      'saved home prioritizes native review over daily ad: $scenario',
      (t) async {
        seed(scenario == 'six' ? 5 : 6);
        available = scenario != 'unavailable';
        await store.updateSettings(
          (_) => {
            'dailyReminder': true,
            if (scenario == 'cooldown')
              'lastReviewRequestMs': now.millisecondsSinceEpoch,
          },
        );
        final previousAd = store.state.lastInterstitialDate;
        await mount(t);
        expect(count('review'), 0);
        await tap(t, 'home-write');
        await t.tap(find.text('この点数で次へ'));
        await t.pumpAndSettle();
        await tap(t, 'skip-content');
        expect(count('review'), 0);
        expect(
          (calls.lastWhere((c) => c.method == 'schedule').arguments
              as Map)['skip'],
          dateKey(now),
        );
        await tap(t, 'nav-action-0');
        expect(find.byKey(const ValueKey('diary-home')), findsOneWidget);
        expect(count('review'), scenario == 'seven' ? 1 : 0);
        expect(ads.returns, scenario == 'seven' ? 0 : 1);
        expect(store.state.lastInterstitialDate, previousAd);
        expect(count('authorize'), 0);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'rapid dial changes survive immediate exit and schedule failure rolls back',
    (t) async {
      permission = true;
      await mount(t);
      await tap(t, 'nav-action-3');
      await tap(t, 'setting-notifications');
      await tap(t, 'daily-reminder');
      final gate = Completer<bool>();
      var reject = false;
      messenger.setMockMethodCallHandler(promptChannel, (call) async {
        calls.add(call);
        if (call.method == 'schedule') {
          if (reject) {
            reject = false;
            return false;
          }
          return gate.future;
        }
        return true;
      });
      await tap(t, 'tick-8');
      await tap(t, 'tick-25');
      await tap(t, 'tick-50');
      await tap(t, 'nav-action-0');
      gate.complete(true);
      await t.pumpAndSettle();
      int planned() =>
          (calls.lastWhere((c) => c.method == 'schedule').arguments
                  as Map)['minute']
              as int;
      expect(reminderMinute(store.state.settings), 530);
      expect(planned(), 530);
      await tap(t, 'nav-action-3');
      await tap(t, 'setting-notifications');
      reject = true;
      await tap(t, 'tick-9');
      expect(reminderMinute(store.state.settings), 530);
      expect(planned(), 530);
      expect(find.textContaining('通知を更新できませんでした'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets(
    'notification preference defaults off, asks only on opt in and handles denial',
    (t) async {
      await mount(t);
      await tap(t, 'nav-action-3');
      await tap(t, 'setting-notifications');
      expect(find.text('通知時刻'), findsOneWidget);
      expect(count('authorize'), 0);
      final dial = find.byKey(const ValueKey('reminder-dial'));
      expect(find.text('OK'), findsNothing);
      expect(find.text('キャンセル'), findsNothing);
      for (final label in ['時', '分']) {
        expect(find.text(label), findsNothing);
      }
      await t.drag(dial, const Offset(30, 40), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.bySemanticsLabel('OK'), findsNothing);
      expect(reminderMinute(store.state.settings), 1260);
      await tap(t, 'daily-reminder');
      expect(find.textContaining('許可されていません'), findsOneWidget);
      expect(reminderEnabled(store.state.settings), isFalse);
      permission = true;
      await tap(t, 'daily-reminder');
      expect(reminderEnabled(store.state.settings), isTrue);
      await tap(t, 'tick-8');
      expect(reminderMinute(store.state.settings), 480);
      await tap(t, 'tick-35');
      expect(reminderMinute(store.state.settings), 515);
      expect(dial, findsOneWidget);
      final countBefore = count('schedule');
      final drag = await t.startGesture(
        t.getCenter(find.byKey(const ValueKey('tick-0'))),
      );
      await drag.moveTo(t.getCenter(find.byKey(const ValueKey('tick-15'))));
      await drag.moveTo(t.getCenter(find.byKey(const ValueKey('tick-35'))));
      await t.pump();
      expect(count('schedule'), countBefore);
      await drag.up();
      await t.pumpAndSettle();
      expect(count('schedule'), countBefore + 1);
      expect(
        (calls.lastWhere((c) => c.method == 'schedule').arguments
            as Map)['minute'],
        515,
      );
      permission = false;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.textContaining('許可されていません'), findsOneWidget);
      await tap(t, 'daily-reminder');
      expect(count('authorize'), 2);
      expect(calls.lastWhere((c) => c.method == 'schedule').arguments, {
        'enabled': false,
      });
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'cold and warm notification taps return home without writing a draft',
    (t) async {
      cold = true;
      await mount(t);
      expect(count('ready'), 1);
      await tap(t, 'nav-action-3');
      await tap(t, 'setting-notifications');
      await notification(t);
      expect(find.byKey(const ValueKey('diary-home')), findsOneWidget);
      await tap(t, 'home-write');
      await t.tap(find.text('この点数で次へ'));
      await t.pumpAndSettle();
      await tap(t, 'choose-manual');
      await t.enterText(find.byKey(const ValueKey('modal-input')), '書きかけの本文');
      await notification(t);
      await t.tap(find.text('入力を続ける'));
      await t.pumpAndSettle();
      // The answered tap must not pull the editor away later.
      await t.enterText(find.byKey(const ValueKey('modal-input')), '');
      await t.pumpAndSettle();
      await tap(t, 'input-close');
      expect(find.byType(DiaryEditor), findsOneWidget);
      await tap(t, 'choose-manual');
      await t.enterText(find.byKey(const ValueKey('modal-input')), '書きかけの本文');
      await notification(t);
      await tap(t, 'discard-unsaved');
      expect(find.byKey(const ValueKey('diary-home')), findsOneWidget);
      expect(store.state.drafts[dateKey(now)], isNull);
      expect(store.draftWrites, 0);
      expect(ads.returns, 0);
      expect(count('review'), 0);
      await t.pumpWidget(const SizedBox());
    },
  );
}
