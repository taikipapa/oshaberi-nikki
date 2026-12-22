import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide Fake;
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/services/ads.dart';
import 'package:oshaberi_nikki/services/diagnostics.dart';
import 'package:oshaberi_nikki/services/subscription.dart';
import 'package:oshaberi_nikki/services/trial_snapshot.dart';
import 'package:oshaberi_nikki/ui/diagnostic_dialog.dart';
import 'package:purchases_flutter/purchases_flutter.dart' as rc;

import 'billing_fixture.dart';
import 'diagnostics_test.dart' show state, launch;

class Reader extends Fake implements TrialReader {
  Reader(super.apple);
  int reads = 0;
  Completer<TrialSnapshot>? block;
  @override
  TrialSnapshot latestTrial = TrialSnapshot.period(
    'P1M',
    TrialEligibility.eligible,
  );
  @override
  void clearTrial({bool failed = false}) {
    latestTrial = TrialSnapshot(
      failed ? PeriodState.failed : PeriodState.notFetched,
    );
  }

  @override
  Future<TrialSnapshot> inspectTrial() async {
    reads++;
    if (block != null) return block!.future;
    return apple
        ? TrialSnapshot.period('P7D', TrialEligibility.ineligible)
        : const TrialSnapshot(PeriodState.notOffered);
  }
}

