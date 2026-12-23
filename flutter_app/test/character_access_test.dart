import 'billing_fixture.dart' show verifiedMembership;

import 'dart:async';
import 'dart:ui' as ui;

import 'package:oshaberi_nikki/domain/ui_theme.dart';
import 'package:oshaberi_nikki/ui/theme.dart';
import 'package:oshaberi_nikki/ui/theme_catalog.dart' show uiContrast;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/additional_cast.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/data/diary_store.dart';
import 'package:oshaberi_nikki/services/ads.dart';
import 'package:oshaberi_nikki/services/character_access.dart';
import 'package:oshaberi_nikki/services/premium_access.dart';
import 'package:oshaberi_nikki/ui/app.dart';

import 'editor_test.dart' show MemoryStore, NoAds;
import 'fixtures.dart';
import 'grid_order.dart';

class WeekStore extends MemoryStore {
  bool failSettings = false;
  int writes = 0;
  Completer<void>? settingsGate;
  @override
  Future<DiaryState> updateSettings(
    Map<String, dynamic> Function(DiarySettings) change,
  ) async {
    writes++;
    if (settingsGate != null) await settingsGate!.future;
    if (failSettings) throw StateError('disk full');
    return super.updateSettings(change);
  }
}

class WeekAds extends NoAds implements EarnedRewardDetails {
  WeekAds(this.rewardEarnedAtUtc);
  bool earned = false;
  int requests = 0;
  Completer<void>? watching;
  @override
  final DateTime rewardEarnedAtUtc;
  @override
  String get rewardGrantId => 'fixed-earned-grant';
  @override
  Future<bool> reward({bool Function()? canPresent}) async {
    requests++;
    if (watching != null) await watching!.future;
    return earned;
  }
}

