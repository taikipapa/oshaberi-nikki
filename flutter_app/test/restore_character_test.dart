import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oshaberi_nikki/data/backup_data.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/services/character_access.dart';
import 'package:oshaberi_nikki/services/premium_access.dart';

import 'package:oshaberi_nikki/services/subscription.dart';

import 'billing_fixture.dart' as billing;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'all 82 selections survive import and restart without importing access',
    () async {
      final catalog = CharacterCatalog(
        jsonMap(
          jsonDecode(await rootBundle.loadString('assets/characters.json')),
        ),
      );
      final ids = catalog.characters.map((c) => c['id'] as String).toSet();
      expect(ids, hasLength(82));
      expect(characterFallbacks.keys.toSet(), ids);
      final at = DateTime.utc(2026, 12, 18);
      final imported = <String, DiarySettings>{};
      for (final id in ids) {
        final chosen = DiarySettings({'selectedCharacterId': id});
        final granted = DiarySettings({
          ...chosen.fields,
          ...earnedCharacterUpdate(
            chosen,
            id,
            at,
            grantId: 'test-$id',
            now: at,
          ),
        });
        final permanent = DiarySettings({
          ...granted.fields,
          'unlockedCharacterIds': [id],
        });
        final source = DiaryState(revision: 2, settings: permanent);
        final local = DiaryState(
          revision: 1,
          settings: DiarySettings({'selectedCharacterId': 'himari'}),
        );
        final plan = RestorePlan(local, BackupData.decode(backupBytes(source)));
        expect(
          plan.apply(local, preferences: false).settings.selected,
          'himari',
        );
        final restored = plan.apply(local, preferences: true);
        final restarted = DiaryState.fromJson(
          jsonMap(jsonDecode(jsonEncode(restored.toJson()))),
        );
        for (final state in [restored, restarted]) {
          expect(state.settings.fields['selectedCharacterId'], id);
          expect(state.settings.unlocked, baseCharacterIds.toSet());
          expect(rewardGrants(state.settings), isEmpty);
          expect(
            regularSelected(state.settings, now: at),
            characterFallbacks[id],
            reason: id,
          );
        }
        imported[id] = restarted.settings;
        expect(
          regularSelected(permanent, now: at.add(const Duration(days: 30))),
          id,
        );
        expect(regularSelected(granted, now: at), id);
        if (!baseCharacterIds.contains(id)) {
          final expiry = rewardExpiry(granted, id)!;
          expect(
            regularSelected(
              granted,
              now: expiry.subtract(const Duration(microseconds: 1)),
            ),
            id,
          );
          expect(regularSelected(granted, now: expiry), characterFallbacks[id]);
        }
      }
      for (final paid in [true, false]) {
        await billing.verifiedMembership(paid: paid);
        for (final id in ids) {
          expect(
            effectiveSelected(imported[id]!, now: at),
            paid ? id : characterFallbacks[id],
            reason: id,
          );
          expect(imported[id]!.fields['selectedCharacterId'], id);
        }
      }
      expect(
        regularSelected(DiarySettings({'selectedCharacterId': 'future-id'})),
        'leon',
      );
      expect(
        regularSelected(
          DiarySettings({
            'selectedCharacterId': 'future-id',
            'unlockedCharacterIds': ['future-id'],
          }),
        ),
        'future-id',
      );
    },
  );

  for (final apple in [true, false]) {
    testWidgets('all selections at subscription expiry apple=$apple', (
      t,
    ) async {
      final original = subscription;
      var now = billing.start;
      final end = now.add(const Duration(seconds: 38));
      final api = billing.Fake(apple, sandbox: true)
        ..current = billing.info(
          apple: apple,
          sandbox: true,
          end: end,
          renews: false,
        );
      final session = Subscription(
        api,
        sales: true,
        sandbox: true,
        clock: () => now,
      );
      useSubscriptionForTest(session);
      addTearDown(() {
        session.dispose();
        useSubscriptionForTest(original);
      });
      await session.refresh();
      final choices = {
        for (final id in characterFallbacks.keys)
          id: DiarySettings({'selectedCharacterId': id}),
      };
      expect(session.active, isTrue);
      for (final e in choices.entries) {
        expect(effectiveSelected(e.value, now: now), e.key);
      }
      now = end;
      api.current = billing.info(
        apple: apple,
        sandbox: true,
        at: end,
        paid: false,
      );
      await t.pump(const Duration(seconds: 38));
      expect(session.active, isFalse);
      for (final e in choices.entries) {
        expect(
          effectiveSelected(e.value, now: now),
          characterFallbacks[e.key],
          reason: e.key,
        );
        expect(e.value.fields['selectedCharacterId'], e.key);
      }
    });
  }
}
