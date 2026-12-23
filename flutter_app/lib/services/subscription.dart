import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:purchases_flutter/purchases_flutter.dart' as rc;
import 'package:url_launcher/url_launcher.dart';

import 'access_history.dart';
import 'trial_snapshot.dart';
export 'trial_snapshot.dart' show trialDuration;

const appleMonthly = 'oshaberi_premium_monthly';
const monthlyId = 'premium_monthly';
const playMonthly = '$monthlyId:monthly';
const trialId = 'monthly:free-trial-1month';
// Old releases explicitly select trialId. Never repurpose that offer.
const currentTrialId = 'monthly:free-trial-current';
typedef Quote = ({
  String price,
  double amount,
  String currency,
  String? trialPeriod,
  String optionId,
  rc.PurchaseParams params,
});

bool _sameTerms(Quote? shown, Quote current) =>
    shown != null &&
    shown.amount == current.amount &&
    shown.currency == current.currency &&
    shown.price == current.price &&
    shown.trialPeriod == current.trialPeriod &&
    shown.optionId == current.optionId;

typedef Access = ({
  DateTime observed,
  DateTime? expires,
  bool renews,
  bool trial,
});

// Pin the two public clients of the diary project. No secret API keys.
const sandboxRequested = bool.fromEnvironment('OSHABERI_RC_SANDBOX');
const productionRequested = bool.fromEnvironment('OSHABERI_SALES_ENABLED');
// Reject obsolete build inputs, including a legacy file supplied by mistake.
const obsoleteConfiguration =
    bool.hasEnvironment('OSHABERI_PREMIUM_TEST') ||
    bool.hasEnvironment('OSHABERI_INTERNAL_TESTFLIGHT');
const storeTestRequested = bool.fromEnvironment('OSHABERI_OWNER_STORE_TEST');
const playTesterConfirmed = bool.fromEnvironment(
  'OSHABERI_PLAY_LICENSE_TESTER',
);
const ownerStoreTest =
    storeTestRequested &&
    sandboxRequested &&
    !productionRequested &&
    !obsoleteConfiguration;
const sandboxBuild =
    ownerStoreTest ||
    (!storeTestRequested &&
        sandboxRequested &&
        !kReleaseMode &&
        !productionRequested &&
        !obsoleteConfiguration);
bool validPublicKey(String key, bool apple) =>
    sha256.convert(utf8.encode(key)).toString() ==
    (apple
        ? '69bb9539d72e0b10a09604625b2d2a714f3ee91a2a0781bbbdfa18f1e74a8aa0'
        : '772a8884ae1248bbb62c246d471eb7727735333a60b962ffb99e9e762313ec2d');

Uri managementUri(bool apple) => apple
    ? Uri.https('apps.apple.com', '/account/subscriptions')
    : Uri.https('play.google.com', '/store/account/subscriptions', {
        'sku': monthlyId,
        'package': 'com.daitaina.oshaberinikki',
      });

// Only a server-verified response for this platform can change access.
Access? verifyAccess(
  rc.CustomerInfo info, {
  required bool apple,
  required DateTime now,
  required DateTime since,
  bool sandbox = false,
}) {
  final observed = DateTime.tryParse(info.requestDate)?.toUtc();
  final rights = info.entitlements;
  if (observed == null ||
      observed.isBefore(since) ||
      observed.isAfter(now.add(const Duration(minutes: 1))) ||
      rights.verification != rc.VerificationResult.verified) {
    return null;
  }
  final e = rights.all['premium'];
  final active = rights.active['premium'];
  final free = (observed: observed, expires: null, renews: false, trial: false);
  if (e == null) {
    return active == null && info.activeSubscriptions.isEmpty ? free : null;
  }
  if (e.identifier != 'premium' ||
      e.verification != rc.VerificationResult.verified ||
      e.store != (apple ? rc.Store.appStore : rc.Store.playStore) ||
      e.isSandbox != sandbox ||
      e.ownershipType == rc.OwnershipType.familyShared ||
      (apple
          ? e.productIdentifier != appleMonthly
          : e.productIdentifier != monthlyId &&
                e.productIdentifier != playMonthly) ||
      (!apple && e.productPlanIdentifier != 'monthly') ||
      (e.isActive ? active != e : active != null)) {
    return null;
  }
  final sub =
      info.subscriptionsByProductIdentifier[e.productIdentifier] ??
      info.subscriptionsByProductIdentifier[apple ? appleMonthly : monthlyId];
  if (sub != null &&
      (sub.store != e.store ||
          sub.isSandbox != e.isSandbox ||
          sub.productPlanIdentifier != e.productPlanIdentifier ||
          (sub.productIdentifier != e.productIdentifier &&
              (apple || sub.productIdentifier != monthlyId)))) {
    return null;
  }
  if (!e.isActive || sub?.refundedAt != null || sub?.isActive == false) {
    return free;
  }
  var end = DateTime.tryParse(e.expirationDate ?? '')?.toUtc();
  if (end == null) return null;
  final grace = DateTime.tryParse(sub?.gracePeriodExpiresDate ?? '')?.toUtc();
  if (grace != null && grace.isAfter(end)) end = grace;
  if (!end.isAfter(observed) || !end.isAfter(now)) return null;
  return (
    observed: observed,
    expires: end,
    renews: e.willRenew,
    trial: e.periodType == rc.PeriodType.trial,
  );
}

