import 'dart:async';
import 'dart:convert';

import 'package:oshaberi_nikki/services/connection_access.dart';

import 'dart:io';

import 'package:flutter_test/flutter_test.dart' hide Fake;
import 'package:purchases_flutter/purchases_flutter.dart' as rc;
import 'package:oshaberi_nikki/data/diary_store.dart';
import 'package:oshaberi_nikki/services/access_history.dart';
import 'package:oshaberi_nikki/services/subscription.dart';

import 'billing_fixture.dart';
import 'fixtures.dart';

class MemoryHistory implements AccessHistory {
  String? value;
  bool fail = false;
  @override
  Future<String?> load() async => value;
  @override
  Future<void> replace(String? next) async {
    if (fail && next != null) throw const FileSystemException();
    value = next;
  }
}

void main() {
  late MemoryHistory history;
  late DateTime now;
  late Fake api;
  late String account;
  int offset = 0;
  setUp(() {
    history = MemoryHistory();
    now = start;
    api = Fake(true)..current = info();
    account = 'one';
    offset = 0;
  });
  Subscription session({bool sandbox = false, bool offline = false}) {
    final sub = Subscription(
      api,
      sales: true,
      sandbox: sandbox,
      clock: () => now,
      history: history,
      account: () async => account,
      uptime: () async =>
          900000 + now.difference(start).inMilliseconds + offset,
      offlineProbe: () async => offline,
    );
    addTearDown(sub.dispose);
    return sub;
  }

  Future<void> seed() async {
    final sub = session();
    await sub.refresh();
    expect(sub.active, true);
    expect(history.value, isNotNull);
    api.offline = true;
  }

  test('trial offline requires a consistent clock and account', () async {
    api.current = info(trial: true);
    await seed();
    final plan = session();
    await plan.refresh();
    expect(await plan.offlineAccess(), true);
    offset = 6000;
    expect(await plan.offlineAccess(), false);
    offset = 0;
    account = 'two';
    expect(await plan.offlineAccess(), false);
  });

  test('old network replies cannot unlock after resume and store outage does not block online', () async {
    final old = Completer<bool>();
    var calls = 0;
    api.offline = true;
    final plan = session();
    await plan.refresh();
    final gate = DiaryConnection(
      () => ++calls == 1 ? old.future : Future.value(calls > 2),
      plan,
    )..reveal();
    addTearDown(gate.dispose);
    gate.foreground(false);
    gate.foreground(true);
    await Future<void>.delayed(Duration.zero);
    old.complete(true);
    await Future<void>.delayed(Duration.zero);
    expect(gate.blocked, true);
    await gate.check();
    expect(gate.allowed, true);
    await Future<void>.delayed(Duration.zero);
  });

  for (final hours in [24, 72]) {
    test('relaunch before and exactly at the earlier limit $hours', () async {
      api.current = info(
        end: start.add(Duration(hours: hours == 72 ? 96 : 24)),
      );
      await seed();
      final saved = history.value;
      now = start
          .add(Duration(hours: hours))
          .subtract(const Duration(seconds: 1));
      final restored = session(offline: true);
      await restored.refresh();
      expect(restored.active, true);
      expect(await restored.offlineAccess(), true);
      expect(restored.checked, false);
      expect(restored.offline, true);
      expect(restored.canBuy, false);
      expect(restored.suppressAds, true);
      now = now.add(const Duration(seconds: 1));
      expect(restored.active, false);
      expect(await restored.offlineAccess(), false);
      final expired = session();
      await expired.refresh();
      expect(expired.active, false);
      expect(expired.suppressAds, true);
      expect(history.value, saved);
    });
  }
  test(
    'missing, invalid and mismatched records never authorize actions',
    () async {
      await seed();
      final saved = history.value;
      for (final invalid in [null, 'not json', saved]) {
        history.value = invalid;
        account = invalid == saved ? 'two' : 'one';
        final s = session();
        await s.refresh();
        expect(s.active, false);
        expect(s.canBuy, false);
        expect(s.suppressAds, true);
        expect(s.offline, false);
      }
      account = 'one';
      final other = session(sandbox: true);
      await other.refresh();
      expect(other.active, false);
      offset = -100000;
      final reboot = session();
      await reboot.refresh();
      expect(reboot.active, false);
    },
  );
  test(
    'a signed refund overrides an active flag and survives relaunch',
    () async {
      await seed();
      now = start.add(const Duration(minutes: 4));
      final stamp = now.toIso8601String();
      api
        ..offline = false
        ..current = rc.CustomerInfo(
          info(at: now).entitlements,
          {},
          [],
          [],
          [],
          stamp,
          'fixture',
          {},
          stamp,
          subscriptionsByProductIdentifier: {
            appleMonthly: rc.SubscriptionInfo(
              appleMonthly,
              stamp,
              false,
              true,
              false,
              store: rc.Store.appStore,
              refundedAt: stamp,
            ),
          },
        );
      final refunded = session();
      await refunded.refresh();
      expect(refunded.checked, true);
      expect(refunded.active, false);
      expect(jsonDecode(history.value!)['paid'], false);
      api.offline = true;
      final again = session();
      await again.refresh();
      expect(again.active, false);
    },
  );
  test(
    'a stale free reply on relaunch cannot authorize ads or a sale',
    () async {
      api.current = info(paid: false);
      await session().refresh();
      now = start.add(const Duration(seconds: 10));
      final again = session();
      await again.refresh();
      expect(again.checked, false);
      expect(again.suppressAds, true);
      expect(again.canBuy, false);
    },
  );
  test('verified inactive replaces paid even on the next restart', () async {
    await seed();
    now = start.add(const Duration(hours: 1));
    api
      ..offline = false
      ..current = info(at: now, paid: false);
    final s = session();
    await s.refresh();
    expect(s.active, false);
    expect(s.checked, true);
    expect(jsonDecode(history.value!)['paid'], false);
    api.offline = true;
    final again = session();
    await again.refresh();
    expect(again.active, false);
    expect(again.checked, false);
    expect(again.suppressAds, true);
    expect(again.canBuy, false);
  });
  test(
    'failed persistence cannot leave the old paid record on revocation',
    () async {
      await seed();
      history.fail = true;
      now = start.add(const Duration(minutes: 10));
      api
        ..offline = false
        ..current = info(paid: false, at: now);
      final s = session();
      await s.refresh();
      expect(s.active, false);
      expect(history.value, isNull);
    },
  );
  test(
    'unverified responses and retries do not reset the access window',
    () async {
      await seed();
      final saved = history.value;
      now = start.add(const Duration(hours: 60));
      api
        ..offline = false
        ..current = info(at: now, verified: false);
      final s = session();
      await s.refresh();
      expect(s.active, true);
      expect(s.checked, false);
      expect(history.value, saved);
      account = 'two';
      await s.refresh();
      expect(s.active, false);
      expect(s.suppressAds, true);
    },
  );
  test(
    'new verified notification during a failed probe triggers a fresh read',
    () async {
      final sub = Subscription(
        api,
        sales: true,
        clock: () => now,
        offlineProbe: () async {
          api.offline = false;
          api.current = info(at: now);
          api.listener(api.current);
          return false;
        },
      );
      addTearDown(sub.dispose);
      api.current = info(paid: false);
      await sub.refresh();
      now = now.add(const Duration(minutes: 1));
      api.offline = true;
      await sub.refresh();
      await Future<void>.delayed(Duration.zero);
      expect(sub.active, true);
    },
  );
  group('generation recovery', () {
    late Directory parent, dir;
    setUp(() async {
      parent = await Directory.systemTemp.createTemp('diary-recovery-');
      dir = Directory('${parent.path}/data');
    });
    tearDown(() async {
      await parent.delete(recursive: true);
    });
    test('first publication failure leaves no final directory', () async {
      final legacy = FakeLegacy(oldFixture());
      final first = DiaryStore(
        dir,
        legacy,
        beforePublish: () async {
          expect(await dir.exists(), false);
          throw const FileSystemException();
        },
      );
      await expectLater(first.open(), throwsA(isA<FileSystemException>()));
      expect(await dir.exists(), false);
      expect((await DiaryStore(dir, legacy).open()).entries.length, 1);
    });
    test(
      'interruption after directory rename retains the committed diary',
      () async {
        final first = DiaryStore(
          dir,
          FakeLegacy(oldFixture()),
          afterRename: () async => throw StateError('interrupted'),
        );
        await expectLater(first.open(), throwsStateError);
        expect(
          (await DiaryStore(dir, FakeLegacy({})).open()).entries.length,
          1,
        );
      },
    );
    test('broken settings retain entries, draft and original file; core corruption blocks', () async {
      final store = DiaryStore(dir, FakeLegacy(oldFixture()));
      await store.open();
      await store.saveDraft({'targetDate': '2026-12-18', 'content': 'draft'});
      final file = File('${dir.path}/state-000000000002.json');
      final raw = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      raw['settings'] = 'invalid';
      await file.writeAsString(jsonEncode(raw));
      final reader = DiaryStore(dir, FakeLegacy({}));
      final loaded = await reader.open();
      expect(reader.settingsRecovered, true);
      expect(loaded.entries.length, 1);
      expect(loaded.drafts.length, 1);
      expect(await file.readAsString(), jsonEncode(raw));
      raw['payload'] = '{}';
      await file.writeAsString(jsonEncode(raw));
      await expectLater(reader.open(), throwsFormatException);
    });
    test(
      'malformed legacy settings do not block migration or change original',
      () async {
        final old = oldFixture()..['app_settings'] = '[';
        final reader = DiaryStore(dir, FakeLegacy(old));
        final loaded = await reader.open();
        expect(loaded.entries.length, 1);
        expect(reader.settingsRecovered, true);
        expect(loaded.legacyRaw['app_settings'], '[');
        expect(old['app_settings'], '[');
      },
    );
    test('unknown existing files block initial publication', () async {
      await dir.create();
      await File('${dir.path}/unknown').writeAsString('original');
      await expectLater(
        DiaryStore(dir, FakeLegacy({})).open(),
        throwsFormatException,
      );
      expect(await File('${dir.path}/unknown').readAsString(), 'original');
    });
  });
}