class PresentedAds extends DiaryAds {
  PresentedAds(super.store);
  @override
  bool presentingFullScreen = true;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final at = DateTime(2026, 12, 18, 10).toUtc(),
      end = DateTime(2026, 12, 25).toUtc();
  late CharacterCatalog catalog;
  setUpAll(
    () async => catalog = CharacterCatalog(
      jsonMap(
        jsonDecode(await rootBundle.loadString('assets/characters.json')),
      ),
    ),
  );
  DiarySettings grant(DiarySettings s, String id) => DiarySettings({
    ...s.stored,
    ...earnedCharacterUpdate(s, id, at, grantId: 'grant-$id', now: at),
  });
  test(
    'each new reward is independent and expires to the designated character',
    () {
      expect(additionalFallbacks, hasLength(62));
      for (final id in [
        'chikage',
        'kureha',
        'mitsuka',
        'ritsu',
        'sae',
        'rinka',
        'shizuru',
        'natsume',
        'suzu',
        'iori',
        'kasumi',
        'akane',
        'chitose',
        'sayuri',
        'reika',
        'momoka',
        'rui',
        'hinata',
        'yura',
      ]) {
        expect(additionalFallbacks[id], 'miria');
      }
      for (final id in [
        'masato',
        'keisuke',
        'itsuki',
        'souta',
        'minho',
        'yujin',
        'seojin',
        'haneul',
        'asahi',
        'jun',
        'riku',
      ]) {
        expect(additionalFallbacks[id], 'leon');
      }
      expect(catalog.characters, hasLength(82));
      final base = DiarySettings({
        'unlockedCharacterIds': ['serina'],
        'unknown': 42,
      });
      for (final entry in additionalFallbacks.entries) {
        final id = entry.key;
        final earned = grant(base, id);
        expect(
          additionalFallbacks.keys.where(
            (k) => regularCharacterAvailable(earned, k, now: at),
          ),
          [id],
        );
        expect(
          regularSelected(
            earned,
            now: end.subtract(const Duration(microseconds: 1)),
          ),
          id,
        );
        expect(regularSelected(earned, now: end), entry.value);
        expect(earned.unlocked, contains('serina'));
        expect(earned.fields['unknown'], 42);
        final stale = DiarySettings({
          ...base.stored,
          'premiumTest': {'enabled': true},
          'selectedCharacterId': id,
        });
        expect(effectiveSelected(stale, now: end), entry.value);
      }
    },
  );
  test(
    'local calendar includes the earned day and freezes expiry across retries',
    () {
      for (final local in [
        DateTime(2026, 12, 31, 23, 59, 59, 999, 999),
        DateTime(2028, 2, 27, 0, 0),
        DateTime(2026, 3, 6, 16),
        DateTime(2026, 10, 30, 23),
      ]) {
        final expected = DateTime(
          local.year,
          local.month,
          local.day + 7,
        ).toUtc();
        final period = RewardPeriod.earned(local.toUtc());
        expect(period.end, expected);
        final retry = DateTime(local.year, local.month, local.day + 1);
        final state = DiarySettings(
          earnedCharacterUpdate(
            DiarySettings(),
            'kaito',
            local,
            period: period,
            grantId: 'one',
            now: retry,
          ),
        );
        expect(rewardExpiry(state, 'kaito'), expected);
        expect(rewardRemainingDays(state, 'kaito', local), 7);
        for (var i = 1; i <= 7; i++) {
          final midnight = DateTime(local.year, local.month, local.day + i);
          expect(
            rewardRemainingDays(
              state,
              'kaito',
              midnight.subtract(const Duration(microseconds: 1)),
            ),
            8 - i,
          );
          expect(rewardRemainingDays(state, 'kaito', midnight), 7 - i);
        }
        expect(
          () => earnedCharacterUpdate(
            state,
            'kaito',
            expected,
            grantId: 'one',
            now: expected,
          ),
          throwsStateError,
        );
        expect(
          () => earnedCharacterUpdate(
            DiarySettings(),
            'kaito',
            local,
            period: period,
            grantId: 'one',
            now: expected,
          ),
          throwsStateError,
        );
      }
    },
  );
  test('legacy 168 hours survive alongside calendar grants and malformed periods fail closed', () {
    final legacyEnd = at.add(const Duration(hours: 168));
    final old = {
      'grantId': 'legacy',
      'grantedAt': at.toIso8601String(),
      'expiresAt': legacyEnd.toIso8601String(),
    };
    DiarySettings make(Map<String, dynamic> record) => DiarySettings({
      'rewardCharacterGrants': {
        'version': 1,
        'byId': {'kaito': record},
      },
    });
    final legacy = make(old);
    expect(regularCharacterAvailable(legacy, 'kaito', now: end), isTrue);
    expect(rewardRemainingDays(legacy, 'kaito', end), 1);
    expect(regularCharacterAvailable(legacy, 'kaito', now: legacyEnd), isFalse);
    final both = grant(legacy, 'nyao');
    expect(rewardGrants(both)['kaito'], old);
    expect(rewardExpiry(both, 'kaito'), legacyEnd);
    expect(rewardExpiry(both, 'nyao'), end);
    final fresh = jsonMap(rewardGrants(both)['nyao']);
    for (final malformed in [
      {
        ...fresh,
        'expiresAt': end.add(const Duration(minutes: 1)).toIso8601String(),
      },
      {...fresh, 'calendarV1': null},
      {
        ...fresh,
        'calendarV1': {'startOffsetMinutes': 9999, 'endOffsetMinutes': 0},
      },
      {...old, 'expiresAt': end.toIso8601String()},
    ]) {
      expect(rewardExpiry(make(malformed), 'kaito'), isNull);
    }
    // DST change in a different zone from the viewer's current one.
    final us = make({
      'grantId': 'spring',
      'grantedAt': '2026-03-07T22:15:00Z',
      'expiresAt': '2026-03-14T04:00:00Z',
      'calendarV1': {'startOffsetMinutes': -300, 'endOffsetMinutes': -240},
    });
    expect(rewardExpiry(us, 'kaito'), DateTime.utc(2026, 3, 14, 4));
  });
  test('seven-day boundary and explicit fallback coverage preserve permanent free and unknown fields', () {
    final original = DiarySettings({
      'selectedCharacterId': 'miria',
      'unlockedCharacterIds': ['serina'],
      'unknown': {'keep': true},
    });
    expect(characterFallbacks.keys.toSet(), {
      ...catalog.characters.map((c) => c['id']),
      ...additionalFallbacks.keys,
    });
    for (final id in ['leon', 'miria', 'himari', 'chiyobaa', 'serina']) {
      expect(
        regularCharacterAvailable(
          original,
          id,
          now: end.add(const Duration(days: 100)),
        ),
        true,
      );
    }
    for (final pair in [
      ('kaito', 'leon'),
      ('tsubaki', 'miria'),
      ('nyao', 'miria'),
      ('pochi', 'leon'),
      ('pontarou', 'leon'),
      ('lulu', 'leon'),
      ('pandamaru', 'leon'),
    ]) {
      final s = grant(original, pair.$1);
      expect(
        regularCharacterAvailable(
          s,
          pair.$1,
          now: end.subtract(const Duration(microseconds: 1)),
        ),
        true,
      );
      expect(regularCharacterAvailable(s, pair.$1, now: end), false);
      expect(regularSelected(s, now: end), pair.$2);
      expect(
        regularSelected(s, now: end.add(const Duration(seconds: 1))),
        pair.$2,
      );
      expect(s.unlocked, original.unlocked);
      expect(s.stored['unknown'], original.stored['unknown']);
      expect(rewardExpiry(s, pair.$1), end);
    }
  });
  test('duplicate grant cannot extend and expired new earned reward starts fresh seven days', () {
    final s = grant(DiarySettings(), 'kaito');
    final duplicate = DiarySettings({
      ...s.stored,
      ...earnedCharacterUpdate(
        s,
        'kaito',
        at.add(const Duration(days: 1)),
        grantId: 'duplicate',
        now: at.add(const Duration(days: 1)),
      ),
    });
    expect(rewardExpiry(duplicate, 'kaito'), end);
    expect(rewardGrants(duplicate)['kaito']['grantId'], 'grant-kaito');
    final nextAt = end.add(const Duration(seconds: 1));
    final renewed = DiarySettings({
      ...s.stored,
      ...earnedCharacterUpdate(
        s,
        'kaito',
        nextAt,
        grantId: 'second-ad',
        now: nextAt,
      ),
    });
    expect(rewardExpiry(renewed, 'kaito'), DateTime(2027, 1, 1).toUtc());
    expect(renewed.unlocked, s.unlocked);
    expect(
      () => earnedCharacterUpdate(s, 'kaito', at, grantId: 'old', now: end),
      throwsStateError,
    );
  });
  test('unrecognized lease version and malformed normalized dates grant nothing and remain raw', () {
    final raw = {
      'version': 99,
      'byId': {
        'kaito': {'keep': true},
      },
    };
    final s = DiarySettings({
      'selectedCharacterId': 'kaito',
      'rewardCharacterGrants': raw,
    });
    expect(regularCharacterAvailable(s, 'kaito', now: at), false);
    expect(
      () => earnedCharacterUpdate(s, 'kaito', at, grantId: 'earned', now: at),
      throwsFormatException,
    );
    expect(s.stored['rewardCharacterGrants'], raw);
    final bad = DiarySettings({
      'rewardCharacterGrants': {
        'version': 1,
        'byId': {
          'kaito': {
            'grantedAt': '2026-02-30T00:00:00Z',
            'expiresAt': '2026-03-09T00:00:00Z',
          },
        },
      },
    });
    expect(rewardExpiry(bad, 'kaito'), isNull);
  });
  test('verified rights expire without modifying existing grants', () async {
    final s = grant(DiarySettings({'selectedCharacterId': 'miria'}), 'kaito');
    final before = s.stored;
    await verifiedMembership();
    expect(effectiveSelected(s, now: end), 'kaito');
    await verifiedMembership(paid: false);
    expect(
      effectiveSelected(s, now: end.subtract(const Duration(seconds: 1))),
      'kaito',
    );
    expect(effectiveSelected(s, now: end), 'leon');
    expect(s.stored, before);
  });
  for (final afterRename in [false, true]) {
    test(
      'atomic grant retry retains same receipt after ${afterRename ? 'post-rename' : 'pre-publication'} failure',
      () async {
        final dir = await Directory.systemTemp.createTemp(
          'oshaberi-week-owned-',
        );
        try {
          final first = DiaryStore(dir, FakeLegacy(oldFixture()));
          await first.open();
          final before = first.state;
          final broken = DiaryStore(
            dir,
            FakeLegacy({}),
            beforePublish: afterRename
                ? null
                : () async => throw StateError('disk full'),
            afterRename: afterRename
                ? () async => throw StateError('readback unavailable')
                : null,
          );
          await broken.open();
          await expectLater(
            broken.updateSettings(
              (s) => earnedCharacterUpdate(
                s,
                'kaito',
                at,
                grantId: 'one-earned',
                now: at,
              ),
            ),
            throwsStateError,
          );
          final retry = DiaryStore(dir, FakeLegacy({}));
          await retry.open();
          await retry.updateSettings(
            (s) => earnedCharacterUpdate(
              s,
              'kaito',
              at,
              grantId: 'one-earned',
              now: at.add(const Duration(hours: 1)),
            ),
          );
          expect(rewardExpiry(retry.state.settings, 'kaito'), end);
          expect(
            rewardGrants(retry.state.settings)['kaito']['grantId'],
            'one-earned',
          );
          expect(retry.state.settings.unlocked, before.settings.unlocked);
          expect(retry.state.legacyRaw, before.legacyRaw);
          expect(
            retry.state.entries.map((k, v) => MapEntry(k, v.fields)),
            before.entries.map((k, v) => MapEntry(k, v.fields)),
          );
          expect(retry.state.drafts, before.drafts);
        } finally {
          await dir.delete(recursive: true);
        }
      },
    );
  }
  Finder pick(String id) => find.byKey(ValueKey('character-select-$id'));
  (String?, Color?, Color?) appearance(WidgetTester t, Finder button) {
    final material = t.widget<Material>(
      find.descendant(of: button, matching: find.byType(Material)).first,
    );
    final label = find.descendant(of: button, matching: find.byType(Text));
    return (
      t.widget<Text>(label).data,
      material.color,
      DefaultTextStyle.of(t.element(label)).style.color,
    );
  }