// Eligibility only affects the invitation. StoreKit applies the offer itself.
Future<TrialEligibility> readTrialEligibility(
  Future<rc.IntroEligibilityStatus?> Function() read,
) async {
  try {
    return switch (await read().timeout(const Duration(seconds: 2))) {
      rc.IntroEligibilityStatus.introEligibilityStatusEligible =>
        TrialEligibility.eligible,
      rc.IntroEligibilityStatus.introEligibilityStatusIneligible =>
        TrialEligibility.ineligible,
      _ => TrialEligibility.unknown,
    };
  } catch (_) {
    return TrialEligibility.failed;
  }
}

Future<bool> trialEligibility(
  Future<rc.IntroEligibilityStatus?> Function() read,
) async => await readTrialEligibility(read) == TrialEligibility.eligible;

// Compare the displayed yen amount with the SDK value, but always render
// the original localized store text. A stale label must not enable a retry.
bool _matchesYenLabel(String label, double amount) {
  final compact = label
      .replaceAllMapped(
        RegExp('[０-９]'),
        (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xfee0),
      )
      .replaceAll(RegExp(r'[\s\u200e\u200f\u061c]'), '')
      .replaceAll('，', ',')
      .replaceAll('．', '.');
  final digits = compact
      .replaceFirst(RegExp(r'^(?:JP)?[¥￥]|^JPY'), '')
      .replaceFirst(RegExp(r'(?:円|JPY|(?:JP)?[¥￥])$'), '')
      .replaceFirst(RegExp(r'[.,]00?$'), '');
  if (!RegExp(r'^(?:[0-9]+|[0-9]{1,3}(?:[.,ʼ’\x27][0-9]{3})+)$')
      .hasMatch(digits)) {
    return false;
  }
  return digits.replaceAll(RegExp('[^0-9]'), '') == amount.toStringAsFixed(0);
}

Quote? monthlyQuote(
  rc.Package package, {
  required bool apple,
  bool eligible = false,
}) {
  final product = package.storeProduct;
  // Both stores sell this plan in whole yen. Keep the micros conversion
  // within the exact integer range of the SDK's double-valued price.
  const microsPerYen = 1000000;
  const maxExactMicros = (1 << 53) - 1;
  if (package.identifier != r'$rc_monthly' ||
      package.packageType != rc.PackageType.monthly ||
      package.presentedOfferingContext.offeringIdentifier != 'default' ||
      product.identifier != (apple ? appleMonthly : playMonthly) ||
      product.subscriptionPeriod != 'P1M' ||
      product.productCategory != rc.ProductCategory.subscription ||
      !product.price.isFinite ||
      product.price <= 0 ||
      product.price.truncateToDouble() != product.price ||
      product.price > maxExactMicros ~/ microsPerYen ||
      product.currencyCode != 'JPY' ||
      !_matchesYenLabel(product.priceString, product.price)) {
    return null;
  }
  if (apple) {
    final intro = product.introductoryPrice;
    if (intro != null && intro.price != 0) return null;
    return (
      price: product.priceString,
      amount: product.price,
      currency: product.currencyCode,
      trialPeriod: eligible && intro != null && intro.cycles == 1
          ? trialDuration(intro.period)
          : null,
      optionId: appleMonthly,
      params: rc.PurchaseParams.package(package),
    );
  }
  rc.SubscriptionOption? normal;
  final trials = <String, rc.SubscriptionOption>{};
  for (final option
      in product.subscriptionOptions ?? <rc.SubscriptionOption>[]) {
    if (option.id != 'monthly' &&
        option.id != trialId &&
        option.id != currentTrialId) {
      continue;
    }
    final base = option.id == 'monthly';
    final phases = option.pricingPhases;
    if (option.isBasePlan != base ||
        option.isPrepaid ||
        option.installmentsInfo != null ||
        option.productId != monthlyId ||
        option.storeProductId != playMonthly ||
        phases.length != (base ? 1 : 2)) {
      return null;
    }
    final last = phases.last;
    if (last.price.currencyCode != product.currencyCode ||
        last.price.amountMicros <= 0 ||
        last.price.amountMicros != product.price.toInt() * microsPerYen ||
        !_matchesYenLabel(last.price.formatted, product.price) ||
        last.billingPeriod?.iso8601 != 'P1M' ||
        last.recurrenceMode != rc.RecurrenceMode.infiniteRecurring) {
      return null;
    }
    if (base) {
      if (normal != null) return null;
      normal = option;
    } else {
      final first = phases.first;
      if (trials.containsKey(option.id) ||
          first.price.amountMicros != 0 ||
          first.price.currencyCode != last.price.currencyCode ||
          !((first.recurrenceMode == rc.RecurrenceMode.finiteRecurring &&
                  first.billingCycleCount == 1) ||
              (first.recurrenceMode == rc.RecurrenceMode.nonRecurring &&
                  first.billingCycleCount == 0))) {
        return null;
      }
      trials[option.id] = option;
    }
  }
  if (normal == null) return null;
  // Play returns eligible acquisition offers. Select explicitly, independent of
  // the SDK default, so checkout uses exactly the price phases shown.
  final trial = trials[currentTrialId] ?? trials[trialId];
  final selected = trial ?? normal;
  final renewal = selected.pricingPhases.last.price;
  return (
    price: renewal.formatted,
    amount: product.price,
    currency: renewal.currencyCode,
    trialPeriod: trialDuration(
      trial?.pricingPhases.first.billingPeriod?.iso8601,
    ),
    optionId: selected.id,
    params: rc.PurchaseParams.subscriptionOption(selected),
  );
}

