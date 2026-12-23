import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oshaberi_nikki/services/subscription.dart';
import 'package:purchases_flutter/purchases_flutter.dart' as rc;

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
rc.SubscriptionOption option(
  bool trial, {
  String id = trialId,
  rc.PricingPhase phase = intro,
  rc.PricingPhase renewal = normal,
}) => rc.SubscriptionOption(
  trial ? id : 'monthly',
  playMonthly,
  monthlyId,
  [if (trial) phase, renewal],
  [],
  !trial,
  month,
  false,
  renewal,
  trial ? phase : null,
  null,
  ctx,
  null,
);
rc.Package product(
  bool apple, {
  String? id,
  double price = 300,
  String? label,
  String currency = 'JPY',
  rc.PricingPhase? baseRenewal,
  rc.PricingPhase? trialRenewal,
  String trialCurrency = 'JPY',
  bool trial = true,
  bool base = true,
  rc.Period period = month,
  bool includeLegacy = false,
  String billing = 'P1M',
}) {
  final formatted = label ?? '￥${price.toStringAsFixed(0)}';
  final renewal = rc.PricingPhase(
    month,
    rc.RecurrenceMode.infiniteRecurring,
    0,
    rc.Price(
      formatted,
      price.isFinite && price.abs() < 1e10 ? (price * 1000000).round() : 0,
      currency,
    ),
    null,
  );
  return rc.Package(
    r'$rc_monthly',
    rc.PackageType.monthly,
    rc.StoreProduct(
      id ?? (apple ? appleMonthly : playMonthly),
      '',
      '',
      price,
      formatted,
      currency,
      productCategory: rc.ProductCategory.subscription,
      subscriptionPeriod: billing,
      introductoryPrice: apple && trial
          ? rc.IntroductoryPrice(
              0,
              '無料',
              period.iso8601,
              1,
              period.unit,
              period.value,
            )
          : null,
      subscriptionOptions: apple
          ? null
          : [
              if (base) option(false, renewal: baseRenewal ?? renewal),
              if (includeLegacy) option(true, renewal: renewal),
              if (trial)
                option(
                  true,
                  id: currentTrialId,
                  renewal: trialRenewal ?? renewal,
                  phase: rc.PricingPhase(
                    period,
                    rc.RecurrenceMode.finiteRecurring,
                    1,
                    rc.Price('￥0', 0, trialCurrency),
                    null,
                  ),
                ),
            ],
    ),
    ctx,
  );
}

rc.CustomerInfo info({
  bool apple = true,
  bool paid = true,
  bool sandbox = false,
  bool verified = true,
  bool renews = true,
  bool trial = false,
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
    periodType: trial ? rc.PeriodType.trial : rc.PeriodType.unknown,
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
  double price = 300;
  String? label;
  Quote? purchased;
  int orders = 0, restores = 0, manages = 0;
  bool eligible = true, offline = false;
  rc.Period period = month;
  rc.PurchasesErrorCode? error, restoreError;
  Completer<void>? pause, readGate;
  Completer<rc.CustomerInfo>? restoreGate;
  @override
  Future<void> connect(void Function(rc.CustomerInfo) update) async {
    listener = update;
  }

  @override
  Future<rc.CustomerInfo> read() async {
    if (readGate != null) await readGate!.future;
    if (offline) throw StateError('offline');
    return current;
  }

  @override
  Future<Quote?> quote() async {
    await quoteGate?.future;
    if (quoteFailed) throw StateError('product unavailable');
    return monthlyQuote(
      product(
        apple,
        trial: eligible,
        period: period,
        price: price,
        label: label,
      ),
      apple: apple,
      eligible: eligible,
    );
  }

  Completer<void>? quoteGate;
  bool quoteFailed = false;
  @override
  Future<rc.CustomerInfo> purchase(Quote q) async {
    purchased = q;
    orders++;
    await pause?.future;
    if (error != null) throw PlatformException(code: error!.index.toString());
    return current = info(apple: apple, sandbox: sandbox);
  }

  @override
  Future<rc.CustomerInfo> restore() async {
    restores++;
    if (restoreGate != null) return restoreGate!.future;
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

// Use the same receipt verifier as the app. No local settings grant access.
Future<void> verifiedMembership({bool paid = true}) async {
  final original = subscription;
  final api = Fake(true)..current = info(paid: paid);
  final session = Subscription(api, sales: false, clock: () => start);
  useSubscriptionForTest(session);
  addTearDown(() {
    session.dispose();
    useSubscriptionForTest(original);
  });
  await session.refresh();
  session.foreground(false);
  expect(session.active, paid);
}
