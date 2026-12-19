import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/ui/theme_settings.dart';

import 'theme_test.dart' show ThemeStore;

import 'package:flutter_test/flutter_test.dart';
import 'package:purchases_flutter/purchases_flutter.dart' as rc;
import 'package:oshaberi_nikki/services/subscription.dart';
import 'package:oshaberi_nikki/services/premium_test.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/domain/ui_theme.dart';

final start = DateTime.utc(2026, 12, 19);
const ctx = rc.PresentedOfferingContext('default', null, null);
const month = rc.Period(rc.PeriodUnit.month, 1, 'P1M');
const normal = rc.PricingPhase(
  month,
  rc.RecurrenceMode.infiniteRecurring,
  0,
  rc.Price('￥300', 300000000, 'JPY'),
  null,
);
const intro = rc.PricingPhase(
  month,
  rc.RecurrenceMode.finiteRecurring,
  1,
  rc.Price('￥0', 0, 'JPY'),
  null,
);
rc.SubscriptionOption option(bool trial) => rc.SubscriptionOption(
  trial ? trialId : 'monthly',
  playMonthly,
  monthlyId,
  [if (trial) intro, normal],
  [],
  !trial,
  month,
  false,
  normal,
  trial ? intro : null,
  null,
  ctx,
  null,
);
rc.Package product(
  bool apple, {
  String? id,
  double price = 300,
  bool trial = true,
  bool base = true,
}) => rc.Package(
  r'$rc_monthly',
  rc.PackageType.monthly,
  rc.StoreProduct(
    id ?? (apple ? appleMonthly : playMonthly),
    '',
    '',
    price,
    '￥300',
    'JPY',
    productCategory: rc.ProductCategory.subscription,
    subscriptionPeriod: 'P1M',
    introductoryPrice: apple && trial
        ? const rc.IntroductoryPrice(0, '無料', 'P1M', 1, rc.PeriodUnit.month, 1)
        : null,
    subscriptionOptions: apple
        ? null
        : [if (base) option(false), if (trial) option(true)],
  ),
  ctx,
);
rc.CustomerInfo info({
  bool apple = true,
  bool paid = true,
  bool sandbox = false,
  bool verified = true,
  bool renews = true,
  String? id,
  DateTime? at,
  DateTime? end,
  String plan = 'monthly',
}) {
  final stamp = (at ?? start).toIso8601String();
  final e = rc.EntitlementInfo(
    'premium',
    paid,
    renews,
    stamp,
    stamp,
    id ?? (apple ? appleMonthly : monthlyId),
    sandbox,
    store: apple ? rc.Store.appStore : rc.Store.playStore,
    productPlanIdentifier: apple ? null : plan,
    expirationDate: (end ?? start.add(const Duration(days: 30)))
        .toIso8601String(),
    verification: verified
        ? rc.VerificationResult.verified
        : rc.VerificationResult.failed,
  );
  return rc.CustomerInfo(
    rc.EntitlementInfos(
      {'premium': e},
      {if (paid) 'premium': e},
      verification: rc.VerificationResult.verified,
    ),
    {},
    [],
    [],
    [],
    stamp,
    'fixture',
    {},
    stamp,
  );
}

class Fake implements SubscriptionStore {
  Fake(this.apple, {this.sandbox = false});
  final bool sandbox;
  @override
  final bool apple;
  late void Function(rc.CustomerInfo) listener;
  late rc.CustomerInfo current = info(
    apple: apple,
    paid: false,
    sandbox: sandbox,
  );
  int orders = 0, restores = 0, manages = 0;
  bool eligible = true, offline = false;
  rc.PurchasesErrorCode? error, restoreError;
  Completer<void>? pause;
  @override
  Future<void> connect(void Function(rc.CustomerInfo) update) async {
    listener = update;
  }

  @override
  Future<rc.CustomerInfo> read() async {
    if (offline) throw StateError('offline');
    return current;
  }

  @override
  Future<Quote?> quote() async => monthlyQuote(
    product(apple, trial: eligible),
    apple: apple,
    eligible: eligible,
  );
  @override
  Future<rc.CustomerInfo> purchase(Quote q) async {
    orders++;
    await pause?.future;
    if (error != null) throw PlatformException(code: error!.index.toString());
    return current = info(apple: apple, sandbox: sandbox);
  }

  @override
  Future<rc.CustomerInfo> restore() async {
    restores++;
    if (restoreError != null) {
      throw PlatformException(code: restoreError!.index.toString());
    }
    return current;
  }