/// Keep the offer separate from the invitation shown at checkout.
TrialSnapshot trialFacts(
  rc.Package item, {
  required bool apple,
  required TrialEligibility eligibility,
  required Quote? validated,
}) {
  if (validated == null) return const TrialSnapshot(PeriodState.unknown);
  if (apple) {
    final intro = item.storeProduct.introductoryPrice;
    if (intro == null) return const TrialSnapshot(PeriodState.none);
    if (intro.cycles != 1) {
      return TrialSnapshot(PeriodState.unknown, eligibility);
    }
    return TrialSnapshot.period(intro.period, eligibility);
  }
  // Play filters offers for the current account. A base plan alone cannot
  // establish that the store has no trial or that the person used one.
  if (validated.optionId == 'monthly') {
    return const TrialSnapshot(PeriodState.notOffered);
  }
  return TrialSnapshot.period(
    validated
        .params
        .subscriptionOption
        ?.pricingPhases
        .first
        .billingPeriod
        ?.iso8601,
    TrialEligibility.eligible,
  );
}

abstract interface class TrialReader {
  TrialSnapshot get latestTrial;
  Future<TrialSnapshot> inspectTrial();
  void clearTrial({bool failed = false});
}

abstract interface class SubscriptionStore {
  bool get apple;
  Future<void> connect(void Function(rc.CustomerInfo) update);
  Future<rc.CustomerInfo> read();
  Future<Quote?> quote();
  Future<rc.CustomerInfo> purchase(Quote quote);
  Future<rc.CustomerInfo> restore();
  Future<bool> manage();
  void close();
}

class RevenueCatStore implements SubscriptionStore, TrialReader {
  RevenueCatStore._(this.apple, this._key);
  @override
  final bool apple;
  final String _key;
  void Function(rc.CustomerInfo)? _listener;
  String? _user;
  bool _configuredHere = false, _closed = false;
  Future<void>? _connection;
  static RevenueCatStore? configured() {
    if (obsoleteConfiguration) return null;
    if (storeTestRequested &&
        (!ownerStoreTest ||
            (Platform.isAndroid && !playTesterConfirmed) ||
            (Platform.isIOS && playTesterConfirmed))) {
      return null;
    }
    if (!Platform.isIOS && !Platform.isAndroid) return null;
    if (sandboxRequested && !sandboxBuild) return null;
    if (productionRequested && !kReleaseMode) {
      return null;
    }
    final apple = Platform.isIOS;
    final key = apple
        ? const String.fromEnvironment('OSHABERI_RC_IOS_PUBLIC_KEY')
        : const String.fromEnvironment('OSHABERI_RC_ANDROID_PUBLIC_KEY');
    return validPublicKey(key, apple) ? RevenueCatStore._(apple, key) : null;
  }

  @override
  Future<void> connect(void Function(rc.CustomerInfo) update) =>
      _connection ??= _connect(update).whenComplete(() => _connection = null);

  Future<void> _connect(void Function(rc.CustomerInfo) update) async {
    if (_closed) throw StateError('closed');
    if (_listener != null) return;
    if (!_configuredHere) {
      if (await rc.Purchases.isConfigured) throw StateError('configured');
      await rc.Purchases.setLogLevel(rc.LogLevel.error);
      await rc.Purchases.setLogHandler((_, _) {});
      await rc.Purchases.configure(
        rc.PurchasesConfiguration(_key)
          ..entitlementVerificationMode =
              rc.EntitlementVerificationMode.informational
          ..purchasesAreCompletedBy =
              const rc.PurchasesAreCompletedByRevenueCat()
          ..deviceIdentifierCollectionMode =
              rc.DeviceIdentifierCollectionMode.manualOnly
          ..diagnosticsEnabled = false,
      );
      _configuredHere = true;
    }
    // Retry identity lookup after a partial connection, never adopt another client.
    _user = await rc.Purchases.appUserID;
    if (_closed) return;
    rc.Purchases.addCustomerInfoUpdateListener(update);
    _listener = update;
  }