void main() {
  TrialSnapshot facts(rc.Package p, bool apple, TrialEligibility e) =>
      trialFacts(
        p,
        apple: apple,
        eligibility: e,
        validated: monthlyQuote(
          p,
          apple: apple,
          eligible: e == TrialEligibility.eligible,
        ),
      );
  test(
    'StoreKit retains the store period when an invitation is unavailable',
    () async {
      for (final e in TrialEligibility.values) {
        final p = product(
          true,
          period: const rc.Period(rc.PeriodUnit.week, 2, 'P2W'),
        );
        final result = facts(p, true, e);
        expect(result.duration, '14日間');
        expect(result.eligibility, e);
        expect(
          monthlyQuote(
            p,
            apple: true,
            eligible: e == TrialEligibility.eligible,
          )!.trialPeriod,
          e == TrialEligibility.eligible ? '14日間' : null,
        );
      }
      expect(
        facts(
          product(true, trial: false),
          true,
          TrialEligibility.unknown,
        ).state,
        PeriodState.none,
      );
      expect(
        await readTrialEligibility(() async => null),
        TrialEligibility.unknown,
      );
      expect(
        await readTrialEligibility(
          () async =>
              rc.IntroEligibilityStatus.introEligibilityStatusIneligible,
        ),
        TrialEligibility.ineligible,
      );
      expect(
        await readTrialEligibility(() async => throw StateError('private')),
        TrialEligibility.failed,
      );
    },
  );
  test('Play filters offers and a missing trial does not prove prior use', () {
    final result = facts(
      product(
        false,
        includeLegacy: true,
        period: const rc.Period(rc.PeriodUnit.day, 10, 'P10D'),
      ),
      false,
      TrialEligibility.unknown,
    );
    expect(result.duration, '10日間');
    expect(result.eligibility, TrialEligibility.eligible);
    final base = facts(
      product(false, trial: false),
      false,
      TrialEligibility.unknown,
    );
    expect(base.state, PeriodState.notOffered);
    expect(base.eligibility, TrialEligibility.unknown);
    expect(
      facts(product(false, base: false), false, TrialEligibility.unknown).state,
      PeriodState.unknown,
    );
  });
  test('export only allows normalized periods and enum values', () {
    for (final status in PeriodState.values.where(
      (s) => s != PeriodState.available,
    )) {
      final map = jsonDecode(
        DiagnosticReport(
          const [],
          state,
          trial: TrialSnapshot(status),
        ).encode(null, null),
      );
      expect(map['freeTrial'], {
        'periodStatus': status.name,
        'duration': null,
        'eligibility': 'unknown',
      });
    }
    final bad = TrialSnapshot.period(
      'P30D private ID',
      TrialEligibility.unknown,
    );
    expect(bad.state, PeriodState.unknown);
    expect(jsonEncode(bad), isNot(contains('private')));
  });
  for (final apple in [true, false]) {
    testWidgets(
      'active subscription reads only on request without affecting purchases or ads apple=$apple',
      (t) async {
        final old = subscription;
        final api = Reader(apple)..current = info(apple: apple, paid: true);
        final c = Subscription(api, sales: true, clock: () => start);
        useSubscriptionForTest(c);
        addTearDown(() {
          useSubscriptionForTest(old);
          c.dispose();
        });
        expect(c.canInspectTrial, false);
        await c.refresh();
        expect(c.active, true);
        expect(c.quote, isNull);
        final before = c.status;
        final r = DiaryAds.reportFor(null);
        expect(r.trial.duration, '1か月');
        expect(r.trial.eligibility, TrialEligibility.unknown);
        expect(api.reads, 0);
        final result = await r.checkTrial!();
        expect(
          result.state,
          apple ? PeriodState.available : PeriodState.notOffered,
        );
        expect(api.reads, 1);
        expect(api.orders, 0);
        expect(api.restores, 0);
        expect(c.status, before);
        expect(c.quote, isNull);
        expect(c.freeForAds, false);
        expect(c.latestTrial.duration, '1か月');
      },
    );
  }
  testWidgets('timeout and late offer leave the verified free quote intact', (
    t,
  ) async {
    final api = Reader(true)..block = Completer<TrialSnapshot>();
    final c = Subscription(api, sales: true, clock: () => start);
    addTearDown(c.dispose);
    await c.refresh();
    final quote = c.quote;
    expect(quote, isNotNull);
    expect(c.freeForAds, true);
    final reading = c.inspectTrial();
    await t.pump(const Duration(seconds: 8));
    expect((await reading).state, PeriodState.failed);
    api.block!.complete(TrialSnapshot.period('P1Y', TrialEligibility.eligible));
    await t.pump();
    expect(c.latestTrial.duration, '1か月');
    expect(c.quote, same(quote));
    expect(c.freeForAds, true);
    expect(api.orders, 0);
    expect(api.restores, 0);
  });
  testWidgets(
    'small screen check failure stays separate and the dialog closes on background',
    (t) async {
      await t.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => t.binding.setSurfaceSize(null));
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await launch(
        t,
        (_) => DiagnosticSummary(
          report: DiagnosticReport(
            const [],
            state,
            checkTrial: () async => throw StateError('sensitive'),
          ),
        ),
      );
      final check = find.text('商品情報を確認');
      await t.ensureVisible(check);
      await t.pumpAndSettle();
      await t.tap(check);
      await t.pumpAndSettle();
      expect(find.textContaining('取得失敗'), findsOneWidget);
      expect(find.textContaining('不明'), findsOneWidget);
      expect(find.textContaining('sensitive'), findsNothing);
      expect(t.takeException(), isNull);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pumpAndSettle();
      expect(find.byType(DiagnosticSummary), findsNothing);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    },
  );
  testWidgets(
    'explicit check and copy agree and late responses cannot reopen the dialog',
    (t) async {
      final m = t.binding.defaultBinaryMessenger;
      const channel = MethodChannel('com.daitaina.oshaberi/links');
      m.setMockMethodCallHandler(channel, (call) async => 'unknown');
      addTearDown(() => m.setMockMethodCallHandler(channel, null));
      String? copied;
      m.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = call.arguments['text'] as String;
        }
        return null;
      });
      addTearDown(
        () => m.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      var reads = 0;
      final gate = Completer<TrialSnapshot>();
      await launch(
        t,
        (_) => DiagnosticSummary(
          report: DiagnosticReport(
            const [],
            state,
            checkTrial: () async {
              reads++;
              if (reads == 1) {
                return TrialSnapshot.period('P1M', TrialEligibility.ineligible);
              }
              return gate.future;
            },
          ),
        ),
      );
      expect(reads, 0);
      expect(find.textContaining('未取得'), findsOneWidget);
      await t.tap(find.text('商品情報を確認'));
      await t.pumpAndSettle();
      expect(find.text('1か月'), findsOneWidget);
      expect(find.textContaining('対象外'), findsOneWidget);
      expect(copied, isNull);
      await t.tap(find.byIcon(Icons.copy));
      await t.pumpAndSettle();
      expect(jsonDecode(copied!)['freeTrial'], {
        'periodStatus': 'available',
        'duration': '1か月',
        'eligibility': 'ineligible',
      });
      await t.tap(find.text('商品情報を確認'));
      await t.pump();
      expect(
        t
            .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.copy))
            .onPressed,
        isNull,
      );
      await t.tap(find.text('閉じる'));
      await t.pumpAndSettle();
      gate.complete(const TrialSnapshot(PeriodState.failed));
      await t.pumpAndSettle();
      expect(find.byType(DiagnosticSummary), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
