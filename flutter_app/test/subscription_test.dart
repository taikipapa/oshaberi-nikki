import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:oshaberi_nikki/ui/theme_settings.dart';

import 'theme_test.dart' show ThemeStore;

import 'package:flutter_test/flutter_test.dart' hide Fake;
import 'package:purchases_flutter/purchases_flutter.dart' as rc;
import 'package:oshaberi_nikki/services/subscription.dart';
import 'package:oshaberi_nikki/services/premium_access.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/domain/ui_theme.dart';

import 'billing_fixture.dart';

import 'package:oshaberi_nikki/services/banner_guard.dart';

import 'package:oshaberi_nikki/services/ads.dart';

void main() {
  testWidgets('unavailable eligibility never promises a trial', (t) async {
    expect(await trialEligibility(() async => null), isFalse);
    expect(
      await trialEligibility(() async => throw StateError('offline')),
      isFalse,
    );
    final gate = Completer<rc.IntroEligibilityStatus?>();
    final answer = trialEligibility(() => gate.future);
    await t.pump(const Duration(seconds: 3));
    expect(await answer, isFalse);
    gate.complete(rc.IntroEligibilityStatus.introEligibilityStatusEligible);
    await t.pump();
  });

  testWidgets(
    'opening the plan uses the startup quote without a second lookup',
    (t) async {
      final api = Fake(true);
      final c = Subscription(api, sales: true, clock: () => start);
      addTearDown(c.dispose);
      await c.refresh();
      final price = c.quote!.price;
      api.readGate = Completer<void>();
      await t.pumpWidget(
        MaterialApp(
          home: PremiumPlanPage(
            store: ThemeStore(),
            onChange: () {},
            chooseTheme: () async {},
            billing: c,
          ),
        ),
      );
      await t.pump();
      expect(c.busy, isFalse);
      expect(find.text('月額$price'), findsOneWidget);
      api.readGate!.complete();
    },
  );
  for (final apple in [true, false]) {
    testWidgets(
      'restore timeout releases the banner and ignores late access apple=$apple',
      (t) async {
        final late = Completer<rc.CustomerInfo>();
        final api = Fake(apple)..restoreGate = late;
        final session = Subscription(api, sales: true, clock: () => start);
        addTearDown(session.dispose);
        await session.refresh();
        final guard = BannerGuard();
        addTearDown(guard.dispose);
        await t.pumpWidget(
          MaterialApp(
            home: BannerScope(
              guard: guard,
              child: PremiumPlanPage(
                store: ThemeStore(),
                onChange: () {},
                chooseTheme: () async {},
                billing: session,
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final restore = find.byKey(const ValueKey('premium-restore'));
        final tap = t.widget<TextButton>(restore).onPressed!;
        tap();
        tap();
        await t.pump();
        await t.pump(const Duration(seconds: 59));
        expect(guard.value, isTrue);
        expect(session.busy, isTrue);
        expect(api.restores, 1);
        expect(t.widget<TextButton>(restore).onPressed, isNull);
        await session.restore();
        await session.buy();
        expect(api.restores, 1);
        expect(api.orders, 0);
        await t.pump(const Duration(seconds: 1));
        await t.pumpAndSettle();
        expect(guard.value, isFalse);
        expect(session.busy, isFalse);
        expect(session.checked, isFalse);
        expect(session.canBuy, isFalse);
        expect(session.canPersistFallback, isFalse);
        expect(session.suppressAds, isTrue);
        expect(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.textContaining('購入の復元を確認できませんでした'),
          ),
          findsOneWidget,
        );
        await t.tap(find.text('閉じる').last);
        await t.pumpAndSettle();
        expect(t.widget<TextButton>(restore).onPressed, isNotNull);
        late.complete(info(apple: apple));
        await t.pump();
        expect(session.active, isFalse);
        expect(session.checked, isFalse);
        expect(session.suppressAds, isTrue);
        await t.pump(const Duration(seconds: 30));
        await t.pumpAndSettle();
        expect(session.freeForAds, isTrue);
        expect(session.canBuy, isTrue);
        api.restoreGate = null;
        api.current = info(apple: apple);
        t.widget<TextButton>(restore).onPressed!();
        await t.pumpAndSettle();
        expect(api.restores, 2);
        expect(session.active, isTrue);
        expect(guard.value, isFalse);
        expect(find.text('購入を復元しました'), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      },
    );

    for (final paid in [false, true]) {
      testWidgets(
        'restore timeout keeps verified access or pending order apple=$apple paid=$paid',
        (t) async {
          final late = Completer<rc.CustomerInfo>();
          final api = Fake(apple)
            ..current = info(apple: apple, paid: paid)
            ..restoreGate = late;
          final session = Subscription(api, sales: true, clock: () => start);
          addTearDown(session.dispose);
          await session.refresh();
          if (!paid) {
            api.error = rc.PurchasesErrorCode.paymentPendingError;
            await session.buy();
          }
          final attempt = session.restore();
          await t.pump();
          await t.pump(const Duration(minutes: 1));
          expect(await attempt, contains('購入の復元を確認できませんでした'));
          expect(session.active, paid);
          expect(session.pending, !paid);
          expect(session.canResolvePending, isFalse);
          expect(session.canBuy, isFalse);
          expect(session.suppressAds, isTrue);
          final retry = api.restoreGate = Completer<rc.CustomerInfo>();
          final second = session.restore();
          await t.pump();
          late.complete(info(apple: apple, paid: !paid));
          await t.pump();
          expect(session.busy, isTrue);
          expect(session.active, paid);
          expect(session.pending, !paid);
          retry.complete(info(apple: apple));
          expect(await second, '購入を復元しました');
          expect(api.restores, 2);
          expect(session.pending, isFalse);
          expect(session.active, isTrue);
          expect(session.suppressAds, isTrue);
        },
      );
    }

    for (final outcome in [
      'success',
      'cancel',
      'failure',
      'pending',
      'timeout',
    ]) {
      testWidgets('checkout progress apple=$apple outcome=$outcome', (t) async {
        final delayReceipt = apple && outcome == 'success';
        final receipt = Completer<int?>();
        final api = Fake(apple, sandbox: delayReceipt)
          ..pause = Completer<void>();
        api.error = switch (outcome) {
          'cancel' => rc.PurchasesErrorCode.purchaseCancelledError,
          'failure' => rc.PurchasesErrorCode.networkError,
          'pending' => rc.PurchasesErrorCode.paymentPendingError,
          _ => null,
        };
        final session = Subscription(
          api,
          sales: true,
          clock: () => start,
          appleEnvironment: delayReceipt ? () async => 'sandbox' : null,
          sandboxExpiration: delayReceipt ? () => receipt.future : null,
        );
        addTearDown(session.dispose);
        await session.refresh();
        final guard = BannerGuard();
        addTearDown(guard.dispose);
        await t.pumpWidget(
          MaterialApp(
            home: BannerScope(
              guard: guard,
              child: PremiumPlanPage(
                store: ThemeStore(),
                onChange: () {},
                chooseTheme: () async {},
                billing: session,
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final buy = find.byKey(const ValueKey('premium-buy'));
        final restore = find.byKey(const ValueKey('premium-restore'));
        final rect = t.getRect(buy);
        final order = t.widget<FilledButton>(buy).onPressed!;
        final recover = t.widget<TextButton>(restore).onPressed!;
        order();
        order();
        recover();
        {
          await t.pumpAndSettle();
          expect(find.text('決済画面へ'), findsOneWidget);
          await t.tap(find.text('決済画面へ'));
        }
        await t.pump();
        await t.pump(const Duration(milliseconds: 350));
        void waiting(String text) {
          expect(
            find.descendant(of: buy, matching: find.text(text)),
            findsOneWidget,
          );
          expect(
            find.descendant(
              of: buy,
              matching: find.byType(CircularProgressIndicator),
            ),
            findsOneWidget,
          );
          expect(t.getRect(buy), rect);
          expect(t.widget<FilledButton>(buy).onPressed, isNull);
          expect(t.widget<TextButton>(restore).onPressed, isNull);
          expect(find.text('購入する'), findsNothing);
          expect(session.active, isFalse);
          expect(guard.value, isTrue);
        }

        waiting('読み込み中…');
        expect(api.orders, 1);
        session.foreground(false);
        session.foreground(true);
        await t.pump();
        waiting('購入内容を確認中…');
        order();
        recover();
        await t.pump(const Duration(seconds: 2));
        waiting('購入内容を確認中…');
        if (outcome == 'timeout') {
          await t.pump(const Duration(minutes: 2));
        } else {
          api.pause!.complete();
          if (delayReceipt) {
            await t.pump();
            await t.pump(const Duration(seconds: 1));
            waiting('購入内容を確認中…');
            expect(find.text('プレミアムへようこそ'), findsNothing);
            receipt.complete(
              start.add(const Duration(days: 1)).millisecondsSinceEpoch,
            );
          }
        }
        await t.pumpAndSettle();
        expect(guard.value, false);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(session.checkout, isNull);
        expect(api.orders, 1);
        expect(api.restores, 0);
        expect(session.active, outcome == 'success');
        expect(
          find.text('プレミアムへようこそ'),
          outcome == 'success' ? findsOneWidget : findsNothing,
        );
        if (outcome == 'success') {
          expect(buy, findsNothing);
          expect(find.text('ご加入いただき\nありがとうございます'), findsOneWidget);
        } else if (outcome == 'pending' || outcome == 'timeout') {
          expect(session.pending, isTrue);
          expect(session.canBuy, isFalse);
          expect(find.text('承認待ち・購入を復元'), findsOneWidget);
          await session.buy();
          expect(api.orders, 1);
          if (outcome == 'timeout') {
            api.pause!.complete();
            await t.pump();
            expect(session.active, isFalse);
            await session.restore();
            expect(session.active, isTrue);
          }
        } else {
          expect(session.canBuy, isTrue);
        }
        await t.pumpWidget(const SizedBox());
      });
    }
  }

  for (final sandbox in [true, false]) {
    test(
      'same iOS release buys and restores verified receipts sandbox=$sandbox',
      () async {
        final api = Fake(true, sandbox: sandbox);
        var checks = 0;
        final limit = start.add(const Duration(minutes: 3));
        final session = Subscription(
          api,
          sales: true,
          clock: () => start,
          appleEnvironment: () async => sandbox ? 'sandbox' : 'production',
          sandboxExpiration: () async {
            checks++;
            return limit.millisecondsSinceEpoch;
          },
        );
        addTearDown(session.dispose);
        await session.refresh();
        expect(session.canBuy, true);
        expect(session.usesSandbox, sandbox);
        await session.buy();
        expect(api.orders, 1);
        expect(session.active, true);
        expect(session.suppressAds, true);
        expect(await session.restore(), '購入を復元しました');
        expect(checks, sandbox ? 2 : 0);
        if (sandbox) expect(session.status?.expires, limit);
      },
    );
    test(
      'same iOS release rejects wrong active environment sandbox=$sandbox',
      () async {
        final api = Fake(true)..current = info(sandbox: !sandbox);
        final session = Subscription(
          api,
          sales: true,
          clock: () => start,
          appleEnvironment: () async => sandbox ? 'sandbox' : 'production',
          sandboxExpiration: () async =>
              start.add(const Duration(days: 1)).millisecondsSinceEpoch,
        );
        addTearDown(session.dispose);
        await session.refresh();
        expect(session.active, false);
        expect(session.canBuy, false);
        expect(session.suppressAds, true);
        api.current = info(paid: false, sandbox: !sandbox);
        await session.refresh();
        expect(session.active, false);
        expect(session.canBuy, true);
      },
    );
  }
  for (final environment in [null, 'xcode', 'sandbox']) {
    test(
      'unverified environment or missing local sandbox purchase grants nothing: $environment',
      () async {
        final api = Fake(true, sandbox: true)..current = info(sandbox: true);
        final session = Subscription(
          api,
          sales: true,
          clock: () => start,
          appleEnvironment: () async => environment,
          sandboxExpiration: () async => null,
        );
        addTearDown(session.dispose);
        await session.refresh();
        expect(session.active, false);
        expect(session.canBuy, false);
        expect(session.suppressAds, true);
      },
    );
  }

  // An owner's expired license test must not lock the public Android build
  // out of prices and ads, while a live test purchase still grants nothing.
  for (final paid in [false, true]) {
    test('Android release reads past test purchase paid=$paid', () async {
      final api = Fake(false)
        ..current = info(apple: false, sandbox: true, paid: paid);
      final session = Subscription(api, sales: true, clock: () => start);
      addTearDown(session.dispose);
      await session.refresh();
      expect(session.active, false);
      expect(session.checked, !paid);
      expect(session.canBuy, !paid);
      expect(session.freeForAds, !paid);
      expect(session.quote, paid ? isNull : isNotNull);
    });
  }

  for (final apple in [true, false]) {
    test('owner release accepts only its own test store apple=$apple', () {
      bool allowed(
        bool tester, {
        bool production = false,
        bool obsolete = false,
      }) => checkoutEnabled(
        release: true,
        sandbox: true,
        production: production,
        apple: apple,
        playTester: tester,
        obsolete: obsolete,
        ownerTest: true,
      );
      expect(allowed(!apple), true);
      expect(allowed(apple), false);
      expect(allowed(!apple, production: true), false);
      expect(allowed(!apple, obsolete: true), false);
    });
    for (final background in [false, true]) {
      testWidgets(
        'signed test renewal and cancellation follow actual expiry apple=$apple background=$background',
        (t) async {
          var now = start;
          final api = Fake(apple, sandbox: true);
          final c = Subscription(
            api,
            sandbox: true,
            sales: true,
            clock: () => now,
          );
          addTearDown(c.dispose);
          final interval = Duration(minutes: apple ? 3 : 5);
          api.current = info(
            apple: apple,
            sandbox: true,
            at: now,
            end: now.add(interval),
          );
          await c.refresh();
          expect(c.active, true);
          expect(c.suppressAds, true);
          now = now.add(interval);
          final end = now.add(const Duration(seconds: 47));
          api.current = info(
            apple: apple,
            sandbox: true,
            at: now,
            end: end,
            renews: false,
          );
          await t.pump(interval);
          expect(c.active, true);
          expect(c.status!.expires, end);
          expect(c.status!.renews, false);
          expect(await c.manage(), true);
          if (background) c.foreground(false);
          now = end.subtract(const Duration(seconds: 1));
          await t.pump(const Duration(seconds: 46));
          expect(c.active, true);
          now = end;
          api.current = info(apple: apple, sandbox: true, paid: false, at: now);
          if (background) c.foreground(true);
          await t.pump(const Duration(seconds: 1));
          expect(c.active, false);
          expect(c.checked, true);
          expect(c.suppressAds, false);
          expect(c.canBuy, true);
          expect(api.orders, 0);
        },
      );
    }
  }
  testWidgets(
    'foreground expiry removes theme and restores ad eligibility even with legacy ON',
    (t) async {
      final original = subscription;
      var now = start;
      final api = Fake(false, sandbox: true);
      final end = start.add(const Duration(seconds: 38));
      api.current = info(apple: false, sandbox: true, end: end, renews: false);
      final c = Subscription(api, sales: true, sandbox: true, clock: () => now);
      useSubscriptionForTest(c);
      final store = ThemeStore();
      await store.updateSettings(
        (s) => {
          'premiumTest': {'enabled': true},
          'uiTheme': uiThemeUpdate(null, UiThemeKind.purple),
          'freeThemeBeforeSubscription': uiThemeUpdate(null, UiThemeKind.blue),
        },
      );
      final ads = DiaryAds(store);
      addTearDown(() {
        ads.dispose();
        c.dispose();
        useSubscriptionForTest(original);
      });
      await c.refresh();
      expect(ads.premium, true);
      expect(effectiveTheme(store.state.settings), UiThemeKind.purple);
      now = end;
      api.current = info(apple: false, sandbox: true, at: end, paid: false);
      await t.pump(const Duration(seconds: 38));
      expect(ads.premium, false);
      expect(hasPremium(store.state.settings), false);
      expect(effectiveTheme(store.state.settings), UiThemeKind.blue);
      expect(store.state.settings.uiTheme, UiThemeKind.purple);
    },
  );

  test(
    'unconfigured sales and unconfigured ordinary releases cannot request ads',
    () {
      for (final sales in [true, false]) {
        final session = Subscription(null, sales: sales);
        expect(session.freeForAds, false);
        expect(session.suppressAds, true);
        session.dispose();
      }
    },
  );
  testWidgets(
    'free verification blocks ads during recheck, retries on foreground only',
    (t) async {
      final api = Fake(true);
      final c = Subscription(api, sales: true, clock: () => start);
      await c.refresh();
      expect(c.freeForAds, isTrue);
      api.offline = true;
      final check = c.refresh();
      expect(c.suppressAds, true);
      await check;
      expect(c.suppressAds, true);
      await t.pump(const Duration(seconds: 30));
      api.offline = false;
      await t.pump(const Duration(seconds: 59));
      expect(c.suppressAds, true);
      c.foreground(false);
      await t.pump(const Duration(minutes: 5));
      expect(c.suppressAds, true);
      c.foreground(true);
      await t.pump();
      expect(c.freeForAds, true);
      c.dispose();
    },
  );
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
      expect(await second.buy(), 'キャンセルしました');
      expect(await marker.exists(), isFalse);
      api.error = null;
      await second.buy();
      expect(second.active, isTrue);
      expect(await marker.exists(), isFalse);
    },
  );
  test(
    'shipping default, sandbox and obsolete configurations remain isolated',
    () {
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
        obsolete: simulation,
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
      expect(obsoleteConfiguration && subscription.sales, isFalse);
    },
  );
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
    now = start.add(const Duration(hours: 71));
    expect(c.active, true);
    now = start.add(const Duration(hours: 73));
    expect(c.active, false);
    expect(c.status!.expires, start.add(const Duration(days: 20)));
    now = start.add(const Duration(days: 20));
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
    testWidgets('trial renewal uses two lines above the footer apple=$apple', (
      t,
    ) async {
      t.view.physicalSize = const Size(320, 568);
      t.view.devicePixelRatio = 1;
      t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      final end = DateTime(2027, 12, 31, 12).toUtc();
      final api = Fake(apple)
        ..current = info(apple: apple, trial: true, end: end);
      final c = Subscription(api, sales: true, clock: () => start);
      addTearDown(c.dispose);
      await c.refresh();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PremiumPlanPage(
              store: ThemeStore(),
              onChange: () {},
              chooseTheme: () async {},
              billing: c,
            ),
            bottomNavigationBar: const SizedBox(height: 155),
          ),
        ),
      );
      await t.pumpAndSettle();
      const label = '無料体験中\n次回更新日 2027/12/31';
      final text = find.text(label);
      expect(text, findsOneWidget);
      final paragraph = t.renderObject<RenderParagraph>(text);
      final boxes = paragraph.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: label.length),
      );
      expect(boxes.map((b) => b.top).toSet(), hasLength(2));
      final bounds = t.getRect(text);
      expect(bounds.left, greaterThanOrEqualTo(0));
      expect(bounds.right, lessThanOrEqualTo(320));
      expect(bounds.bottom, lessThan(t.getTopLeft(find.text('キャラクターを選ぶ')).dy));
      expect(t.takeException(), isNull);
      for (final (trial, renews) in [
        (true, false),
        (false, false),
        (false, true),
      ]) {
        api.current = info(
          apple: apple,
          trial: trial,
          renews: renews,
          end: end,
        );
        await c.refresh();
        await t.pumpAndSettle();
        expect(
          find.text(trial ? '無料体験中  期限 2027/12/31' : 'ご加入いただき\nありがとうございます'),
          findsOneWidget,
        );
      }
      expect(api.orders, 0);
    });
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
      await c.refresh();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PremiumPlanPage(
              store: ThemeStore(),
              onChange: () {},
              chooseTheme: () async {},
              billing: c,
            ),
            bottomNavigationBar: const SizedBox(height: 155),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('月額￥300'), findsOneWidget);
      expect(find.textContaining('無料体験後は'), findsNothing);
      api.price = 1200;
      api.label = '¥1,200';
      await t.tap(find.text(ownerStoreTest ? 'ストアでテスト購入' : '購入する'));
      await t.pumpAndSettle();
      {
        await t.tap(find.text('決済画面へ'));
        await t.pumpAndSettle();
      }
      expect(api.orders, 0);
      expect(find.text('購入条件をもう一度ご確認ください'), findsOneWidget);
      await t.tap(find.text('閉じる'));
      await t.pumpAndSettle();
      expect(find.text('月額¥1,200'), findsOneWidget);
      expect(find.textContaining('無料体験後は月額¥1,200'), findsNothing);
      expect(find.textContaining('￥300'), findsNothing);
      if (ownerStoreTest) {
        expect(find.byType(Switch), findsNothing);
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
        await t.pumpAndSettle();
        expect(find.textContaining('無料体験後は月額¥1,200'), findsOneWidget);
        await t.tap(find.text('決済画面へ'));
      }
      await t.pumpAndSettle();
      expect(api.purchased!.price, '¥1,200');
      expect(api.orders, 1);
      expect(find.text('プレミアムへようこそ'), findsOneWidget);
      await t.tap(find.text('閉じる'));
      await t.pumpAndSettle();
      expect(find.byType(Switch), findsNothing);
      expect(c.active, true);
      await t.tap(find.text('ストアで契約管理・解約'));
      await t.pumpAndSettle();
      expect(api.manages, 1);
      api.current = info(apple: apple, paid: false, sandbox: ownerStoreTest);
      await c.refresh();
      await t.pumpAndSettle();
      api.current = info(apple: apple, sandbox: ownerStoreTest);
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
    test('eligibility and exact checkout period apple=$apple', () {
      for (final (period, label) in [
        (const rc.Period(rc.PeriodUnit.week, 1, 'P1W'), '7日間'),
        (const rc.Period(rc.PeriodUnit.day, 7, 'P7D'), '7日間'),
        (const rc.Period(rc.PeriodUnit.week, 2, 'P2W'), '14日間'),
        (const rc.Period(rc.PeriodUnit.day, 3, 'P3D'), '3日間'),
        (month, '1か月'),
      ]) {
        final item = product(apple, period: period, includeLegacy: !apple);
        final quote = monthlyQuote(item, apple: apple, eligible: true)!;
        expect(quote.trialPeriod, label);
        if (apple) {
          expect(monthlyQuote(item, apple: true)!.trialPeriod, isNull);
          expect(quote.params.package, same(item));
        } else {
          expect(quote.params.subscriptionOption!.id, currentTrialId);
          expect(
            quote.params.subscriptionOption!.pricingPhases.first.billingPeriod,
            period,
          );
        }
      }
      if (!apple) {
        expect(
          monthlyQuote(
            product(false, trial: false, includeLegacy: true),
            apple: false,
          )!.optionId,
          trialId,
        );
      }
      expect(
        monthlyQuote(
          product(apple, billing: 'P1W'),
          apple: apple,
          eligible: true,
        ),
        isNull,
      );
      final unknown = monthlyQuote(
        product(
          apple,
          period: const rc.Period(rc.PeriodUnit.unknown, 0, 'unknown'),
          includeLegacy: !apple,
        ),
        apple: apple,
        eligible: true,
      )!;
      expect(unknown.trialPeriod, isNull);
      expect(unknown.optionId, apple ? appleMonthly : currentTrialId);
      if (!apple) expect(unknown.params.subscriptionOption!.id, currentTrialId);
    });
    test(
      'product failure preserves verification and permits retry apple=$apple',
      () async {
        final api = Fake(apple)..quoteFailed = true;
        final c = Subscription(api, sales: true, clock: () => start);
        addTearDown(c.dispose);
        await c.refresh();
        expect(c.checked, isTrue);
        expect(c.canBuy, isFalse);
        expect(c.problem, isNotNull);
        api.quoteFailed = false;
        await c.refresh();
        expect(c.canBuy, isTrue);
        api.quoteFailed = true;
        await c.buy();
        expect(api.orders, 0);
        expect(c.checked, isTrue);
        expect(c.quote, isNull);
      },
    );
    testWidgets('trial label follows the purchased offer apple=$apple', (
      t,
    ) async {
      final api = Fake(apple)
        ..period = const rc.Period(rc.PeriodUnit.week, 1, 'P1W');
      final c = Subscription(api, sales: true, clock: () => start);
      addTearDown(c.dispose);
      await c.refresh();
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: PremiumPlanPage(
              store: ThemeStore(),
              onChange: () {},
              chooseTheme: () async {},
              billing: c,
            ),
          ),
        ),
      );
      const checking = '購入条件はストアで確認します';
      expect(find.text(checking), findsNothing);
      expect(find.bySemanticsLabel(checking), findsNothing);
      expect(find.text('初回7日間無料'), findsOneWidget);
      expect(find.text('月額￥300'), findsOneWidget);
      await t.pumpAndSettle();
      expect(find.text('初回7日間無料'), findsOneWidget);
      expect(find.text('月額￥300'), findsOneWidget);
      api.price = 1200;
      api.label = '¥1,200';
      api.period = month;
      await c.refresh();
      await t.pumpAndSettle();
      expect(find.text('初回1か月無料'), findsOneWidget);
      expect(find.text('月額¥1,200'), findsOneWidget);
      expect(find.textContaining('無料体験後は月額¥1,200'), findsNothing);
      expect(find.textContaining('￥300'), findsNothing);
      api.quoteFailed = true;
      await c.refresh();
      await t.pumpAndSettle();
      expect(find.textContaining('¥1,200'), findsNothing);
      expect(find.textContaining('￥300'), findsNothing);
      expect(c.canBuy, isFalse);
      api.quoteFailed = false;
      api.price = 480;
      api.label = '480円';
      api.eligible = false;
      await c.refresh();
      await t.pumpAndSettle();
      expect(find.textContaining('無料'), findsNothing);
      expect(find.text('月額480円'), findsOneWidget);
      expect(find.textContaining('自動更新'), findsNothing);
      expect(c.canBuy, isTrue);
      api.eligible = true;
      api.period = const rc.Period(rc.PeriodUnit.unknown, 0, 'invalid');
      await c.refresh();
      await t.pumpAndSettle();
      expect(find.textContaining('無料'), findsNothing);
      expect(c.canBuy, isTrue);
    });
    for (final trial in [false, true]) {
      test(
        'renewal change requires another tap apple=$apple trial=$trial',
        () async {
          final api = Fake(apple)..eligible = trial;
          final c = Subscription(api, sales: true, clock: () => start);
          addTearDown(c.dispose);
          await c.refresh();
          final shown = c.quote!;
          api.price = 1200;
          api.label = '¥1,200';
          expect(await c.buy(displayed: shown), contains('購入条件'));
          expect(api.orders, 0);
          expect(c.pending, isFalse);
          expect(c.quote!.price, '¥1,200');
          expect(c.quote!.trialPeriod, trial ? '1か月' : null);
          expect(await c.buy(displayed: shown), contains('購入条件'));
          expect(api.orders, 0);
          await c.buy(displayed: c.quote);
          expect(api.orders, 1);
          expect(c.active, isTrue);
          final order = api.purchased!;
          expect(order.price, '¥1,200');
          expect(order.currency, 'JPY');
          if (apple) {
            expect(order.params.package!.storeProduct.price, 1200);
          } else {
            final option = order.params.subscriptionOption!;
            expect(option.id, trial ? currentTrialId : 'monthly');
            expect(option.pricingPhases.last.price.amountMicros, 1200000000);
          }
        },
      );
    }
    test(
      'numeric price change blocks checkout even for an unchanged label apple=$apple',
      () async {
        final api = Fake(apple);
        final c = Subscription(api, sales: true, clock: () => start);
        addTearDown(c.dispose);
        await c.refresh();
        api.label = c.quote!.price;
        api.price = 480;
        await c.buy();
        expect(api.orders, 0);
        expect(c.pending, isFalse);
        expect(c.quote, isNull);
        await c.refresh();
        expect(c.canBuy, isFalse);
        api.label = '￥480';
        await c.refresh();
        expect(c.quote!.price, '￥480');
        expect(c.canBuy, isTrue);
      },
    );
    test(
      'product outage leaves restore and access usable apple=$apple',
      () async {
        final api = Fake(apple);
        final c = Subscription(api, sales: true, clock: () => start);
        addTearDown(c.dispose);
        await c.refresh();
        api.quoteFailed = true;
        await c.refresh();
        expect(c.quote, isNull);
        expect(c.canBuy, isFalse);
        api.current = info(apple: apple);
        await c.restore();
        expect(api.restores, 1);
        expect(c.active, isTrue);
        expect(c.suppressAds, isTrue);
        expect(api.orders, 0);
      },
    );
    test('changed trial requires reconfirmation apple=$apple', () async {
      final api = Fake(apple);
      final c = Subscription(api, sales: true, clock: () => start);
      addTearDown(c.dispose);
      await c.refresh();
      api.period = const rc.Period(rc.PeriodUnit.week, 1, 'P1W');
      await c.buy();
      expect(api.orders, 0);
      expect(c.quote!.trialPeriod, '7日間');
      await c.buy();
      expect(api.orders, 1);
    });
    test(
      'monthly quote, wrong product, wrong price, eligibility apple=$apple',
      () {
        Quote? select(rc.Package p) =>
            monthlyQuote(p, apple: apple, eligible: true);
        expect(select(product(apple))!.trialPeriod, '1か月');
        expect(select(product(apple, trial: false))!.trialPeriod, isNull);
        expect(select(product(apple, id: 'other')), isNull);
        expect(select(product(apple, price: 299))!.price, '￥299');
        for (final value in [
          0.0,
          -1.0,
          0.5,
          double.nan,
          double.infinity,
          double.maxFinite,
        ]) {
          expect(
            select(product(apple, price: value)),
            isNull,
            reason: '$value',
          );
        }
        for (final invalid in ['  ', '無料', '￥0', '￥480', 'USD 300', '-300円']) {
          expect(select(product(apple, label: invalid)), isNull);
        }
        for (final display in [
          '￥１，２００',
          'JPY 1,200',
          '1.200 ¥',
          '¥1,200.00',
          '1 200 円',
        ]) {
          expect(
            select(product(apple, price: 1200, label: display))!.price,
            display,
          );
        }
        expect(select(product(apple, currency: 'USD')), isNull);
        if (!apple) {
          expect(select(product(false, trialCurrency: 'USD')), isNull);
          for (final price in const [
            rc.Price('￥0', 0, 'JPY'),
            rc.Price('￥480', 480000000, 'JPY'),
            rc.Price('￥300', 300000001, 'JPY'),
            rc.Price('', 300000000, 'JPY'),
            rc.Price('USD 300', 300000000, 'USD'),
          ]) {
            final phase = rc.PricingPhase(
              month,
              rc.RecurrenceMode.infiniteRecurring,
              0,
              price,
              null,
            );
            expect(select(product(false, baseRenewal: phase)), isNull);
            expect(select(product(false, trialRenewal: phase)), isNull);
          }
        }
        if (apple) {
          expect(monthlyQuote(product(true), apple: true)!.trialPeriod, isNull);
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
      await c.refresh();
      await t.pumpWidget(
        MaterialApp(
          home: PremiumPlanPage(
            store: ThemeStore(),
            onChange: () {},
            chooseTheme: () async {},
            billing: c,
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> tap(String label) async {
        await t.tap(find.text(label));
        await t.pumpAndSettle();
      }

      await tap(ownerStoreTest ? 'ストアでテスト購入' : '購入する');
      await tap('決済画面へ');
      await tap('閉じる');
      const waiting = 'お支払いの承認を待っています';
      expect(find.text(waiting), findsOneWidget);
      expect(find.bySemanticsLabel(waiting), findsOneWidget);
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