  Future<void> _identity() async {
    if (_user == null || await rc.Purchases.appUserID != _user) {
      throw const AccountChanged();
    }
  }

  @override
  Future<rc.CustomerInfo> read() async {
    await _identity();
    await rc.Purchases.invalidateCustomerInfoCache();
    final info = await rc.Purchases.getCustomerInfo();
    await _identity();
    return info;
  }

  @override
  TrialSnapshot latestTrial = const TrialSnapshot(PeriodState.notFetched);
  int _trialEpoch = 0;
  @override
  void clearTrial({bool failed = false}) {
    _trialEpoch++;
    latestTrial = TrialSnapshot(
      failed ? PeriodState.failed : PeriodState.notFetched,
    );
  }

  Future<(Quote?, TrialSnapshot)> _offer() async {
    final offering = (await rc.Purchases.getOfferings()).all['default'];
    final item = offering?.monthly;
    if (item == null || offering?.identifier != 'default') {
      return (null, const TrialSnapshot(PeriodState.failed));
    }
    var eligibility = TrialEligibility.unknown;
    if (apple && item.storeProduct.introductoryPrice != null) {
      eligibility = await readTrialEligibility(
        () async =>
            (await rc.Purchases.checkTrialOrIntroductoryPriceEligibility([
              appleMonthly,
            ]))[appleMonthly]?.status,
      );
    }
    final q = monthlyQuote(
      item,
      apple: apple,
      eligible: eligibility == TrialEligibility.eligible,
    );
    return (
      q,
      trialFacts(item, apple: apple, eligibility: eligibility, validated: q),
    );
  }

  @override
  Future<Quote?> quote() async {
    final epoch = ++_trialEpoch;
    final (quote, facts) = await _offer();
    if (!_closed && epoch == _trialEpoch) latestTrial = facts;
    return quote;
  }

  @override
  Future<TrialSnapshot> inspectTrial() async {
    await _identity();
    final result = await _offer();
    await _identity();
    return result.$2;
  }

  @override
  Future<rc.CustomerInfo> purchase(Quote quote) async {
    await _identity();
    final info = (await rc.Purchases.purchase(quote.params)).customerInfo;
    await _identity();
    return info;
  }

  @override
  Future<rc.CustomerInfo> restore() async {
    await _identity();
    final info = await rc.Purchases.restorePurchases();
    await _identity();
    return info;
  }

  @override
  Future<bool> manage() async {
    if (apple && (ownerStoreTest || productionRequested)) {
      return await const MethodChannel('com.daitaina.oshaberi/links')
              .invokeMethod<bool>('manageStoreSubscription') ??
          false;
    }
    return launchUrl(
      managementUri(apple),
      mode: LaunchMode.externalApplication,
    );
  }

  @override
  void close() {
    _closed = true;
    if (_listener != null) {
      rc.Purchases.removeCustomerInfoUpdateListener(_listener!);
    }
  }
}

class AccountChanged implements Exception {
  const AccountChanged();
}

enum CheckoutStage { preparing, store, verifying }

enum PlanAction { refresh, buy, restore }