  testWidgets(
    'all picker themes keep reward prominent and text legible at 320px',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final store = WeekStore();
      await store.updateSettings((_) => {'selectedCharacterId': 'miria'});
      for (final kind in [null, ...UiThemeKind.values]) {
        await t.pumpWidget(
          MaterialApp(
            theme: DiaryTheme.forKind(kind),
            home: Scaffold(
              body: CharacterPicker(
                store: store,
                catalog: catalog,
                ads: NoAds(),
                onChange: () {},
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final sort = find.byKey(const ValueKey('character-sort'));
        expect(t.getRect(sort).right, 312);
        expect(find.text('長押しで紹介・利用期限'), findsNothing);
        final active = appearance(t, pick('miria')),
            available = appearance(t, pick('himari')),
            locked = appearance(t, pick('sakura'));
        expect(locked.$1, '広告で7日');
        for (final item in [active, available, locked]) {
          expect(
            uiContrast(item.$2!, item.$3!),
            greaterThanOrEqualTo(4.5),
            reason: '$kind $item',
          );
        }
        expect(uiContrast(active.$2!, locked.$2!), greaterThanOrEqualTo(4.5));
        expect(uiContrast(active.$2!, available.$2!), lessThan(2));
        expect(t.takeException(), isNull);
      }
    },
  );
  testWidgets(
    'portrait zoom leaves the card, remaining days and button in place',
    (t) async {
      await t.binding.setSurfaceSize(const Size(393, 852));
      addTearDown(() => t.binding.setSurfaceSize(null));
      Future<List<Rect>> firstCard(String id) async {
        final store = WeekStore();
        store.current = store.current.copy(
          settings: grant(DiarySettings(), id),
        );
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CharacterPicker(
                key: ValueKey(id),
                store: store,
                catalog: catalog,
                ads: WeekAds(at),
                clock: () => at,
                onChange: () {},
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(gridOrder(t).first, id);
        final card = find.byKey(ValueKey('character-card-$id'));
        return [
          t.getRect(card),
          t.getRect(
            find.descendant(of: card, matching: find.byType(CharacterPortrait)),
          ),
          t.getRect(find.descendant(of: card, matching: find.text('あと7日'))),
          t.getRect(pick(id)),
        ];
      }

      final reference = await firstCard('sakura');
      expect(await firstCard('okanemochi'), reference);
    },
  );
  testWidgets('whole card acts on tap and opens details only on hold', (
    t,
  ) async {
    final store = WeekStore(), ads = WeekAds(at);
    await store.updateSettings((_) => {'selectedCharacterId': 'miria'});
    store.writes = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CharacterPicker(
            store: store,
            catalog: catalog,
            ads: ads,
            onChange: () {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    Finder card(String id) => find.byKey(ValueKey('character-card-$id'));
    Finder portrait(String id) =>
        find.descendant(of: card(id), matching: find.byType(CharacterPortrait));
    Finder name(String id) =>
        find.descendant(of: card(id), matching: find.byType(Text)).first;
    final before = gridOrder(t);
    final dialog = find.byKey(const ValueKey('character-details'));
    Future<void> verifyDetails(String id) async {
      await t.pumpAndSettle();
      expect(dialog, findsOneWidget);
      final images = find.descendant(
        of: dialog,
        matching: find.byType(CharacterPortrait),
      );
      expect(images, findsNWidgets(5));
      expect(
        t.widgetList<CharacterPortrait>(images).every((p) => p.id == id),
        isTrue,
      );
      expect(find.text('キャンセル'), findsNothing);
      await t.tap(find.text('閉じる'));
      await t.pumpAndSettle();
      expect(dialog, findsNothing);
      expect(gridOrder(t), before);
      expect(store.writes, 0);
      expect(ads.requests, 0);
    }

    for (final id in ['miria', 'himari', 'sakura']) {
      await t.longPress(portrait(id));
      await verifyDetails(id);
      await t.longPress(name(id));
      await verifyDetails(id);
      final r = t.getRect(pick(id));
      for (final pos in [
        r.centerLeft - const Offset(1, 0),
        r.bottomCenter + const Offset(0, 1),
        r.topCenter - const Offset(0, 1),
        t.getTopLeft(card(id)) + const Offset(2, 2),
      ]) {
        await t.longPressAt(pos);
        await verifyDetails(id);
      }
      await t.longPress(pick(id));
      await verifyDetails(id);
    }
    // A second pointer can arrive before the first modal barrier is built.
    final first = await t.startGesture(t.getCenter(portrait('miria')));
    final other = await t.startGesture(t.getCenter(portrait('himari')));
    final unlock = await t.startGesture(t.getCenter(pick('sakura')));
    await t.pump(const Duration(milliseconds: 600));
    expect(dialog, findsNothing);
    await first.up();
    await other.up();
    await unlock.up();
    await t.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(find.text('キャンセル'), findsNothing);
    expect(store.writes, 0);
    expect(ads.requests, 0);
    await t.tap(portrait('miria'));
    await t.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(store.writes, 0);
    await t.tap(name('sakura'));
    await t.pumpAndSettle();
    expect(dialog, findsNothing);
    expect(find.text('広告を見る'), findsOneWidget);
    await t.tap(find.text('キャンセル'));
    await t.pumpAndSettle();
    expect(store.writes, 0);
    expect(ads.requests, 0);
    await t.tapAt(t.getTopLeft(card('himari')) + const Offset(2, 2));
    await t.pumpAndSettle();
    expect(gridOrder(t).first, 'miria');
    expect(store.state.settings.fields['selectedCharacterId'], 'himari');
    await t.tap(pick('miria'));
    await t.pumpAndSettle();
    expect(gridOrder(t).first, 'miria');
    expect(store.writes, 2);
  });

  testWidgets('one accessible card exposes selection and long press details', (
    t,
  ) async {
    final store = WeekStore(), ads = WeekAds(at);
    await store.updateSettings((_) => {'selectedCharacterId': 'miria'});
    store.writes = 0;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CharacterPicker(
            store: store,
            catalog: catalog,
            ads: ads,
            onChange: () {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    Finder node(String kind, String id) =>
        find.byKey(ValueKey('character-$kind-$id'));
    Future<void> activate(String id, ui.SemanticsAction action) async {
      final n = t.getSemantics(node('info', id));
      n.owner!.performAction(n.id, action);
      await t.pumpAndSettle();
    }

    for (final id in ['miria', 'himari', 'sakura']) {
      final info = node('info', id);
      final data = t.getSemantics(info).getSemanticsData();
      expect(
        data.label,
        contains({'miria': '選択中', 'himari': '選ぶ', 'sakura': '広告で7日'}[id]!),
      );
      expect(data.hasAction(ui.SemanticsAction.longPress), isTrue);
      expect(data.hasAction(ui.SemanticsAction.tap), id != 'miria');
      expect(t.getRect(info), t.getRect(node('card', id)));
    }
    await activate('miria', ui.SemanticsAction.longPress);
    expect(find.text('閉じる'), findsOneWidget);
    await t.tap(find.text('閉じる'));
    await t.pumpAndSettle();
    await activate('sakura', ui.SemanticsAction.tap);
    expect(find.text('キャンセル'), findsOneWidget);
    await t.tap(find.text('キャンセル'));
    await t.pumpAndSettle();
    await activate('himari', ui.SemanticsAction.tap);
    expect(store.writes, 1);
    expect(gridOrder(t).first, 'miria');
    expect(store.state.settings.fields['selectedCharacterId'], 'himari');
    expect(ads.requests, 0);
  });
  testWidgets(
    'scroll gestures never open details or trigger the button and reading retains offset',
    (t) async {
      final store = WeekStore(), ads = WeekAds(at);
      await store.updateSettings((_) => {'selectedCharacterId': 'miria'});
      store.writes = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CharacterPicker(
              store: store,
              catalog: catalog,
              ads: ads,
              onChange: () {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final position = t
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      final before = gridOrder(t);
      for (final target in [
        pick('sakura'),
        find.byKey(const ValueKey('character-info-sakura')),
      ]) {
        position.jumpTo(0);
        await t.pumpAndSettle();
        await t.drag(target, const Offset(0, -95));
        await t.pumpAndSettle();
        expect(position.pixels, greaterThan(0));
        expect(find.text('閉じる'), findsNothing);
        expect(find.text('キャンセル'), findsNothing);
      }
      position.jumpTo(140);
      await t.pumpAndSettle();
      final offset = position.pixels;
      await t.longPress(find.byKey(const ValueKey('character-info-sakura')));
      await t.pumpAndSettle();
      await t.tap(find.text('閉じる'));
      await t.pumpAndSettle();
      expect(position.pixels, offset);
      expect(gridOrder(t), before);
      expect(store.writes, 0);
      expect(ads.requests, 0);
    },
  );
  testWidgets(
    'hold opens at 500ms while drags, cancel and momentum stay inert',
    (t) async {
      await t.binding.setSurfaceSize(const Size(393, 852));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final store = WeekStore(), ads = WeekAds(at);
      await store.updateSettings((_) => {'selectedCharacterId': 'miria'});
      store.writes = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CharacterPicker(
              store: store,
              catalog: catalog,
              ads: ads,
              onChange: () {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final position = t
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      final before = gridOrder(t);
      final body = find.byKey(const ValueKey('character-info-sakura'));
      final dialog = find.byKey(const ValueKey('character-details'));
      void quiet() {
        expect(dialog, findsNothing);
        expect(find.text('キャンセル'), findsNothing);
        expect(store.writes, 0);
        expect(ads.requests, 0);
        expect(gridOrder(t), before);
      }

      Future<void> reset() async {
        position.jumpTo(0);
        await t.pumpAndSettle();
        quiet();
      }

      for (final target in [
        body,
        pick('sakura'),
        pick('himari'),
        pick('miria'),
      ]) {
        for (final delta in [
          const Offset(0, -8),
          const Offset(8.1, 0),
          const Offset(5, 7),
        ]) {
          final g = await t.startGesture(t.getCenter(target));
          await g.moveBy(delta);
          await g.moveBy(-delta);
          await t.pump(const Duration(milliseconds: 550));
          quiet();
          await g.up();
          await t.pumpAndSettle();
          quiet();
        }
        final slow = await t.startGesture(t.getCenter(target));
        for (var i = 0; i < 10; i++) {
          await slow.moveBy(const Offset(0, -1));
          await t.pump(const Duration(milliseconds: 45));
          quiet();
        }
        await slow.up();
        await t.pumpAndSettle();
        quiet();
        final held = await t.startGesture(t.getCenter(target));
        await t.pump(const Duration(milliseconds: 499));
        quiet();
        await t.pump(const Duration(milliseconds: 1));
        await t.pump();
        expect(dialog, findsOneWidget);
        await t.pump(const Duration(seconds: 1));
        expect(dialog, findsOneWidget);
        await held.up();
        await t.pumpAndSettle();
        expect(dialog, findsOneWidget);
        expect(store.writes, 0);
        expect(ads.requests, 0);
        await t.tap(find.text('閉じる'));
        await t.pumpAndSettle();
        quiet();
        await t.drag(target, const Offset(0, 75));
        await t.pumpAndSettle();
        quiet();
        final cancelled = await t.startGesture(t.getCenter(target));
        await cancelled.cancel();
        await t.pump(const Duration(milliseconds: 600));
        await t.pumpAndSettle();
        quiet();
      }
      position.jumpTo(position.maxScrollExtent);
      await t.pumpAndSettle();
      await t.drag(pick(before.last), const Offset(0, -80));
      await t.pumpAndSettle();
      quiet();
      await reset();
      final info = find.byKey(const ValueKey('character-info-reina'));
      for (final target in [info, pick('reina')]) {
        await t.fling(body, const Offset(0, -160), 1500);
        await t.pump(const Duration(milliseconds: 32));
        expect(position.isScrollingNotifier.value, isTrue);
        // Aim at the moving card, not the place it occupied before the fling.
        final stop = t.getCenter(target);
        expect(t.getRect(find.byType(GridView)).contains(stop), isTrue);
        await t.tapAt(stop);
        await t.pumpAndSettle();
        quiet();
        expect(position.isScrollingNotifier.value, isFalse);
        await t.tap(target);
        await t.pumpAndSettle();
        expect(find.text('キャンセル'), findsOneWidget);
        await t.tap(find.text('キャンセル'));
        await t.pumpAndSettle();
        await reset();
      }
      for (final hold in [0, 499, 500, 850]) {
        final g = await t.startGesture(t.getCenter(body));
        await g.moveBy(const Offset(0, 7.9));
        await t.pump(Duration(milliseconds: hold));
        await t.pump();
        expect(dialog, hold >= 500 ? findsOneWidget : findsNothing);
        await g.up();
        await t.pumpAndSettle();
        expect(dialog, hold >= 500 ? findsOneWidget : findsNothing);
        await t.tap(find.text(hold >= 500 ? '閉じる' : 'キャンセル'));
        await t.pumpAndSettle();
        quiet();
      }
      final unlock = await t.startGesture(t.getCenter(pick('sakura')));
      await unlock.moveBy(const Offset(3, 4));
      await unlock.up();
      await t.pumpAndSettle();
      expect(find.text('キャンセル'), findsOneWidget);
      await t.tap(find.text('キャンセル'));
      await t.pumpAndSettle();
      quiet();
      final select = await t.startGesture(t.getCenter(pick('himari')));
      await select.moveBy(const Offset(-3, 2));
      await select.up();
      await t.pumpAndSettle();
      expect(store.writes, 1);
      expect(gridOrder(t).first, 'miria');
      expect(store.state.settings.fields['selectedCharacterId'], 'himari');
      expect(ads.requests, 0);
    },
    variant: TargetPlatformVariant({
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );
  testWidgets(
    'details show five portraits and unlock directly with one receipt',
    (t) async {
      await t.binding.setSurfaceSize(const Size(393, 852));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final store = WeekStore(), ads = WeekAds(at);
      await store.updateSettings((_) => {'selectedCharacterId': 'miria'});
      store.writes = 0;
      Future<void> mount() async {
        await t.pumpWidget(
          MaterialApp(
            theme: DiaryTheme.light,
            home: Scaffold(
              body: CharacterPicker(
                store: store,
                catalog: catalog,
                ads: ads,
                clock: () => at,
                onChange: () {},
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      await mount();
      final dialog = find.byKey(const ValueKey('character-details'));
      final action = find.byKey(const ValueKey('details-action'));
      Future<void> open(String id) async {
        await t.longPress(find.byKey(ValueKey('character-info-$id')));
        await t.pumpAndSettle();
        final portraits = find.descendant(
          of: dialog,
          matching: find.byType(CharacterPortrait),
        );
        expect(
          t.widgetList<CharacterPortrait>(portraits).map((p) => p.expression),
          ['normal', 'joy', 'anger', 'concern', 'content'],
        );
        expect(
          t.widgetList<CharacterPortrait>(portraits).every((p) => p.id == id),
          isTrue,
        );
        expect(
          t.getSize(portraits.first).height,
          greaterThan(t.getSize(portraits.last).height),
        );
        for (var i = 1; i <= 4; i++) {
          expect(
            t.getTopLeft(portraits.at(i)).dy,
            t.getTopLeft(portraits.last).dy,
          );
          if (i > 1) {
            expect(
              t.getCenter(portraits.at(i)).dx,
              greaterThan(t.getCenter(portraits.at(i - 1)).dx),
            );
          }
        }
      }

      Future<void> close() async {
        await t.tap(find.text('閉じる'));
        await t.pumpAndSettle();
      }

      await open('himari');
      expect(action, findsNothing);
      await close();
      await open('sakura');
      expect(
        t.getCenter(find.text('閉じる')).dx,
        lessThan(t.getCenter(action).dx),
      );
      expect(
        t.getBottomLeft(find.text('広告で7日間解放')).dy,
        lessThan(t.getTopLeft(action).dy),
      );
      await t.tap(action);
      await t.pumpAndSettle();
      expect(ads.requests, 1);
      expect(store.writes, 0);
      expect(dialog, findsNothing);
      expect(find.text('キャンセル'), findsNothing);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      ads.earned = true;
      ads.watching = Completer<void>();
      store.failSettings = true;
      await open('sakura');
      await t.tap(action);
      await t.tap(action, warnIfMissed: false);
      await t.pumpAndSettle();
      expect(ads.requests, 2);
      await t.tap(pick('sakura'));
      await t.pumpAndSettle();
      expect(ads.requests, 2);
      ads.watching!.complete();
      await t.pumpAndSettle();
      expect(store.writes, 1);
      expect(rewardExpiry(store.state.settings, 'sakura'), isNull);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      await open('sakura');
      expect(find.text('広告を見る'), findsNothing);
      expect(
        find.descendant(of: action, matching: find.text('保存再試行')),
        findsOneWidget,
      );
      store.failSettings = false;
      await t.tap(action);
      await t.pumpAndSettle();
      expect(ads.requests, 2);
      expect(store.writes, 2);
      expect(gridOrder(t).first, 'miria');
      expect(store.state.settings.fields['selectedCharacterId'], 'sakura');
      expect(rewardExpiry(store.state.settings, 'sakura'), end);
      await open('sakura');
      expect(action, findsNothing);
      expect(
        find.descendant(of: dialog, matching: find.text('あと7日')),
        findsOneWidget,
      );
      expect(find.textContaining('まで'), findsNothing);
      await close();
      await verifiedMembership();
      await mount();
      await open('tsubaki');
      expect(action, findsNothing);
      expect(find.text('広告で7日間解放'), findsNothing);
      await close();
      expect(ads.requests, 2);
    },
  );
  testWidgets(
    'available details close anywhere once without touching the card behind them',
    (t) async {
      await t.binding.setSurfaceSize(const Size(393, 852));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final store = WeekStore(), ads = WeekAds(at);
      final dialog = find.byKey(const ValueKey('character-details'));
      Finder inside(Finder target) =>
          find.descendant(of: dialog, matching: target);
      final portraits = inside(find.byType(CharacterPortrait));
      final close = inside(find.text('閉じる'));
      for (final mode in ['free', 'permanent', 'reward', 'premium']) {
        final initial = DiarySettings({
          'selectedCharacterId': 'miria',
          'unlockedCharacterIds': ['serina'],
        });
        final id = switch (mode) {
          'free' => 'himari',
          'permanent' => 'serina',
          _ => 'sakura',
        };
        final settings = switch (mode) {
          'reward' => DiarySettings({
            ...grant(initial, id).stored,
            'selectedCharacterId': 'miria',
          }),
          _ => initial,
        };
        if (mode == 'premium') await verifiedMembership();
        store.current = store.current.copy(settings: settings);
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CharacterPicker(
                key: ValueKey(mode),
                store: store,
                catalog: catalog,
                ads: ads,
                clock: () => at,
                onChange: () {},
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final order = gridOrder(t);
        final behind = t.getCenter(pick('miria'));
        for (final area in [
          'large',
          'small',
          'text',
          'padding',
          'outside',
          'close',
          if (mode == 'reward') 'days',
        ]) {
          await t.longPress(find.byKey(ValueKey('character-info-$id')));
          await t.pumpAndSettle();
          expect(t.getCenter(close).dx, lessThan(196.5));
          expect(t.getCenter(inside(find.text('選ぶ'))).dx, greaterThan(196.5));
          expect(
            inside(find.textContaining('あと')),
            mode == 'reward' ? findsOneWidget : findsNothing,
          );
          expect(inside(find.text('広告を見る')), findsNothing);
          final surface = t.getRect(inside(find.byType(SingleChildScrollView)));
          final point = switch (area) {
            'large' => t.getCenter(portraits.first),
            'small' => t.getCenter(portraits.last),
            'text' => t.getCenter(inside(find.text(catalog.name(id)))),
            'days' => t.getCenter(inside(find.text('あと7日'))),
            'padding' => surface.centerLeft + const Offset(6, 0),
            'outside' => behind,
            _ => t.getCenter(close),
          };
          await t.tapAt(point);
          await t.pumpAndSettle();
          expect(dialog, findsNothing, reason: '$mode $area');
          expect(gridOrder(t), order);
          expect(store.writes, 0);
          expect(ads.requests, 0);
          expect(find.text('キャンセル'), findsNothing);
        }
        await t.longPress(find.byKey(ValueKey('character-info-$id')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('details-select')));
        await t.pumpAndSettle();
        expect(dialog, findsNothing);
        expect(gridOrder(t), order);
        expect(store.state.settings.fields['selectedCharacterId'], id);
        expect(store.writes, 1);
        expect(ads.requests, 0);
        store.writes = 0;
      }
    },
  );

  final selectDetails = find.byKey(const ValueKey('details-select'));
  Future<void> openInfo(WidgetTester t, String id) async {
    await t.longPress(find.byKey(ValueKey('character-info-$id')));
    await t.pumpAndSettle();
  }

  testWidgets(
    'details ignore selected taps and drags, retry once after failure',
    (t) async {
      final store = WeekStore(), ads = WeekAds(at);
      var changes = 0;
      store.current = store.current.copy(
        settings: DiarySettings({'selectedCharacterId': 'miria'}),
      );
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CharacterPicker(
              store: store,
              catalog: catalog,
              ads: ads,
              clock: () => at,
              onChange: () {
                changes++;
              },
            ),
          ),
        ),
      );
      await openInfo(t, 'miria');
      expect(
        find.descendant(of: selectDetails, matching: find.text('選択中')),
        findsOneWidget,
      );
      expect(t.widget<FilledButton>(selectDetails).onPressed, isNull);
      await t.tap(selectDetails);
      await t.pumpAndSettle();
      expect(selectDetails, findsOneWidget);
      await t.tap(find.text('閉じる'));
      await t.pumpAndSettle();
      await openInfo(t, 'himari');
      final g = await t.startGesture(t.getCenter(selectDetails));
      await g.moveBy(const Offset(10, 0));
      await g.up();
      await t.pumpAndSettle();
      expect(store.writes, 0);
      store.failSettings = true;
      await t.tap(selectDetails);
      await t.pumpAndSettle();
      expect(find.textContaining('選択を保存できません'), findsOneWidget);
      expect(gridOrder(t).first, 'miria');
      store.failSettings = false;
      store.settingsGate = Completer<void>();
      await t.tap(selectDetails);
      await t.tap(selectDetails);
      expect(store.writes, 2);
      expect(changes, 0);
      store.settingsGate!.complete();
      await t.pumpAndSettle();
      expect(selectDetails, findsNothing);
      expect(gridOrder(t).first, 'miria');
      expect(store.state.settings.fields['selectedCharacterId'], 'himari');
      expect(changes, 1);
      await openInfo(t, 'miria');
      store.settingsGate = Completer<void>();
      await t.tap(selectDetails);
      await t.tap(find.text('閉じる'));
      await t.pumpAndSettle();
      store.settingsGate!.complete();
      await t.pumpAndSettle();
      expect(store.state.settings.fields['selectedCharacterId'], 'himari');
      expect(changes, 1);
      expect(ads.requests, 0);
    },
  );
  for (final queued in [false, true]) {
    testWidgets(
      'expiry during details selection never requests an ad, queued=$queued',
      (t) async {
        var now = at;
        final store = WeekStore(), ads = WeekAds(at);
        store.current = store.current.copy(
          settings: DiarySettings({
            ...grant(DiarySettings(), 'sakura').stored,
            'selectedCharacterId': 'miria',
          }),
        );
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CharacterPicker(
                store: store,
                catalog: catalog,
                ads: ads,
                clock: () => now,
                onChange: () {},
              ),
            ),
          ),
        );
        await openInfo(t, 'sakura');
        if (queued) {
          store.settingsGate = Completer<void>();
          await t.tap(selectDetails);
          now = end;
          store.settingsGate!.complete();
        } else {
          final g = await t.startGesture(t.getCenter(selectDetails));
          now = end;
          await g.up();
        }
        await t.pumpAndSettle();
        expect(store.writes, queued ? 1 : 0);
        expect(store.state.settings.fields['selectedCharacterId'], 'miria');
        expect(find.text('広告を見る'), findsOneWidget);
        expect(ads.requests, 0);
      },
    );
  }
  testWidgets('details selection keeps the last card and scroll offset', (
    t,
  ) async {
    await verifiedMembership();
    final store = WeekStore();
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CharacterPicker(
            store: store,
            catalog: catalog,
            ads: WeekAds(at),
            clock: () => at,
            onChange: () {},
          ),
        ),
      ),
    );
    final id = gridOrder(t).last;
    final scroll = find.descendant(
      of: find.byKey(const ValueKey('character-list')),
      matching: find.byType(Scrollable),
    );
    final position = t.state<ScrollableState>(scroll).position;
    await t.scrollUntilVisible(
      find.byKey(ValueKey('character-info-$id')),
      180,
      scrollable: scroll,
    );
    await t.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
    final offset = position.pixels;
    final order = gridOrder(t);
    await openInfo(t, id);
    await t.tap(selectDetails);
    await t.pumpAndSettle();
    expect(position.pixels, offset);
    expect(gridOrder(t), order);
    expect(store.state.settings.fields['selectedCharacterId'], id);
  });
  testWidgets('details fit narrow large-text displays with reachable actions', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(320, 568));
    addTearDown(() => t.binding.setSurfaceSize(null));
    t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final store = WeekStore();
    await store.updateSettings((_) => {'selectedCharacterId': 'miria'});
    await t.pumpWidget(
      MaterialApp(
        theme: DiaryTheme.forKind(UiThemeKind.dark),
        home: Scaffold(
          body: CharacterPicker(
            store: store,
            catalog: catalog,
            ads: WeekAds(at),
            onChange: () {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.longPress(find.byKey(const ValueKey('character-info-sakura')));
    await t.pumpAndSettle();
    expect(
      t
          .state<ScrollableState>(
            find.descendant(
              of: find.byKey(const ValueKey('character-details')),
              matching: find.byType(Scrollable),
            ),
          )
          .position
          .maxScrollExtent,
      0,
    );
    expect(find.text('広告を見る').hitTestable(), findsOneWidget);
    expect(find.text('閉じる').hitTestable(), findsOneWidget);
    await t.tap(find.text('閉じる'));
    await t.pumpAndSettle();
    await openInfo(t, 'himari');
    expect(selectDetails.hitTestable(), findsOneWidget);
    expect(
      t.getRect(find.text('閉じる').hitTestable()).right,
      lessThan(t.getRect(selectDetails).left),
    );
    expect(t.takeException(), isNull);
  });
  testWidgets(
    'selected is inert and pending selection keeps every button stable',
    (t) async {
      await t.binding.setSurfaceSize(const Size(400, 1000));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final store = WeekStore(), ads = WeekAds(at);
      await store.updateSettings((_) => {'selectedCharacterId': 'miria'});
      store.writes = 0;
      var changes = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CharacterPicker(
              store: store,
              catalog: catalog,
              ads: ads,
              clock: () => at,
              onChange: () {
                changes++;
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final first = pick('miria'), next = pick('himari');
      final before = appearance(t, first), target = appearance(t, next);
      expect(before.$1, '選択中');
      expect(target.$1, '選ぶ');
      expect(before.$2, isNot(target.$2));

      expect(t.widget<FilledButton>(first).onPressed, isNull);
      await t.tap(first);
      await t.pumpAndSettle();
      expect(store.writes, 0);
      expect(changes, 0);
      store.settingsGate = Completer<void>();
      await t.pumpAndSettle();
      await t.tap(next);
      for (final ms in [0, 16, 80, 220]) {
        await t.pump(Duration(milliseconds: ms));
        expect(appearance(t, first), before);
        expect(appearance(t, next), target);
        expect(
          t
              .getSemantics(find.byKey(const ValueKey('character-info-himari')))
              .getSemanticsData()
              .hasAction(ui.SemanticsAction.tap),
          isTrue,
        );
        expect(find.text('確認しています…'), findsNothing);
      }
      await t.tap(next);
      expect(store.writes, 1);
      expect(changes, 0);
      store.settingsGate!.complete();
      await t.pumpAndSettle();
      expect(changes, 1);
      expect(appearance(t, first), target);
      expect(appearance(t, next), before);
      expect(gridOrder(t).take(3), ['miria', 'himari', 'chiyobaa']);
      expect(
        gridOrder(t).toSet(),
        catalog.characters.map((c) => c['id']).toSet(),
      );
      expect(t.widget<FilledButton>(next).onPressed, isNull);
      expect(ads.requests, 0);
    },
  );

  testWidgets(
    'manual sort and offset survive selected tap and failed ordinary save',
    (t) async {
      final store = WeekStore();
      await store.updateSettings((_) => {'selectedCharacterId': 'miria'});
      store.writes = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CharacterPicker(
              store: store,
              catalog: catalog,
              ads: NoAds(),
              onChange: () {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('character-sort')));
      await t.pumpAndSettle();
      final position = t
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      position.jumpTo(80);
      await t.pumpAndSettle();
      final manual = gridOrder(t);
      expect(manual.take(2), ['miria', 'leon']);
      await t.tap(pick('miria'));
      await t.pumpAndSettle();
      expect(store.writes, 0);
      expect(position.pixels, 80);
      expect(gridOrder(t), manual);
      store.failSettings = true;
      await t.tap(pick('leon'));
      await t.pumpAndSettle();
      expect(store.writes, 1);
      expect(effectiveSelected(store.state.settings), 'miria');
      expect(position.pixels, 80);
      expect(gridOrder(t), manual);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'earned false never grants; failed commit retries same reward without another ad',
    (t) async {
      var now = at;
      final store = WeekStore(), ads = WeekAds(at);
      final permanent = store.state.settings.unlocked;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CharacterPicker(
              store: store,
              catalog: catalog,
              ads: ads,
              clock: () => now,
              onChange: () {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final button = find.byKey(const ValueKey('character-select-kaito'));
      await t.scrollUntilVisible(button, 250);
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      final listPosition = t
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      final initialOffset = listPosition.pixels;
      final initialOrder = gridOrder(t);
      final initialRect = t.getRect(button);
      await t.tap(button);
      await t.pumpAndSettle();
      await t.tap(find.text('広告を見る'));
      await t.pumpAndSettle();
      expect(ads.requests, 1);
      expect(listPosition.pixels, initialOffset);
      expect(t.getRect(button), initialRect);
      expect(rewardExpiry(store.state.settings, 'kaito'), isNull);
      ads.earned = true;
      ads.watching = Completer<void>();
      final original = appearance(t, button);
      final other = pick('haru');
      final neighbour = appearance(t, other);
      store.failSettings = true;
      await t.tap(button);
      await t.pumpAndSettle();
      await t.tap(find.text('広告を見る'));
      await t.pumpAndSettle();
      for (final ms in [0, 16, 150]) {
        await t.pump(Duration(milliseconds: ms));
        expect(appearance(t, button), original);
        expect(appearance(t, other), neighbour);
        expect(find.text('確認しています…'), findsNothing);
      }
      await t.tap(button);
      await t.pump();
      expect(find.byKey(const ValueKey('unlock-dialog')), findsNothing);
      store.settingsGate = Completer<void>();
      ads.watching!.complete();
      await t.pump();
      t.element(find.byType(CharacterPicker)).markNeedsBuild();
      await t.pump(const Duration(milliseconds: 80));
      expect(appearance(t, button), original);
      expect(appearance(t, other), neighbour);
      store.settingsGate!.complete();
      await t.pumpAndSettle();
      expect(listPosition.pixels, initialOffset);
      expect(t.getRect(button), initialRect);
      expect(find.text('保存再試行'), findsOneWidget);
      expect(ads.requests, 2);
      expect(rewardExpiry(store.state.settings, 'kaito'), isNull);
      now = at.add(const Duration(hours: 1));
      store.failSettings = false;
      await t.tap(button);
      await t.pumpAndSettle();
      expect(ads.requests, 2);
      expect(rewardExpiry(store.state.settings, 'kaito'), end);
      expect(listPosition.pixels, initialOffset);
      expect(gridOrder(t), initialOrder);
      expect(store.state.settings.fields['selectedCharacterId'], 'kaito');
      expect(store.state.settings.unlocked, permanent);
      expect(
        rewardGrants(store.state.settings)['kaito']['grantId'],
        'fixed-earned-grant',
      );
      await t.tap(button);
      await t.pumpAndSettle();
      expect(ads.requests, 2);
      expect(rewardExpiry(store.state.settings, 'kaito'), end);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final config in [
    (const Size(390, 844), 1.0),
    (const Size(320, 568), 1.3),
  ]) {
    testWidgets(
      'unlock title divider equal actions and cancel no grant ${config.$1}',
      (t) async {
        t.view.physicalSize = config.$1;
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = config.$2;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final store = WeekStore(), ads = WeekAds(at);
        final before = jsonEncode(store.state.toJson());
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: CharacterPicker(
                store: store,
                catalog: catalog,
                ads: ads,
                clock: () => at,
                onChange: () {},
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final button = find.byKey(const ValueKey('character-select-pandamaru'));
        await t.scrollUntilVisible(button, 250);
        await t.ensureVisible(button);
        await t.pumpAndSettle();
        await t.tap(button);
        await t.pumpAndSettle();
        expect(find.text('ぱんだ丸を解放'), findsOneWidget);
        expect(find.text('広告を見て解放しますか？'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('unlock-dialog')),
            matching: find.byType(Divider),
          ),
          findsOneWidget,
        );
        final left = t.getRect(find.byKey(const ValueKey('unlock-cancel'))),
            right = t.getRect(find.byKey(const ValueKey('unlock-watch')));
        expect(left.width, closeTo(right.width, .01));
        expect(left.height, greaterThanOrEqualTo(48));
        expect(right.height, greaterThanOrEqualTo(48));
        expect(right.left - left.right, 16);
        expect(
          t.getCenter(find.byKey(const ValueKey('unlock-title'))).dx,
          closeTo(config.$1.width / 2, .01),
        );
        expect(t.takeException(), isNull);
        await t.tap(find.byKey(const ValueKey('unlock-cancel')));
        await t.pumpAndSettle();
        expect(ads.requests, 0);
        expect(jsonEncode(store.state.toJson()), before);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'foreground expiry preserves active manual buffer editor owner and historical data',
    (t) async {
      var now = end.subtract(const Duration(minutes: 1));
      final inputDay = targetDate(now);
      final store = WeekStore();
      store.current = store.current.copy(
        settings: grant(store.state.settings, 'kaito'),
      );
      final entries = jsonEncode(
        store.state.entries.map((k, v) => MapEntry(k, v.fields)),
      );
      await t.pumpWidget(
        DiaryApp(
          store: store,
          catalog: catalog,
          ads: NoAds(),
          clock: () => now,
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('home-write')));
      await t.pumpAndSettle();
      final owner = t.state(find.byType(DiaryEditor));
      await t.tap(find.text('この点数で次へ'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('choose-manual')));
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('modal-input')), '期限を跨いだ原文');
      now = end;
      await t.pump(const Duration(minutes: 1));
      await t.pumpAndSettle();
      expect(
        identical(
          t.state(find.byType(DiaryEditor, skipOffstage: false)),
          owner,
        ),
        true,
      );
      expect(
        t
            .widget<TextField>(find.byKey(const ValueKey('modal-input')))
            .controller!
            .text,
        '期限を跨いだ原文',
      );
      expect(store.state.settings.fields['selectedCharacterId'], 'leon');
      expect(
        jsonEncode(store.state.entries.map((k, v) => MapEntry(k, v.fields))),
        entries,
      );
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('discard-unsaved')));
      await t.pumpAndSettle();
      expect(
        t.widget<DiarySceneFrame>(find.byType(DiarySceneFrame)).character,
        'leon',
      );
      await t.tap(find.text('ホーム').last);
      await t.pumpAndSettle();
      expect(
        t
            .widget<CharacterPortrait>(
              find.byKey(const ValueKey('home-portrait')),
            )
            .id,
        'leon',
      );
      expect(store.state.drafts[inputDay], isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'full-screen dismissal between inactive and paused keeps the picker still',
    (t) async {
      final store = WeekStore();
      final ads = PresentedAds(store);
      addTearDown(ads.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CharacterPicker(
              store: store,
              catalog: catalog,
              ads: ads,
              onChange: () {},
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('character-sort')));
      await t.pumpAndSettle();
      final order = gridOrder(t);
      final position = t
          .state<ScrollableState>(find.byType(Scrollable))
          .position;
      position.jumpTo(100);
      await t.pumpAndSettle();
      final change = t.binding.handleAppLifecycleStateChanged;
      change(AppLifecycleState.inactive);
      ads.presentingFullScreen = false;
      change(AppLifecycleState.hidden);
      change(AppLifecycleState.paused);
      change(AppLifecycleState.hidden);
      change(AppLifecycleState.inactive);
      change(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(position.pixels, 100);
      expect(gridOrder(t), order);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('usage ranks all genres with stable ties and pinned selection', (
    t,
  ) async {
    final store = WeekStore();
    var s = DiarySettings({
      ...store.state.settings.stored,
      'selectedCharacterId': 'miria',
    });
    for (final id in [
      'yui',
      'serina',
      'sakura',
      'genjii',
      'haru',
      'pandamaru',
      'lulu',
    ]) {
      s = s.recordUsage(id, at);
    }
    s = s.recordUsage('sakura', at.add(const Duration(days: 1)));
    store.current = store.current.copy(settings: s);
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: CharacterPicker(
            store: store,
            catalog: catalog,
            ads: NoAds(),
            onChange: () {},
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    void check(String selected) {
      final order = gridOrder(t);
      expect(order.first, selected);
      expect(order.toSet(), hasLength(82));
      for (final group in [
        ['sakura', 'serina', 'yui', if (selected != 'miria') 'miria', 'himari'],
        ['nagisa', 'chikage', 'kureha', 'mitsuka', 'ritsu'],
        ['ritsu', 'sae', 'rinka', 'shizuru', 'natsume'],
        ['natsume', 'suzu', 'iori', 'kasumi', 'akane'],
        ['akane', 'chitose', 'sayuri', 'reika'],
        ['reika', 'momoka', 'rui', 'hinata', 'yura'],
        ['haru', 'genjii', if (selected != 'leon') 'leon', 'kaito'],
        ['okanemochi', 'masato', 'keisuke', 'itsuki', 'souta'],
        ['souta', 'minho', 'yujin', 'seojin', 'haneul'],
        ['haneul', 'asahi', 'jun', 'riku'],
        ['pandamaru', 'pochi', 'nyao'],
        ['lulu', 'pontarou', 'lilith'],
      ]) {
        expect(
          order.skip(order.indexOf(group.first)).take(group.length),
          group,
        );
      }
    }

    check('miria');
    await t.tap(find.byKey(const ValueKey('character-sort')));
    await t.pumpAndSettle();
    check('miria');
    expect(gridOrder(t)[1], 'haru');
    await t.tap(pick('leon'));
    await t.pumpAndSettle();
    check('miria');
    expect(store.state.settings.fields['selectedCharacterId'], 'leon');
    expect(store.state.settings.usageDays('leon'), 0);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      t.binding.handleAppLifecycleStateChanged(state);
    }
    await t.pumpAndSettle();
    check('leon');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('save at reward expiry credits only the available fallback', (
    t,
  ) async {
    final store = WeekStore();
    final original = grant(store.state.settings, 'nyao');
    store.current = store.current.copy(settings: original);
    expect(effectiveSelected(original, now: at), 'nyao');
    var now = at;
    await t.pumpWidget(
      MaterialApp(
        home: DiaryEditor(
          store: store,
          catalog: catalog,
          ads: NoAds(),
          clock: () => now,
          date: '2026-12-14',
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('この点数で次へ'));
    await t.pumpAndSettle();
    now = end;
    await t.tap(find.text('日記は書かない'));
    await t.pumpAndSettle();
    final saved = store.state.settings;
    expect(saved.usageDays('miria'), 1);
    expect(saved.usageDays('nyao'), 0);
    expect(rewardExpiry(saved, 'nyao'), end);
    expect(saved.unlocked, original.unlocked);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'cold launch and actual background reset the picker, not interruptions',
    (t) async {
      final store = WeekStore();
      final ads = WeekAds(at)..earned = true;
      var now = at;
      store.current = store.current.copy(
        settings: grant(store.state.settings, 'nyao'),
      );
      final sort = find.byKey(const ValueKey('character-sort'));
      final scroll = find.descendant(
        of: find.byKey(const ValueKey('character-list')),
        matching: find.byType(Scrollable),
      );
      ScrollPosition position() => t.state<ScrollableState>(scroll).position;
      void state(AppLifecycleState value) =>
          t.binding.handleAppLifecycleStateChanged(value);
      void pause() {
        state(AppLifecycleState.inactive);
        state(AppLifecycleState.hidden);
        state(AppLifecycleState.paused);
      }

      Future<void> resume() async {
        state(AppLifecycleState.hidden);
        state(AppLifecycleState.inactive);
        state(AppLifecycleState.resumed);
        await t.pumpAndSettle();
      }

      Future<void> launch() async {
        await t.pumpWidget(
          DiaryApp(store: store, catalog: catalog, ads: ads, clock: () => now),
        );
        await t.pumpAndSettle();
        await t.tap(find.text('キャラクター').last);
        await t.pumpAndSettle();
      }

      void expectTop(String label, List<String> first) {
        final ids = gridOrder(t);
        expect(ids, hasLength(82));
        expect(ids.toSet(), catalog.characters.map((c) => c['id']).toSet());
        expect(ids.take(first.length), first);
        expect(
          find.descendant(of: sort, matching: find.text(label)),
          findsOneWidget,
        );
        expect(position().pixels, 0);
      }

      Future<void> sortAndScroll() async {
        await t.tap(sort);
        await t.pumpAndSettle();
        position().jumpTo(90);
        await t.pumpAndSettle();
      }

      await launch();
      expectTop('動物', ['nyao', 'pochi', 'pandamaru']);
      await sortAndScroll();
      expect(gridOrder(t)[1], 'pontarou');
      await t.pumpWidget(const SizedBox());
      await launch();
      expectTop('動物', ['nyao', 'pochi', 'pandamaru']);
      await sortAndScroll();
      final manual = gridOrder(t);
      void unchanged() {
        expect(gridOrder(t), manual);
        expect(position().pixels, 90);
      }

      state(AppLifecycleState.inactive);
      state(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      unchanged();
      await t.tap(pick('lilith'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('unlock-dialog')), findsOneWidget);
      pause();
      await resume();
      await t.tap(find.byKey(const ValueKey('unlock-cancel')));
      await t.pumpAndSettle();
      unchanged();
      ads.watching = Completer<void>();
      await t.tap(pick('lilith'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('unlock-watch')));
      await t.pumpAndSettle();
      expect(ads.requests, 1);
      pause();
      ads.watching!.complete();
      await t.pump();
      await resume();
      expect(store.state.settings.fields['selectedCharacterId'], 'lilith');
      unchanged();
      await sortAndScroll();
      expect(gridOrder(t).take(2), ['lilith', 'miria']);
      pause();
      await resume();
      expectTop('ファンタジー', ['lilith', 'pontarou', 'lulu']);
      await sortAndScroll();
      pause();
      now = end;
      await resume();
      expectTop('女性', ['miria', 'himari', 'chiyobaa']);
      expect(store.state.settings.fields['selectedCharacterId'], 'miria');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'midnight refreshes open details and grid, resume catches up and expiry relocks',
    (t) async {
      var now = DateTime(2026, 12, 18, 23, 59, 55);
      final store = WeekStore();
      store.current = store.current.copy(
        settings: grant(store.state.settings, 'nyao'),
      );
      await t.pumpWidget(
        DiaryApp(
          store: store,
          catalog: catalog,
          ads: NoAds(),
          clock: () => now,
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('キャラクター').last);
      await t.pumpAndSettle();
      await t.longPress(find.byKey(const ValueKey('character-info-nyao')));
      await t.pumpAndSettle();
      final dialog = find.byKey(const ValueKey('character-details'));
      Finder inside(String text) =>
          find.descendant(of: dialog, matching: find.text(text));
      expect(inside('あと7日'), findsOneWidget);
      now = DateTime(2026, 12, 19);
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(inside('あと6日'), findsOneWidget);
      expect(find.text('あと6日', skipOffstage: false), findsNWidgets(2));
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]) {
        t.binding.handleAppLifecycleStateChanged(state);
      }
      now = DateTime(2026, 12, 24, 23, 59, 55);
      for (final state in [
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        t.binding.handleAppLifecycleStateChanged(state);
      }
      await t.pumpAndSettle();
      expect(inside('あと1日'), findsOneWidget);
      now = end;
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(inside('利用期限が終了しました'), findsOneWidget);
      expect(inside('広告を見る'), findsOneWidget);
      expect(store.state.settings.fields['selectedCharacterId'], 'miria');
      await t.tap(inside('閉じる'));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'background cancels timer and resume reevaluates expired selected grant',
    (t) async {
      var now = end.subtract(const Duration(seconds: 1));
      final store = WeekStore();
      store.current = store.current.copy(
        settings: grant(store.state.settings, 'nyao'),
      );
      await t.pumpWidget(
        DiaryApp(
          store: store,
          catalog: catalog,
          ads: NoAds(),
          clock: () => now,
        ),
      );
      await t.pumpAndSettle();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      now = end;
      await t.pump(const Duration(seconds: 2));
      expect(store.state.settings.fields['selectedCharacterId'], 'nyao');
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(store.state.settings.fields['selectedCharacterId'], 'miria');
      await t.pumpWidget(const SizedBox());
    },
  );
}