  @override
  Future<bool> manage() async {
    manages++;
    return true;
  }

  @override
  void close() {}
}

void main() {
  test('failed status checks suppress ads until verified free', () async {
    final api = Fake(true)..offline = true;
    final c = Subscription(api, sales: true, clock: () => start);
    addTearDown(c.dispose);
    expect(c.suppressAds, isTrue);
    await c.refresh();
    expect(c.suppressAds, isTrue);
    api.offline = false;
    await c.refresh();
    expect(c.suppressAds, isFalse);
    api.offline = true;
    await c.refresh();
    expect(c.suppressAds, isTrue);
  });
  test(
    'unresolved checkout survives restart and needs verified resolution',
    () async {
      final dir = await Directory.systemTemp.createTemp('oshaberi-order-test-');
      addTearDown(() => dir.delete(recursive: true));
      final marker = File('${dir.path}/order');
      final api = Fake(true)..error = rc.PurchasesErrorCode.paymentPendingError;
      Subscription session() => Subscription(
        api,
        sales: true,
        clock: () => start,
        pendingFile: () async => marker,
      );
      final first = session();
      await first.refresh();
      await first.buy();
      expect(await marker.exists(), isTrue);
      first.dispose();
      final second = session();
      addTearDown(second.dispose);
      await second.refresh();
      await second.buy();
      expect(api.orders, 1);
      expect(second.pending, isTrue);
      await second.confirmDeclined();
      expect(second.canBuy, isFalse);
      await second.restore();
      await second.confirmDeclined();
      expect(await marker.exists(), isFalse);
      expect(second.canBuy, isTrue);
      api.error = rc.PurchasesErrorCode.purchaseCancelledError;
      await second.buy();
      expect(await marker.exists(), isFalse);
      api.error = null;
      await second.buy();
      expect(second.active, isTrue);
      expect(await marker.exists(), isFalse);
    },
  );
  test('shipping default, sandbox and internal switch remain isolated', () {
    bool allowed({
      bool release = true,
      bool apple = true,
      bool sandbox = false,
      bool production = false,
      bool tester = false,
      bool simulation = false,
    }) => checkoutEnabled(
      release: release,
      sandbox: sandbox,
      production: production,
      apple: apple,
      playTester: tester,
      testSwitch: simulation,
    );
    expect(allowed(), false);
    expect(allowed(sandbox: true), false);
    expect(allowed(production: true, sandbox: true), false);
    expect(allowed(production: true, simulation: true), false);
    expect(allowed(release: false, sandbox: true), true);
    expect(allowed(release: false, sandbox: true, apple: false), false);
    expect(
      allowed(release: false, sandbox: true, apple: false, tester: true),
      true,
    );
    expect(allowed(production: true), true);
    expect(allowed(production: true, apple: false), true);
    expect(allowed(production: true, release: false), false);
    if (sandboxRequested) {
      expect(premiumTestAvailable, ownerStoreTest);
    }
  });
  test(
    'expired premium colours fall back without rewriting the preference',
    () {
      final s = DiarySettings({
        'freeThemeBeforeSubscription': uiThemeUpdate(null, UiThemeKind.blue),
        'uiTheme': uiThemeUpdate(null, UiThemeKind.purple),
      });
      expect(effectiveTheme(s), UiThemeKind.blue);
      expect(s.uiTheme, UiThemeKind.purple);
    },
  );

  testWidgets(
    'owner simulation overrides paid status without touching store rights',
    (t) async {
      if (!simulationBuild) return;
      final api = Fake(true)..current = info(apple: true);
      final billing = Subscription(api, sales: true, clock: () => start);
      addTearDown(billing.dispose);
      await billing.refresh();
      expect(billing.active, isTrue);
      final store = ThemeStore();
      final unlocked = store.state.settings.unlocked;
      final toggle = find.byKey(const ValueKey('premium-test-switch'));
      await t.pumpWidget(
        MaterialApp(
          home: PremiumPlanPage(
            store: store,
            onChange: () {},
            chooseTheme: () async {},
            billing: billing,
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(t.widget<Switch>(toggle).value, false);
      expect(find.text('購入する'), findsOneWidget);
      expect(find.text('ストアで契約管理・解約'), findsNothing);
      await t.tap(toggle);
      await t.pumpAndSettle();
      await t.tap(find.text('はじめる'));
      await t.pumpAndSettle();
      expect(hasPremium(store.state.settings), true);
      expect(find.text('加入中（テスト）'), findsOneWidget);
      await t.tap(toggle);
      await t.pumpAndSettle();
      expect(hasPremium(store.state.settings), false);
      expect(find.text('購入する'), findsOneWidget);
      await t.tap(find.text('購入する'));
      await t.pumpAndSettle();
      await t.tap(find.text('テストを開始'));
      await t.pumpAndSettle();
      expect(t.widget<Switch>(toggle).value, true);
      expect(billing.active, isTrue);
      expect(store.state.settings.unlocked, unlocked);
      expect([api.orders, api.restores, api.manages], [0, 0, 0]);
      await t.pumpWidget(const SizedBox());
    },
  );
  test('second precision, bounded server clock differences, renewal and stale responses', () async {
    final api = Fake(true);
    var now = start.add(const Duration(milliseconds: 999));
    final c = Subscription(api, sales: false, clock: () => now);
    addTearDown(c.dispose);
    api.current = info(at: start, end: start.add(const Duration(minutes: 8)));
    await c.refresh();
    expect(c.active, true);
    now = start.add(const Duration(seconds: 90));
    api.current = info(at: start, end: start.add(const Duration(minutes: 10)));
    await c.refresh();
    expect(c.checked, true);
    api.current = info(
      at: now.add(const Duration(seconds: 30)),
      end: start.add(const Duration(days: 20)),
    );
    await c.refresh();
    expect(c.status!.expires, start.add(const Duration(days: 20)));
    api.current = info(at: start, paid: false);
    await c.refresh();
    expect(c.checked, false);
    expect(c.active, true);
    now = start.add(const Duration(hours: 73));
    expect(c.active, false);
  });
  testWidgets(
    'foreground subscription timer removes access and refreshes without interaction',
    (t) async {
      final api = Fake(true);
      var now = start;
      final c = Subscription(api, sales: false, clock: () => now);
      addTearDown(c.dispose);
      api.current = info(end: start.add(const Duration(minutes: 1)));
      await c.refresh();
      expect(c.active, true);
      now = start.add(const Duration(minutes: 1));
      api.current = info(at: now, paid: false);
      await t.pump(const Duration(minutes: 1));
      expect(c.active, false);
      expect(c.status!.expires, isNull);
    },
  );

  test('sandbox keys and receipt environment stay separate', () {
    if (sandboxRequested) {
      expect(
        validPublicKey(
          const String.fromEnvironment('OSHABERI_RC_IOS_PUBLIC_KEY'),
          true,
        ),
        isTrue,
      );
      expect(
        validPublicKey(
          const String.fromEnvironment('OSHABERI_RC_ANDROID_PUBLIC_KEY'),
          false,
        ),
        isTrue,
      );
      expect(productionRequested, false);
    }
    expect(
      verifyAccess(
        info(sandbox: true),
        apple: true,
        now: start,
        since: start,
        sandbox: true,
      )?.expires,
      isNotNull,
    );
    expect(
      verifyAccess(
        info(),
        apple: true,
        now: start,
        since: start,
        sandbox: true,
      ),
      isNull,
    );
  });
  test('leaving a page before checkout prevents an external order', () async {
    final api = Fake(true);
    final c = Subscription(api, sales: true, clock: () => start);
    addTearDown(c.dispose);
    await c.refresh();
    await c.buy(stillVisible: () => false);
    expect(api.orders, 0);
  });
  for (final apple in [true, false]) {
    testWidgets('small live checkout, restore and management apple=$apple', (
      t,
    ) async {
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final api = Fake(apple, sandbox: ownerStoreTest);
      final c = Subscription(
        api,
        sandbox: ownerStoreTest,
        sales: true,
        clock: () => start,
      );
      addTearDown(c.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PremiumPlanPage(
              store: ThemeStore(),
              onChange: () {},
              chooseTheme: () async {},
              billing: c,
              allowSimulation: ownerStoreTest,
            ),
            bottomNavigationBar: const SizedBox(height: 155),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('月額￥300'), findsOneWidget);
      expect(find.textContaining('自動更新'), findsOneWidget);
      if (ownerStoreTest) {
        final toggle = find.byKey(const ValueKey('premium-test-switch'));
        await t.tap(toggle);
        await t.pumpAndSettle();
        expect(find.textContaining('特典の試用 ON'), findsOneWidget);
        expect(c.active, false);
        await t.tap(find.text('ストアでテスト購入'));
        await t.pumpAndSettle();
        expect(
          find.textContaining(playTesterConfirmed ? 'テストカード' : 'Apple Sandbox'),
          findsOneWidget,
        );
        await t.tap(find.text('キャンセル'));
        await t.pumpAndSettle();
        expect(api.orders, 0);
        await t.tap(find.text('ストアでテスト購入'));
        await t.pumpAndSettle();
        await t.tap(find.text('決済画面へ'));
      } else {
        await t.tap(find.text('購入する'));
      }
      await t.pumpAndSettle();
      expect(api.orders, 1);
      expect(find.text('プレミアムへようこそ'), findsOneWidget);
      await t.tap(find.text('閉じる'));
      await t.pumpAndSettle();
      if (ownerStoreTest) {
        await t.tap(find.byKey(const ValueKey('premium-test-switch')));
        await t.pumpAndSettle();
        expect(c.active, true);
        expect(find.textContaining('特典の試用 OFF'), findsOneWidget);
      }
      await t.tap(find.text('ストアで契約管理・解約'));
      await t.pumpAndSettle();
      expect(api.manages, 1);
      api.current = info(apple: apple, paid: false, sandbox: ownerStoreTest);
      await c.refresh();
      await t.pumpAndSettle();
      api.current = info(apple: apple, sandbox: ownerStoreTest);
      if (ownerStoreTest) {
        await t.tap(find.byKey(const ValueKey('premium-test-switch')));
        await t.pumpAndSettle();
      }
      await t.tap(find.text('購入を復元'));
      await t.pumpAndSettle();
      expect(find.text('購入を復元しました'), findsOneWidget);
      expect(api.restores, 1);
      expect(c.active, true);
      expect(api.orders, 1);
      await t.pumpWidget(const SizedBox());
    });
  }

  test('missing or foreign key type cannot enable a store', () async {
    expect(validPublicKey('', true), false);
    expect(validPublicKey('sk_private_example', false), false);
    expect(validPublicKey('goog_abcdefghijklmnop', true), false);
    expect(RevenueCatStore.configured(), isNull);
    expect(subscription.canBuy, false);
    expect(managementUri(true).host, 'apps.apple.com');
    expect(managementUri(false).queryParameters, {
      'sku': monthlyId,
      'package': 'com.daitaina.oshaberinikki',
    });
  });
  for (final apple in [true, false]) {
    test(
      'monthly quote, wrong product, wrong price, eligibility apple=$apple',
      () {
        Quote? select(rc.Package p) =>
            monthlyQuote(p, apple: apple, eligible: true);
        expect(select(product(apple))!.trial, true);
        expect(select(product(apple, trial: false))!.trial, false);
        expect(select(product(apple, id: 'other')), isNull);
        expect(select(product(apple, price: 299)), isNull);
        if (apple) {
          expect(monthlyQuote(product(true), apple: true)!.trial, false);
        } else {
          expect(select(product(false, base: false)), isNull);
        }
      },
    );
    test(
      'only signed matching store and current monthly entitlement apple=$apple',
      () {
        Access? verify(rc.CustomerInfo i) =>
            verifyAccess(i, apple: apple, now: start, since: start);
        expect(verify(info(apple: apple, renews: false))!.expires, isNotNull);
        expect(verify(info(apple: apple, paid: false))!.expires, isNull);
        expect(verify(info(apple: !apple)), isNull);
        expect(verify(info(apple: apple, sandbox: true)), isNull);
        expect(verify(info(apple: apple, verified: false)), isNull);
        expect(verify(info(apple: apple, id: 'other')), isNull);
        expect(verify(info(apple: apple, end: start)), isNull);
        expect(
          verify(
            info(apple: apple, at: start.subtract(const Duration(seconds: 1))),
          ),
          isNull,
        );
        if (!apple) {
          expect(verify(info(apple: false, plan: 'annual')), isNull);
        }
      },
    );
    test(
      'purchase rechecks terms, serializes, restore and manage apple=$apple',
      () async {
        final api = Fake(apple);
        final c = Subscription(api, sales: true, clock: () => start);
        addTearDown(c.dispose);
        await c.refresh();
        expect(c.canBuy, true);
        api.eligible = false;
        await c.buy();
        expect(api.orders, 0);
        api.pause = Completer();
        final first = c.buy();
        await c.buy();
        await c.restore();
        api.pause!.complete();
        await first;
        expect(api.orders, 1);
        expect(api.restores, 0);
        expect(c.active, true);
        expect(c.suppressAds, true);
        await c.buy();
        expect(api.orders, 1);
        expect(await c.manage(), true);
        expect(api.manages, 1);
        api.current = info(apple: apple, paid: false);
        await c.refresh();
        expect(c.active, false);
        api.current = info(apple: apple);
        await c.restore();
        expect(c.active, true);
        expect(api.restores, 1);
      },
    );
  }
  test(
    'sales closed still restores, expiry and delayed stale events cannot grant',
    () async {
      final api = Fake(true);
      var now = start;
      final c = Subscription(api, sales: false, clock: () => now);
      addTearDown(c.dispose);
      await c.refresh();
      await c.buy();
      expect(api.orders, 0);
      api.current = info(end: start.add(const Duration(minutes: 1)));
      await c.restore();
      expect(c.active, true);
      api.offline = true;
      await c.refresh();
      expect(c.active, true);
      c.foreground(false);
      now = now.add(const Duration(minutes: 2));
      c.foreground(true);
      await Future<void>.delayed(Duration.zero);
      expect(c.active, false);
      api.offline = false;
      api.current = info(at: now);
      api.listener(api.current);
      await Future<void>.delayed(Duration.zero);
      expect(c.active, true);
      api.listener(info(paid: false));
      expect(c.active, true);
      api.current = info(paid: false, at: now.add(const Duration(seconds: 1)));
      api.listener(api.current);
      await Future<void>.delayed(Duration.zero);
      expect(c.active, false);
    },
  );
  test(
    'unresolved startup and network failure preserve selected character',
    () async {
      final api = Fake(true)..offline = true;
      final c = Subscription(api, sales: false, clock: () => start);
      addTearDown(c.dispose);
      expect(c.canPersistFallback, false);
      final opening = c.refresh();
      expect(c.canPersistFallback, false);
      await opening;
      expect(c.canPersistFallback, false);
      api.offline = false;
      api.current = info();
      await c.refresh();
      expect(c.canPersistFallback, false);
      api.current = info(paid: false);
      await c.refresh();
      expect(c.canPersistFallback, true);
    },
  );
  test(
    'cancelled restore cannot use an earlier free response to clear pending',
    () async {
      final api = Fake(true)..error = rc.PurchasesErrorCode.paymentPendingError;
      final c = Subscription(api, sales: true, clock: () => start);
      addTearDown(c.dispose);
      await c.refresh();
      await c.buy();
      await c.refresh();
      expect(c.canResolvePending, false);
      await c.restore();
      expect(c.canResolvePending, true);
      api.restoreError = rc.PurchasesErrorCode.purchaseCancelledError;
      await c.restore();
      c.confirmDeclined();
      expect(c.pending, true);
      expect(c.canBuy, false);
    },
  );
  testWidgets(
    'payment pending needs verified restore and explicit rejection before retry',
    (t) async {
      final api = Fake(true)..error = rc.PurchasesErrorCode.paymentPendingError;
      final c = Subscription(api, sales: true, clock: () => start);
      addTearDown(c.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: PremiumPlanPage(
            store: ThemeStore(),
            onChange: () {},
            chooseTheme: () async {},
            billing: c,
            allowSimulation: false,
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(String label) async {
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }

      await tap(ownerStoreTest ? 'ストアでテスト購入' : '購入する');
      if (ownerStoreTest) await tap('決済画面へ');
      await tap('閉じる');
      expect(c.pending, true);
      await c.refresh();
      await t.pumpAndSettle();
      expect(c.canBuy, false);
      await tap('承認待ち・購入を復元');
      await tap('承認を待つ');
      expect(c.pending, true);
      await tap('購入を復元');
      await tap('却下・取消を確認済み');
      expect(c.canBuy, true);
      expect(api.orders, 1);
      await t.pumpWidget(const SizedBox());
    },
  );
  test('cancel does not grant, pending blocks another purchase until signed update', () async {
    final api = Fake(true);
    final c = Subscription(api, sales: true, clock: () => start);
    addTearDown(c.dispose);
    await c.refresh();
    api.error = rc.PurchasesErrorCode.purchaseCancelledError;
    await c.buy();
    expect(c.active, false);
    expect(c.canBuy, true);
    api.error = rc.PurchasesErrorCode.paymentPendingError;
    await c.buy();
    expect(c.pending, true);
    expect(c.canBuy, false);
    await c.buy();
    expect(api.orders, 2);
    api.current = info();
    await c.refresh();
    expect(c.pending, false);
    expect(c.active, true);
  });
}