class Subscription extends ChangeNotifier {
  Subscription(
    this.store, {
    required this.sales,
    this.sandbox = false,
    this.sampleAds = false,
    this.appleEnvironment,
    this.sandboxExpiration,
    this.history,
    this.uptime,
    this.account,
    this.offlineProbe,
    this.pendingFile,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;
  final SubscriptionStore? store;
  TrialSnapshot get latestTrial {
    final api = store;
    if (api is! TrialReader) return const TrialSnapshot(PeriodState.notFetched);
    final last = (api as TrialReader).latestTrial;
    // Never reuse a pre-purchase eligibility decision as a current one.
    return active || !checked || pending || busy || offline
        ? last.withoutEligibility()
        : last;
  }

  bool get canInspectTrial =>
      store is TrialReader && _ready && !_disposed && _foreground && !busy;
  Future<TrialSnapshot> inspectTrial() async {
    if (!canInspectTrial) return const TrialSnapshot(PeriodState.notFetched);
    try {
      final facts = await (store as TrialReader).inspectTrial().timeout(
        const Duration(seconds: 8),
      );
      if (canInspectTrial) return facts;
    } catch (_) {}
    return const TrialSnapshot(PeriodState.failed);
  }

  final bool sales;
  final bool sandbox;
  final bool sampleAds;
  bool? _appleSandbox;
  bool get usesSandbox => _appleSandbox ?? sandbox;
  final Future<String?> Function()? appleEnvironment;
  final Future<int?> Function()? sandboxExpiration;
  final AccessHistory? history;
  final Future<int> Function()? uptime;
  final Future<String> Function()? account;
  final Future<bool> Function()? offlineProbe;
  String? _scope;
  DateTime? _savedAt;
  bool _loadedHistory = false;
  bool offline = false;

  Future<void> _checkScope() async {
    if (history == null) return;
    final id = await account!().timeout(const Duration(seconds: 5));
    final scope = accessScope(id, store!.apple, usesSandbox);
    if (_scope != null && _scope != scope) throw const AccountChanged();
    _scope = scope;
  }

  Future<bool> offlineAccess() async {
    if (!active || history == null || uptime == null) return false;
    try {
      final data = jsonDecode((await history!.load())!) as Map<String, dynamic>;
      await _checkScope();
      final elapsed = await uptime!() - (data['uptime'] as int);
      final now = _clock().toUtc();
      final wall = now.millisecondsSinceEpoch - (data['wall'] as int);
      final at = DateTime.parse(data['observed'] as String).toUtc();
      return !_disposed &&
          active &&
          data['scope'] == _scope &&
          data['paid'] == true &&
          at == _observed &&
          at == _savedAt &&
          !now.isBefore(at) &&
          now.isBefore(DateTime.parse(data['expires'] as String)) &&
          elapsed >= 0 &&
          wall >= 0 &&
          (elapsed - wall).abs() <= 5000 &&
          (data['wall'] as int) + elapsed < _limit!.millisecondsSinceEpoch;
    } catch (_) {
      return false;
    }
  }

  Future<void> _recover() async {
    if (history == null || _loadedHistory) return;
    _loadedHistory = true;
    try {
      final raw = await history!.load().timeout(const Duration(seconds: 3));
      if (raw == null || _disposed) return;
      final data = jsonDecode(raw) as Map<String, dynamic>;
      if (data['scope'] != _scope) return;
      final at = DateTime.parse(data['observed'] as String).toUtc();
      final now = _clock().toUtc();
      _savedAt = at;
      if (at.isAfter(now)) return;
      final elapsed = await uptime!() - (data['uptime'] as int);
      final wall = now.millisecondsSinceEpoch - (data['wall'] as int);
      if (elapsed < 0 || wall < 0 || (elapsed - wall).abs() > 5000) return;
      if (data['paid'] != true) return;
      final end = DateTime.parse(data['expires'] as String).toUtc();
      final ceiling = at.add(const Duration(hours: 72));
      final limit = end.isBefore(ceiling) ? end : ceiling;
      if (!now.isBefore(limit)) return;
      await _checkScope();
      if (_disposed) return;
      status = (
        observed: at,
        expires: end,
        renews: data['renews'] == true,
        trial: data['trial'] == true,
      );
      _observed = at;
      _limit = limit;
      _validFor = limit.difference(now);
      _elapsed
        ..reset()
        ..start();
      checked = false;
      _schedule();
      _notify();
    } on AccountChanged {
      rethrow;
    } catch (_) {
      // Unreadable local history never blocks a fresh store query.
    }
  }

  Future<void> _record(Access result) async {
    if (history == null) return;
    try {
      final ticks = await uptime!();
      final value = jsonEncode({
        'uptime': ticks,
        'wall': _clock().toUtc().millisecondsSinceEpoch,
        'scope': _scope,
        'paid': result.expires != null,
        'observed': result.observed.toIso8601String(),
        'expires': result.expires?.toIso8601String(),
        'renews': result.renews,
        'trial': result.trial,
      });
      await history!.replace(value);
      _savedAt = result.observed;
      if (!_disposed) _notify();
    } catch (_) {
      // A previous paid record must not outlive a confirmed revocation.
      try {
        await history!.replace(null);
      } catch (_) {}
    }
  }

  final Future<File> Function()? pendingFile;
  File? _marker;

  // The marker records only an unresolved checkout. It never grants access.
  Future<void> _readPending() async {
    if (pendingFile == null) return;
    final file = _marker ??= await pendingFile!();
    pending = await file.exists();
  }

  Future<void> _clearPending() async {
    final file = _marker;
    if (file != null && await file.exists()) await file.delete();
    pending = false;
  }

  final DateTime Function() _clock;
  bool get configured => store != null;
  CheckoutStage? _checkout;
  CheckoutStage? get checkout => _checkout;
  bool _working = false, _refreshing = false, _managing = false;
  bool checked = false, pending = false;
  bool get busy => _working || _managing;
  // A passive read does not own the store management sheet.
  bool get memberActionBusy => _managing || (_working && !_refreshing);
  DateTime? _eventDate;
  bool _ready = false, _disposed = false, _retry = false, _foreground = true;
  DateTime? _observed, _limit;
  final _elapsed = Stopwatch();
  Duration? _validFor;
  Timer? _timer;
  Access? status;
  Quote? quote;
  String? problem;
  bool get active =>
      _limit != null &&
      !_clock().toUtc().isBefore(
        _observed!.subtract(const Duration(minutes: 1)),
      ) &&
      _clock().toUtc().isBefore(_limit!) &&
      _elapsed.elapsed < _validFor!;
  bool get canBuy =>
      sales &&
      checked &&
      !busy &&
      !pending &&
      !active &&
      quote != null &&
      _foreground;
  // Do not overwrite a subscriber's choice while entitlement is unknown.
  bool get canPersistFallback =>
      !configured ||
      (checked && !pending && !active && status?.expires == null);
  bool _restoredFree = false;
  bool get canResolvePending =>
      _restoredFree &&
      pending &&
      !busy &&
      checked &&
      status?.expires == null &&
      !active &&
      _foreground &&
      !_disposed &&
      problem == null;
  Future<void> confirmDeclined() async {
    if (!canResolvePending) return;
    _working = true;
    _notify();
    try {
      await _clearPending();
    } catch (_) {
      problem = '承認待ちを解除できません\n購入を復元して再確認してください';
    } finally {
      _working = false;
      _notify();
      if (_retry && _foreground && !_disposed) {
        _retry = false;
        unawaited(refresh());
      }
    }
  }

  // Missing store credentials must never authorize production ad traffic.
  bool get freeForAds =>
      !_disposed &&
      !busy &&
      !pending &&
      !active &&
      !_retry &&
      _eventDate == null &&
      (configured
          ? _ready &&
                checked &&
                status != null &&
                status!.expires == null &&
                !offline
          : sampleAds && !kReleaseMode);
  // Only an already verified free session can quarantine an interstitial.
  // A pending order, failed query or paid result invalidates it immediately.
  bool get verifyingFree =>
      busy &&
      checked &&
      !pending &&
      !active &&
      status != null &&
      status!.expires == null &&
      !offline;
  bool get suppressAds => !freeForAds;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  void _expire() {
    _timer?.cancel();
    _limit = null;
    _elapsed.stop();
    checked = false;
    _notify();
    if (_foreground) unawaited(refresh());
  }

  void _event(rc.CustomerInfo info) {
    // Never trust the callback alone. Recheck identity and fetch a signed response.
    final date = DateTime.tryParse(info.requestDate);
    if (_disposed ||
        !_foreground ||
        date == null ||
        (_observed != null && !date.isAfter(_observed!))) {
      return;
    }
    if (busy) {
      if (_eventDate == null || date.isAfter(_eventDate!)) _eventDate = date;
      return;
    }
    unawaited(refresh());
  }

  Timer? _verificationRetry;
  int _failures = 0;
  void _scheduleVerification() {
    if (_disposed ||
        !_foreground ||
        checked ||
        pending ||
        !configured ||
        _verificationRetry != null) {
      return;
    }
    final seconds = (30 << _failures.clamp(0, 4)).clamp(30, 300);
    _failures++;
    _verificationRetry = Timer(Duration(seconds: seconds), () {
      _verificationRetry = null;
      if (!_disposed && _foreground && !checked && !busy && !pending) {
        unawaited(refresh());
      }
    });
  }

  void foreground(bool value) {
    _verificationRetry?.cancel();
    _verificationRetry = null;
    _foreground = value;
    if (value && _checkout == CheckoutStage.store) {
      // Returning from a system sheet says nothing about entitlement.
      _checkout = CheckoutStage.verifying;
      _notify();
    }
    if (!value) {
      _timer?.cancel();
      return;
    }
    if (_limit != null && !active) {
      _expire();
      return;
    }
    if (busy) {
      _retry = true;
    } else {
      unawaited(refresh());
    }
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    if (_foreground && active) {
      final wall = _limit!.difference(_clock().toUtc());
      final elapsed = _validFor! - _elapsed.elapsed;
      _timer = Timer(wall < elapsed ? wall : elapsed, _expire);
    }
  }

  Future<bool> _apply(rc.CustomerInfo info, DateTime start) async {
    final since = _observed != null && _observed!.isAfter(start)
        ? _observed!
        : start;
    // Inactive receipts from a prior installation cannot unlock anything.
    // They must not prevent a new purchase after switching distribution.
    final previous = info.entitlements.all['premium'];
    var result = verifyAccess(
      info,
      apple: store!.apple,
      now: _clock().toUtc(),
      since: since,
      sandbox:
          appleEnvironment != null && previous != null && !previous.isActive
          ? previous.isSandbox
          : usesSandbox,
    );
    if (_disposed || result == null) return false;
    if (usesSandbox && appleEnvironment != null && result.expires != null) {
      final ms = await sandboxExpiration?.call().timeout(
        const Duration(seconds: 10),
      );
      if (_disposed || ms == null) return false;
      final end = DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true);
      if (!end.isAfter(_clock().toUtc())) return false;
      if (end.isBefore(result.expires!)) {
        result = (
          observed: result.observed,
          expires: end,
          renews: result.renews,
          trial: result.trial,
        );
      }
    }
    await _checkScope();
    if (_disposed) return false;
    if (_savedAt != null && result.observed.isBefore(_savedAt!)) return false;
    // A cached reply on relaunch is not a fresh free/paid decision.
    if (_savedAt == result.observed && result.expires != null) {
      return false;
    }
    if (!checked && _savedAt == result.observed && !active) return false;
    offline = false;
    status = result;
    _observed = result.observed;
    checked = true;
    _failures = 0;
    _limit = result.expires;
    if (_limit != null) {
      // Revalidate long-lived access after 72h. A shorter store expiry always wins.
      final ceiling = result.observed.add(const Duration(hours: 72));
      if (_limit!.isAfter(ceiling)) _limit = ceiling;
      final now = _clock().toUtc();
      _validFor = _limit!.difference(
        now.isAfter(result.observed) ? now : result.observed,
      );
      _elapsed
        ..reset()
        ..start();
    }
    _schedule();
    _notify();
    await _record(result);
    return !_disposed;
  }

  Future<void> _queryFailed() async {
    checked = false;
    offline = false;
    _notify();
    try {
      offline =
          await offlineProbe?.call().timeout(const Duration(seconds: 5)) ??
          false;
    } catch (_) {}
    problem = offline ? 'オフラインです\n接続後に再確認してください' : '通信環境とストアの状態を確認し\n再確認してください';
  }

  Future<void> refresh() async {
    await _run(PlanAction.refresh);
  }

  Future<String?> buy({Quote? displayed, bool Function()? stillVisible}) {
    // A refresh can finish between the last rendered frame and the tap,
    // or while the system banner or confirmation dialog is closing.
    if (displayed != null &&
        (quote == null || !_sameTerms(displayed, quote!))) {
      return Future.value('購入条件をもう一度ご確認ください');
    }
    return _run(PlanAction.buy, stillVisible: stillVisible);
  }

  Future<String?> restore() => _run(PlanAction.restore);
  Future<bool> manage() async {
    if (_disposed ||
        !configured ||
        !active ||
        memberActionBusy ||
        !_foreground) {
      return false;
    }
    _managing = true;
    _notify();
    try {
      return await store!.manage();
    } catch (_) {
      return false;
    } finally {
      _managing = false;
      _notify();
      if (_retry && !busy && !_disposed && _foreground) {
        _retry = false;
        unawaited(refresh());
      }
    }
  }

  Future<String?> _run(
    PlanAction action, {
    bool Function()? stillVisible,
  }) async {
    final api = store;
    if (_disposed ||
        api == null ||
        busy ||
        !_foreground ||
        (action == PlanAction.buy && !canBuy)) {
      return null;
    }
    _verificationRetry?.cancel();
    _verificationRetry = null;
    _working = true;
    _refreshing = action == PlanAction.refresh;
    problem = null;
    _restoredFree = false;
    if (action == PlanAction.buy) _checkout = CheckoutStage.preparing;
    final prior = quote;
    final start = _clock().toUtc().subtract(const Duration(minutes: 2));
    _notify();
    try {
      if (!_ready) {
        if (appleEnvironment != null) {
          if (!api.apple) throw const FormatException();
          final environment = await appleEnvironment!().timeout(
            const Duration(seconds: 12),
          );
          if (environment != 'sandbox' && environment != 'production') {
            throw const FormatException();
          }
          _appleSandbox = environment == 'sandbox';
        }
        await _readPending();
        await api.connect(_event).timeout(const Duration(seconds: 20));
        _ready = true;
      }
      if (_disposed) return null;
      await _checkScope();
      await _recover();
      if (_disposed) return null;
      if (action == PlanAction.restore) {
        if (!_foreground) return null;
        // Bound the SDK call itself so a late result cannot enter _apply
        // after this action has released the UI or a retry has started.
        final rc.CustomerInfo result;
        try {
          result = await api.restore().timeout(const Duration(minutes: 1));
        } on TimeoutException {
          if (_disposed) return null;
          // This is not a free receipt or a rejection of a pending order.
          checked = false;
          problem = '購入の復元を確認できませんでした\nもう一度お試しください';
          _scheduleVerification();
          return problem;
        }
        if (!await _apply(result, start)) throw const FormatException();
        if (active && pending) await _clearPending();
        _restoredFree = pending && status?.expires == null;
        return active ? '購入を復元しました' : '有効な購入が見つかりませんでした';
      }
      final info = await api.read().timeout(const Duration(seconds: 15));
      if (_disposed) return null;
      if (!await _apply(info, start)) throw const FormatException();
      if (active) {
        if (pending) await _clearPending();
        quote = null;
        return action == PlanAction.buy ? 'すでに加入しています' : null;
      }
      // A product outage must not invalidate the verified entitlement above.
      quote = null;
      try {
        quote = await api.quote().timeout(const Duration(seconds: 8));
      } on AccountChanged {
        rethrow;
      } catch (_) {
        if (api is TrialReader) (api as TrialReader).clearTrial(failed: true);
        problem = '購入条件を取得できません\n再試行してください';
        return problem;
      }
      if (quote == null) {
        problem = '月額プランを確認できません';
        return problem;
      }
      if (action != PlanAction.buy) return null;
      if (!_foreground ||
          stillVisible?.call() == false ||
          _disposed ||
          _retry ||
          (_eventDate?.isAfter(_observed!) ?? false) ||
          !checked ||
          active ||
          !_sameTerms(prior, quote!)) {
        return '購入条件をもう一度ご確認ください';
      }
      // Write before opening the store so an interrupted checkout survives relaunch.
      final file = _marker;
      if (file != null) {
        await file.create(exclusive: true);
        pending = true;
        _notify();
        if (_disposed ||
            !_foreground ||
            _retry ||
            stillVisible?.call() == false ||
            (_eventDate?.isAfter(_observed!) ?? false)) {
          await _clearPending();
          return '購入条件をもう一度ご確認ください';
        }
      }
      _checkout = CheckoutStage.store;
      _notify();
      // A missing native callback is an unresolved order. Keep the marker
      // and require reconciliation instead of allowing a second purchase.
      final rc.CustomerInfo purchase;
      try {
        purchase = await api
            .purchase(quote!)
            .timeout(const Duration(minutes: 2));
      } on TimeoutException {
        pending = true;
        return '購入結果を確認できません\n購入を復元してご確認ください';
      }
      _checkout = CheckoutStage.verifying;
      _notify();
      if (!await _apply(purchase, start) || !active) {
        pending = true;
        return '購入の反映を確認中です\n再購入せず\n購入を復元してください';
      }
      await _clearPending();
      return 'プレミアムへようこそ';
    } on AccountChanged {
      _timer?.cancel();
      _limit = null;
      status = null;
      checked = false;
      quote = null;
      if (api is TrialReader) (api as TrialReader).clearTrial();
      problem = 'アカウントが変わりました\nアプリを開き直してください';
    } on PlatformException catch (error) {
      final code = rc.PurchasesErrorHelper.getErrorCode(error);
      if (code == rc.PurchasesErrorCode.purchaseCancelledError) {
        if (action == PlanAction.buy && pending) {
          try {
            await _clearPending();
          } catch (_) {
            return '購入状況を再確認するため購入を復元してください';
          }
        }
        return '購入をキャンセルしました';
      }
      if (code == rc.PurchasesErrorCode.paymentPendingError) {
        pending = true;
        return 'お支払いの承認待ちです';
      }
      checked = false;
      await _queryFailed();
      _scheduleVerification();
    } catch (_) {
      checked = false;
      await _queryFailed();
      _scheduleVerification();
    } finally {
      _checkout = null;
      _refreshing = false;
      _working = false;
      final event = _eventDate;
      _eventDate = null;
      if (event != null && _observed != null && event.isAfter(_observed!)) {
        _retry = true;
      }
      _notify();
      if (_retry && !busy && !_disposed && _foreground) {
        _retry = false;
        unawaited(refresh());
      }
    }
    return problem;
  }

  @override
  void dispose() {
    _disposed = true;
    _verificationRetry?.cancel();
    _timer?.cancel();
    store?.close();
    super.dispose();
  }
}

// Release test checkout requires the dedicated owner build and matching store.
// Play cannot certify the tester account before opening its payment sheet.
bool checkoutEnabled({
  required bool release,
  required bool sandbox,
  required bool production,
  required bool apple,
  required bool playTester,
  required bool obsolete,
  bool ownerTest = false,
}) {
  if (obsolete || production == sandbox) return false;
  if (ownerTest) return sandbox && !production && apple != playTester;
  if (release) return production;
  return sandbox && (apple || playTester);
}

Subscription get subscription => _currentSubscription;

@visibleForTesting
void useSubscriptionForTest(Subscription value) {
  assert(() {
    _currentSubscription = value;
    return true;
  }());
}

const _appleLinks = MethodChannel('com.daitaina.oshaberi/links');
final _appleDistribution =
    Platform.isIOS &&
    kReleaseMode &&
    productionRequested &&
    !sandboxRequested &&
    !storeTestRequested;
Subscription _currentSubscription = Subscription(
  RevenueCatStore.configured(),
  sampleAds: !kReleaseMode,
  history: const DeviceAccessHistory(),
  offlineProbe: noNetworkInterface,
  uptime: DeviceAccessHistory.uptime,
  account: () => rc.Purchases.appUserID,
  pendingFile: () async {
    final root = await getApplicationSupportDirectory();
    final channel = subscription.usesSandbox ? 'sandbox' : 'production';
    return File('${root.path}/oshaberi-$channel.pending-order');
  },
  sandbox: sandboxBuild,
  appleEnvironment: _appleDistribution
      ? () => _appleLinks.invokeMethod<String>('diaryStoreEnvironment')
      : null,
  sandboxExpiration: _appleDistribution
      ? () => _appleLinks.invokeMethod<int>('diarySandboxEntitlement')
      : null,
  sales:
      (Platform.isIOS || Platform.isAndroid) &&
      checkoutEnabled(
        release: kReleaseMode,
        sandbox: sandboxRequested,
        production: productionRequested,
        apple: Platform.isIOS,
        playTester: playTesterConfirmed,
        obsolete: obsoleteConfiguration,
        ownerTest: storeTestRequested,
      ),
);
