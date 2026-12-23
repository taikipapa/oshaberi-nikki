import 'diagnostics.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show kReleaseMode;

import 'package:material_ui/material_ui.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../data/diary_store.dart';
import '../domain/models.dart';
import 'ad_units.dart';
import 'banner_guard.dart';
import 'character_access.dart';
import 'subscription.dart';

part 'ad_stock.dart';

abstract interface class AdsGateway {
  Future<bool> reward({bool Function()? canPresent});
  Future<void> preloadInterstitial();
  Future<void> beforeResult({
    bool Function()? canPresent,
    void Function()? onCovered,
  });
  void dispose();
}

abstract interface class EarnedRewardDetails {
  DateTime? get rewardEarnedAtUtc;
  String? get rewardGrantId;
}

/// Release uses this app's existing AdMob units; other builds use samples.
class DiaryAds implements AdsGateway, EarnedRewardDetails {
  DiaryAds(this.store, {bool? ios, this.clock = DateTime.now})
    : ios = ios ?? Platform.isIOS;
  final DateTime Function() clock;
  final bool ios;
  final guard = BannerGuard();
  static const tracking = MethodChannel('com.daitaina.oshaberi/tracking');
  bool get _active =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed ||
      (!ios && WidgetsBinding.instance.lifecycleState == null);
  final _trackingAllowed = ValueNotifier<bool>(false);
  bool get _allowed =>
      _active && !_disposed && !premium && (!ios || _trackingAllowed.value);
  String? _trackingStatus;
  final _pendingLoads = <void Function()>{};
  bool _managed = false;
  bool get _eligible => !_disposed && _active && !premium;
  bool get _running => _managed && _eligible;
  final _history = AdHistory();
  Signal _att = Signal.unknown;
  Signal? _lastGate;
  Signal? _bannerStop;
  static Signal get _gate {
    final sub = subscription;
    if (sub.pending) return Signal.pending;
    if (sub.active) return Signal.active;
    if (sub.busy) return Signal.verify;
    if (sub.freeForAds) return sub.configured ? Signal.free : Signal.sample;
    if (!sub.configured) return Signal.unavailable;
    if (sub.offline) return Signal.offline;
    return Signal.unknown;
  }

  void _recordGate() {
    final gate = _gate;
    if (gate != _lastGate) _log(Area.subscription, gate);
    _lastGate = gate;
  }

  void _bannerVisibility(Signal? reason) {
    if (reason != null && reason != _bannerStop) _log(Area.banner, reason);
    _bannerStop = reason;
  }

  Signal get _blocked {
    if (!_active) return Signal.background;
    if (premium) return _gate;
    if (ios && !_trackingAllowed.value) return Signal.changed;
    if (guard.value || guard.keyboard) return Signal.obscured;
    return Signal.notVisible;
  }

  Signal _bannerInventory = Signal.noInventory;
  void _attResult(String? status) {
    _att = switch (status) {
      'authorized' => Signal.authorized,
      'denied' => Signal.denied,
      'restricted' => Signal.restricted,
      'notDetermined' => Signal.undetermined,
      'unavailable' => Signal.unavailable,
      _ => Signal.unknown,
    };
    _log(Area.tracking, _att);
  }

  static DiagnosticReport reportFor(DiaryAds? ads) {
    return DiagnosticReport(
      ads?._history.snapshot() ?? const [],
      (
        att: ads == null
            ? Signal.unknown
            : ads.ios
            ? ads._att
            : Signal.notApplicable,
        sdk: ads == null
            ? Signal.unknown
            : ads._initialized
            ? Signal.ready
            : ads._sdk != null
            ? Signal.loading
            : Signal.unavailable,
        banner: ads?._bannerInventory ?? Signal.unknown,
        interstitial: ads?._inter.inventory ?? Signal.unknown,
        rewarded: ads?._reward.inventory ?? Signal.unknown,
        subscription: _gate,
      ),
      trial: subscription.latestTrial,
      checkTrial: subscription.canInspectTrial
          ? subscription.inspectTrial
          : null,
    );
  }

  void _log(Area area, Signal signal, {int? retrySeconds}) {
    if (!_disposed) _history.add(area, signal, retrySeconds: retrySeconds);
  }

  void _error(Area format, AdError e, {bool showing = false}) {
    if (_disposed) return;
    final domain = switch (e.domain) {
      'com.google.admob' => 'iOS',
      'com.google.android.gms.ads' => 'Android',
      _ => 'その他',
    };
    final fault = switch ((domain, e.code)) {
      ('Android', 0) => Fault.internal,
      ('Android', 1) || ('iOS', 0) => Fault.invalidRequest,
      ('Android', 2) || ('iOS', 2) => Fault.network,
      ('Android', 3) || ('iOS', 1) => Fault.noFill,
      _ => Fault.unknown,
    };
    _history.add(
      format,
      showing ? Signal.showFailed : Signal.sdkError,
      nativeCode: e.code,
      fault: showing ? Fault.presentation : fault,
    );
  }

  late final _inter = _Stock<InterstitialAd>(
    this,
    Area.interstitial,
    (loaded, failed) => InterstitialAd.load(
      adUnitId: interstitialId,
      request: request,
      adLoadCallback: InterstitialAdLoadCallback(
        onAdLoaded: loaded,
        onAdFailedToLoad: failed,
      ),
    ),
  );
  late final _reward = _Stock<RewardedAd>(
    this,
    Area.rewarded,
    (loaded, failed) => RewardedAd.load(
      adUnitId: rewardId,
      request: request,
      rewardedAdLoadCallback: RewardedAdLoadCallback(
        onAdLoaded: loaded,
        onAdFailedToLoad: failed,
      ),
    ),
  );
  void _discardStock() {
    _inter.discard();
    _reward.discard();
  }

  void _retireLoads() {
    _inter.stop();
    _reward.stop();
    for (final cancel in _pendingLoads.toList()) {
      cancel();
    }
  }

  void start() {
    _managed = true;
    _recordGate();
    if (!_eligible) {
      _log(Area.sdk, _blocked);
      return;
    }
    if (ios && !_allowed) {
      unawaited(
        initialize().then((ready) {
          if (ready) _refill();
        }),
      );
    }
    _refill();
  }

  void _refill() {
    if (!_running || _presenting) return;
    unawaited(_inter.prepare());
    unawaited(_reward.prepare());
  }

  Future<bool> _ready() async {
    if (!(_allowed && _initialized) && !await initialize()) return false;
    return _validatePrivacy();
  }

  Future<bool> _validatePrivacy() async {
    if (!_allowed) return false;
    if (!ios || !Platform.isIOS) return true;
    final epoch = _foregroundEpoch, entitlement = _entitlementEpoch;
    String? status;
    try {
      status = await tracking
          .invokeMethod<String>('validate')
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
    if (!_allowed ||
        epoch != _foregroundEpoch ||
        entitlement != _entitlementEpoch) {
      return false;
    }
    _attResult(status);
    if (status == _trackingStatus) return true;
    _log(Area.tracking, Signal.changed);
    _blockTracking();
    return false;
  }

  Future<bool> _nativeConfiguration() async {
    if (!Platform.isIOS && !Platform.isAndroid) return true;
    const channel = MethodChannel('com.daitaina.oshaberi/links');
    try {
      final id = await channel
          .invokeMethod<String>('adConfiguration')
          .timeout(const Duration(seconds: 3));
      return id == AdUnits.appId(ios: ios, release: kReleaseMode);
    } catch (_) {
      return false;
    }
  }

  Timer? _trackingRetry;
  void _blockTracking() {
    if (_running && _trackingRetry == null) {
      _log(Area.tracking, Signal.retry, retrySeconds: 30);
      _trackingRetry = Timer(const Duration(seconds: 30), () {
        _trackingRetry = null;
        if (_running && !_allowed) start();
      });
    }
    _trackingAllowed.value = false;
    _trackingStatus = null;
    _discardStock();
  }

  int _foregroundEpoch = 0;
  void suspendAds() {
    _log(Area.sdk, Signal.background);
    _trackingRetry?.cancel();
    _trackingRetry = null;
    _foregroundEpoch++;
    _reward.discard();
    // Quarantine ready interstitial stock. Reuse requires an unchanged ATT answer on resume.
    _trackingAllowed.value = false;
    _initializing = null;
    _retireLoads();
  }

  bool get _due {
    final day = dateKey(clock().toLocal());
    return _shownDate != day && store.state.lastInterstitialDate != day;
  }

  // Bound the entire bridge call, including a missing native method response.
  // Only this request owns its result. A timeout never revives a late ad.
  Future<T?> _loadFullScreen<T extends Ad>(
    Area name,
    Future<void> Function(void Function(T), void Function(LoadAdError))
    requestAd,
  ) async {
    final result = Completer<T?>();
    T? accepted;
    void cancel() {
      if (!result.isCompleted) result.complete(null);
    }

    void loaded(T ad) {
      if (result.isCompleted) {
        if (!identical(ad, accepted)) unawaited(ad.dispose());
        return;
      }
      accepted = ad;
      result.complete(ad);
    }

    _pendingLoads.add(cancel);
    final timer = Timer(const Duration(seconds: 30), () {
      _log(name, Signal.timeout);
      cancel();
    });
    try {
      unawaited(
        Future<void>.sync(
          () => requestAd(loaded, (e) {
            if (!result.isCompleted) _error(name, e);
            cancel();
          }),
        ).catchError((Object _) {
          if (!result.isCompleted) _log(name, Signal.failed);
          cancel();
        }),
      );
      return await result.future;
    } finally {
      timer.cancel();
      _pendingLoads.remove(cancel);
    }
  }

  // Never display over a native sheet/previous ad left open after a watchdog.
  Future<bool> _canShowNative(Duration budget) async {
    if (!_allowed || budget <= Duration.zero) return false;
    if (!ios) return true;
    final foreground = _foregroundEpoch;
    final epoch = _entitlementEpoch;
    try {
      final status = await tracking
          .invokeMethod<String>('presentationStatus')
          .timeout(budget);
      if (_disposed ||
          foreground != _foregroundEpoch ||
          epoch != _entitlementEpoch ||
          !_allowed) {
        return false;
      }
      if (status == 'busy') {
        _log(Area.sdk, Signal.busy);
        return false;
      }
      _attResult(status);
      if (status != _trackingStatus) {
        _log(Area.tracking, Signal.changed);
        _blockTracking();
        return false;
      }
      return true;
    } catch (_) {
      _log(Area.sdk, Signal.failed);
      return false;
    }
  }

  final DiaryStore store;
  bool get premium => subscription.suppressAds;
  RewardPeriod? rewardPeriod;
  @override
  DateTime? get rewardEarnedAtUtc => rewardPeriod?.start;
  @override
  String? rewardGrantId;
  int _rewardSerial = 0;
  int _rewardSession = 0;
  int _entitlementEpoch = 0;
  int get entitlementEpoch => _entitlementEpoch;
  void entitlementChanged() {
    _recordGate();
    _entitlementEpoch++;
    _retireLoads();
    _initializing = null;
    if (premium) {
      _reward.discard();
      if (!subscription.verifyingFree) _inter.discard();
      _trackingAllowed.value = false;
    }
    if (_managed) start();
  }

  static String get bannerId => AdUnits.current.banner;
  static String get rewardId => AdUnits.current.reward;
  static String get interstitialId => AdUnits.current.interstitial;
  static const request = AdRequest(
    nonPersonalizedAds: true,
    httpTimeoutMillis: 10000,
  );
  Future<bool>? _initializing;
  bool _initialized = false;
  final _presentation = ValueNotifier<bool>(false);
  bool _claimingReward = false;
  bool get _presenting => _claimingReward || _presentation.value;
  set _presenting(bool value) => _presentation.value = value;
  // The reward may already be saved while the full-screen ad is still open.
  final _sinceAd = Stopwatch();
  bool get reviewBlocked =>
      _presenting ||
      (_sinceAd.isRunning && _sinceAd.elapsed < const Duration(minutes: 1));
  bool get presentingFullScreen => _presenting;
  bool _disposed = false;
  String? _shownDate;
  Timer? _sdkCooldown;
  Future<void>? _sdk;
  Future<void> _ensureSdk() async {
    if (_initialized) return;
    final pending = _sdk;
    if (pending != null) return pending;
    _log(Area.sdk, Signal.start);
    final future = () async {
      await MobileAds.instance
          .updateRequestConfiguration(
            RequestConfiguration(maxAdContentRating: MaxAdContentRating.g),
          )
          .timeout(const Duration(seconds: 5));
      if (!_allowed) return;
      if (ios) {
        await MobileAds.instance.disableMediationInitialization().timeout(
          const Duration(seconds: 5),
        );
        if (!_allowed) return;
      }
      await MobileAds.instance.initialize().timeout(
        const Duration(seconds: 35),
      );
      _initialized = true;
      _log(Area.sdk, Signal.ready);
    }();
    _sdk = future;
    try {
      await future;
    } finally {
      if (identical(_sdk, future)) _sdk = null;
    }
  }

  Future<bool> initialize() async {
    if (_disposed || premium || _sdkCooldown != null) return false;
    if (!_active) return false;
    if (_initialized && !ios) return true;
    final current = _initializing;
    if (current != null) return current;
    final epoch = _entitlementEpoch;
    final foreground = _foregroundEpoch;
    final future = () async {
      try {
        if (ios) _trackingAllowed.value = false;
        if (!await _nativeConfiguration()) {
          _log(Area.sdk, Signal.invalid);
          return false;
        }
        if (!_eligible ||
            foreground != _foregroundEpoch ||
            epoch != _entitlementEpoch) {
          return false;
        }
        if (ios) {
          final answer = await tracking
              .invokeMethod<String>('resolve')
              .timeout(const Duration(minutes: 2));
          if (foreground != _foregroundEpoch ||
              _disposed ||
              epoch != _entitlementEpoch) {
            return false;
          }
          _attResult(answer);
          if (answer != 'authorized' && answer != 'denied') {
            _blockTracking();
            return false;
          }
          if (!_active ||
              foreground != _foregroundEpoch ||
              _disposed ||
              premium ||
              epoch != _entitlementEpoch) {
            return false;
          }
          if (_trackingStatus != answer) _discardStock();
          _trackingRetry?.cancel();
          _trackingRetry = null;
          _trackingStatus = answer;
          _trackingAllowed.value = true;
          if (_initialized) return true;
        }
        await _ensureSdk();
        if (!_initialized) return false;
        return _allowed &&
            foreground == _foregroundEpoch &&
            epoch == _entitlementEpoch;
      } catch (error) {
        if (_running &&
            foreground == _foregroundEpoch &&
            epoch == _entitlementEpoch) {
          _log(Area.sdk, Signal.retry, retrySeconds: 30);
          _sdkCooldown = Timer(const Duration(seconds: 30), () {
            _sdkCooldown = null;
          });
        }
        _log(
          ios && !_trackingAllowed.value ? Area.tracking : Area.sdk,
          error is TimeoutException ? Signal.timeout : Signal.failed,
        );
        return false;
      }
    }();
    _initializing = future;
    try {
      return await future;
    } finally {
      if (identical(_initializing, future)) _initializing = null;
    }
  }

  @override
  Future<bool> reward({bool Function()? canPresent}) async {
    final epoch = _entitlementEpoch, foreground = _foregroundEpoch;
    if (!_eligible || _presenting || canPresent?.call() == false) {
      _log(Area.rewarded, _presenting ? Signal.busy : _blocked);
      return false;
    }
    // An explicit tap may only spend stock already prepared for this visit.
    // An in-flight preload has no right to present when it eventually finishes.
    if (_managed && !_reward.fresh) {
      _log(Area.rewarded, Signal.noInventory);
      unawaited(_reward.prepare());
      return false;
    }
    _claimingReward = true;
    _presenting = true;
    if (!await guard.readyForAd() ||
        !_eligible ||
        epoch != _entitlementEpoch ||
        foreground != _foregroundEpoch ||
        guard.value ||
        guard.keyboard ||
        canPresent?.call() == false) {
      _log(Area.rewarded, _blocked);
      _claimingReward = false;
      _presenting = false;
      _refill();
      return false;
    }
    final rewardSession = ++_rewardSession;
    rewardPeriod = null;
    rewardGrantId = null;
    await _reward.prepare(recheckTracking: ios);
    final ad =
        _reward.fresh &&
            epoch == _entitlementEpoch &&
            foreground == _foregroundEpoch
        ? _reward.take()
        : null;
    if (ad == null ||
        !_allowed ||
        foreground != _foregroundEpoch ||
        epoch != _entitlementEpoch ||
        !await _canShowNative(const Duration(milliseconds: 1500)) ||
        !_allowed ||
        foreground != _foregroundEpoch ||
        epoch != _entitlementEpoch ||
        guard.value ||
        guard.keyboard ||
        canPresent?.call() == false) {
      _log(Area.rewarded, ad == null ? Signal.noInventory : _blocked);
      ad?.dispose();
      _presenting = false;
      _claimingReward = false;
      _refill();
      return false;
    }
    _claimingReward = false;
    _presenting = true;
    _log(Area.rewarded, Signal.display);
    final complete = Completer<bool>();
    // Persist an earned reward immediately. Presentation ownership lasts
    // until dismissal, failure or the watchdog, independently of that receipt.
    var closed = false;
    Timer? watchdog;
    void close() {
      if (closed) return;
      closed = true;
      watchdog?.cancel();
      ad.dispose();
      _sinceAd
        ..reset()
        ..start();
      if (rewardSession == _rewardSession) {
        _presenting = false;
        _refill();
      }
      if (!complete.isCompleted) complete.complete(false);
    }

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) => _log(Area.rewarded, Signal.shown),
      onAdDismissedFullScreenContent: (_) {
        _log(Area.rewarded, Signal.close);
        close();
      },
      onAdFailedToShowFullScreenContent: (_, e) {
        if (closed) return;
        _error(Area.rewarded, e, showing: true);
        _reward.failed();
        close();
      },
    );
    watchdog = Timer(const Duration(minutes: 5), () {
      _log(Area.rewarded, Signal.timeout);
      close();
    });
    try {
      unawaited(
        ad
            .show(
              onUserEarnedReward: (_, _) {
                if (closed ||
                    complete.isCompleted ||
                    _disposed ||
                    rewardSession != _rewardSession) {
                  return;
                }
                final at = DateTime.now().toUtc();
                _log(Area.rewarded, Signal.earned);
                rewardPeriod = RewardPeriod.earned(at);
                rewardGrantId =
                    'reward-${at.microsecondsSinceEpoch}-${++_rewardSerial}';
                complete.complete(true);
              },
            )
            .catchError((Object _) {
              if (!closed) {
                _log(Area.rewarded, Signal.showFailed);
                _reward.failed();
                close();
              }
            }),
      );
    } catch (_) {
      if (!closed) {
        _log(Area.rewarded, Signal.showFailed);
        _reward.failed();
        close();
      }
    }
    return complete.future;
  }

  @override
  Future<void> preloadInterstitial() => _inter.prepare();

  @override
  Future<void> beforeResult({
    bool Function()? canPresent,
    void Function()? onCovered,
  }) async {
    final foreground = _foregroundEpoch, epoch = _entitlementEpoch;
    var capped = false;
    bool ownsSave() {
      if (_disposed ||
          !_active ||
          premium ||
          _presenting ||
          foreground != _foregroundEpoch ||
          epoch != _entitlementEpoch) {
        return false;
      }
      capped = !_due;
      return !capped && (canPresent?.call() ?? true);
    }

    void stopped() {
      _log(
        Area.interstitial,
        capped
            ? Signal.dailyLimit
            : _presenting
            ? Signal.busy
            : _blocked,
      );
    }

    if (!ownsSave() || (ios && _inter._ad != null && !_allowed)) {
      stopped();
      return;
    }
    if (_managed && !_inter.fresh) {
      _log(Area.interstitial, Signal.noInventory);
      unawaited(preloadInterstitial());
      return;
    }
    const budget = Duration(milliseconds: 1500);
    final elapsed = Stopwatch()..start();
    try {
      await preloadInterstitial().timeout(budget);
    } catch (e) {
      _log(
        Area.interstitial,
        e is TimeoutException ? Signal.timeout : Signal.failed,
      );
      return;
    }
    final ad = _inter._ad;
    if (ad == null ||
        !_allowed ||
        !ownsSave() ||
        !_inter.fresh ||
        !await _canShowNative(budget - elapsed.elapsed) ||
        !_allowed ||
        !ownsSave() ||
        !_inter.fresh ||
        !identical(ad, _inter._ad)) {
      stopped();
      return;
    }
    _presenting = true;
    final bool clear;
    try {
      clear = await guard.readyForAd();
    } finally {
      _presenting = false;
    }
    if (!clear ||
        !_allowed ||
        !ownsSave() ||
        !_inter.fresh ||
        !identical(ad, _inter._ad)) {
      stopped();
      return;
    }
    _inter.take();
    _log(Area.interstitial, Signal.display);
    _presenting = true;
    final complete = Completer<void>();
    Timer? fadeGuard;
    void close() {
      if (complete.isCompleted) return;
      fadeGuard?.cancel();
      complete.complete();
      _sinceAd
        ..reset()
        ..start();
      _presenting = false;
      unawaited(ad.dispose());
      _refill();
    }

    var confirmed = false;
    void shown() {
      if (complete.isCompleted || confirmed) return;
      confirmed = true;
      final date = dateKey(clock().toLocal());
      _log(Area.interstitial, Signal.shown);
      _shownDate = date;
      unawaited(store.markInterstitial(date).catchError((_) => store.state));
    }

    // iOS maps "showed" to willPresent, before the transition covers Flutter.
    // Keep billing/daily accounting independent from the visual hand-off.
    var covered = false;
    void cover() {
      if (covered || complete.isCompleted) return;
      covered = true;
      onCovered?.call();
    }

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) {
        shown();
        if (!ios) cover();
      },
      onAdImpression: (_) {
        shown();
        // iOS Test Ads report impressions while the entrance is translucent.
        // Only defer the backing layer swap. An early dismissal bypasses this.
        if (ios && !complete.isCompleted && !covered) {
          fadeGuard ??= Timer(const Duration(milliseconds: 500), cover);
        } else {
          cover();
        }
      },
      onAdWillDismissFullScreenContent: (_) => cover(),
      onAdDismissedFullScreenContent: (_) {
        shown();
        _log(Area.interstitial, Signal.close);
        close();
      },
      onAdFailedToShowFullScreenContent: (_, e) {
        if (complete.isCompleted) return;
        _error(Area.interstitial, e, showing: true);
        _inter.failed();
        close();
      },
    );
    try {
      unawaited(
        Future<void>.sync(ad.show).catchError((Object _) {
          if (!complete.isCompleted) {
            _log(Area.interstitial, Signal.showFailed);
            _inter.failed();
            close();
          }
        }),
      );
      await complete.future.timeout(
        const Duration(minutes: 2),
        onTimeout: () async {
          _log(Area.interstitial, Signal.timeout);
          if (!confirmed) {
            close();
            return;
          }
          // A missing dismissal must not strand the saved diary. Keep ownership
          // while a native screen is up, with the same hard cap as rewarded.
          Future<void> checkPresentation() async {
            if (complete.isCompleted || !_active || _disposed) return;
            if (ios) {
              try {
                final status = await tracking
                    .invokeMethod<String>('presentationStatus')
                    .timeout(const Duration(seconds: 2));
                if (status != 'authorized' && status != 'denied') return;
              } catch (_) {
                return;
              }
            }
            if (_active && !_disposed) close();
          }

          final retry = Timer.periodic(const Duration(seconds: 5), (_) {
            unawaited(checkPresentation());
          });
          try {
            unawaited(checkPresentation());
            await complete.future.timeout(
              const Duration(minutes: 3),
              onTimeout: close,
            );
          } finally {
            retry.cancel();
          }
        },
      );
    } finally {
      close();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _trackingRetry?.cancel();
    _sdkCooldown?.cancel();
    _retireLoads();
    _discardStock();
  }
}

/// Fixed-size banners are never scaled or clipped to fit a narrow view.
/// Reserve the same height before loading, after failure, and on narrow widths.
class DiaryAdBanner extends StatelessWidget {
  const DiaryAdBanner({super.key, required this.ads, this.visible = true});
  final DiaryAds ads;
  final bool visible;
  static const reservedHeight = 50.0;
  static const minimumWidth = 320.0;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final disabled = ads.premium;
      final narrow = constraints.maxWidth < minimumWidth;
      if (disabled || narrow) {
        ads._bannerVisibility(disabled ? DiaryAds._gate : Signal.narrow);
      }
      return SizedBox(
        key: const ValueKey('diary-banner-slot'),
        width: double.infinity,
        height: reservedHeight,
        child: disabled || narrow
            ? null
            : ValueListenableBuilder<bool>(
                valueListenable: ads._presentation,
                builder: (_, presenting, child) => ValueListenableBuilder<bool>(
                  valueListenable: ads.guard,
                  builder: (context, covered, _) {
                    final keyboard =
                        (MediaQuery.maybeViewInsetsOf(context)?.bottom ?? 0) >
                        0;
                    ads.guard.keyboard = keyboard;
                    ads._bannerVisibility(
                      !visible
                          ? Signal.notVisible
                          : presenting
                          ? Signal.busy
                          : covered || keyboard
                          ? Signal.obscured
                          : null,
                    );
                    return _DiaryBannerContent(
                      ads: ads,
                      visible: visible && !presenting && !covered && !keyboard,
                    );
                  },
                ),
              ),
      );
    },
  );
}

class _DiaryBannerContent extends StatefulWidget {
  const _DiaryBannerContent({required this.ads, required this.visible});
  final bool visible;
  final DiaryAds ads;
  @override
  State<_DiaryBannerContent> createState() => _DiaryBannerContentState();
}

class _DiaryBannerContentState extends State<_DiaryBannerContent>
    with WidgetsBindingObserver {
  BannerAd? _ad;
  String? _acceptedStatus;
  void _privacyChanged() {
    if (!mounted ||
        !_loaded ||
        !widget.ads._trackingAllowed.value ||
        _acceptedStatus == widget.ads._trackingStatus) {
      return;
    }
    setState(_removeAd);
    _recover();
  }

  bool _loaded = false;
  Timer? _loadWatchdog;
  int _attempt = 0;
  bool _loading = false;
  bool _foreground = true;
  Timer? _retry;
  Timer? _expiry;
  int? _epoch;

  @override
  void initState() {
    super.initState();
    widget.ads._trackingAllowed.addListener(_privacyChanged);
    widget.ads.guard.attached = true;
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    unawaited(_load());
  }

  void _removeAd() {
    _loadWatchdog?.cancel();
    _expiry?.cancel();
    _attempt++;
    _loading = false;
    final ad = _ad;
    final attached = _loaded;
    widget.ads._bannerInventory = Signal.noInventory;
    _ad = null;
    _loaded = false;
    if (ad == null) return;
    if (attached) {
      // Remove the AdWidget in this frame before releasing its native ad.
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => unawaited(ad.dispose()),
      );
    } else {
      unawaited(ad.dispose());
    }
  }

  void _recover() {
    if (_loading || _ad != null) return;

    if (_retry == null) unawaited(_load());
  }

  void _scheduleRetry() {
    if (!mounted || _retry != null || _ad != null || widget.ads.premium) return;
    // Recovery only after a failed/missing ad, never a refresh of a loaded ad.
    // Retain the cooldown while hidden; its callback cannot request offscreen.
    widget.ads._bannerInventory = Signal.retry;
    widget.ads._log(Area.banner, Signal.retry, retrySeconds: 30);
    _retry = Timer(const Duration(seconds: 30), () {
      _retry = null;
      unawaited(_load());
    });
  }

  @override
  void didUpdateWidget(_DiaryBannerContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.ads, widget.ads)) {
      oldWidget.ads._trackingAllowed.removeListener(_privacyChanged);
      oldWidget.ads._bannerInventory = Signal.noInventory;
      oldWidget.ads.guard.attached = false;
      widget.ads.guard.attached = true;
      widget.ads._trackingAllowed.addListener(_privacyChanged);
    }
    if (!identical(oldWidget.ads, widget.ads) ||
        _epoch != widget.ads.entitlementEpoch) {
      _retry?.cancel();
      _retry = null;
      _removeAd();
      _recover();
    } else if (!oldWidget.visible && widget.visible) {
      _recover();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted) return;
    setState(() => _foreground = state == AppLifecycleState.resumed);
    if (!_foreground && !_loaded) {
      _removeAd();
    }
    if (_foreground) _recover();
  }

  Future<void> _load() async {
    if (_loading ||
        _ad != null ||
        !_foreground ||
        !widget.visible ||
        widget.ads.premium) {
      return;
    }
    _loading = true;
    final attempt = ++_attempt;
    final ads = widget.ads;
    final epoch = ads.entitlementEpoch;
    _epoch = epoch;
    try {
      final ready = await ads._ready();
      if (!mounted || attempt != _attempt) return;
      if (!ready ||
          !mounted ||
          !ads._allowed ||
          !identical(ads, widget.ads) ||
          epoch != ads.entitlementEpoch ||
          !_foreground) {
        _scheduleRetry();
        return;
      }
      ads._bannerInventory = Signal.loading;
      ads._log(Area.banner, Signal.request);
      final ad = BannerAd(
        adUnitId: DiaryAds.bannerId,
        size: AdSize.banner,
        request: DiaryAds.request,
        listener: BannerAdListener(
          onAdImpression: (ad) {
            if (mounted && identical(_ad, ad)) {
              ads._log(Area.banner, Signal.shown);
            }
          },
          onAdLoaded: (ad) async {
            if (!mounted || !identical(_ad, ad)) return;
            final valid = await ads._validatePrivacy();
            if (!mounted || !identical(_ad, ad)) {
              unawaited(ad.dispose());
              return;
            }
            if (!valid ||
                !ads._allowed ||
                !identical(ads, widget.ads) ||
                epoch != ads.entitlementEpoch) {
              setState(_removeAd);
              _scheduleRetry();
              return;
            }
            _retry?.cancel();
            _retry = null;

            _loadWatchdog?.cancel();
            _acceptedStatus = ads._trackingStatus;
            ads._bannerInventory = Signal.ready;
            ads._log(Area.banner, Signal.ready);
            _expiry?.cancel();
            _expiry = Timer(_ttl, () {
              if (!mounted || !identical(_ad, ad)) return;
              ads._log(Area.banner, Signal.expired);
              setState(_removeAd);
              _recover();
            });
            setState(() => _loaded = true);
          },
          onAdFailedToLoad: (ad, error) {
            if (!mounted || !identical(_ad, ad)) return;
            ads._error(Area.banner, error);
            setState(_removeAd);
            _scheduleRetry();
          },
        ),
      );
      _ad = ad;
      void failed([bool timeout = false]) {
        if (!mounted || _loaded || !identical(_ad, ad)) return;
        ads._log(Area.banner, timeout ? Signal.timeout : Signal.failed);
        setState(_removeAd);
        _scheduleRetry();
      }

      _loadWatchdog = Timer(const Duration(seconds: 30), () => failed(true));
      unawaited(Future<void>.sync(ad.load).catchError((Object _) => failed()));
    } finally {
      if (attempt == _attempt) _loading = false;
    }
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: widget.ads._trackingAllowed,
    builder: (context, allowed, _) =>
        (widget.ads.ios && !allowed) ||
            widget.ads.premium ||
            !_foreground ||
            !widget.visible ||
            !_loaded ||
            _ad == null
        ? const SizedBox.shrink()
        : Center(
            child: SizedBox(width: 320, height: 50, child: AdWidget(ad: _ad!)),
          ),
  );
  @override
  void dispose() {
    widget.ads._trackingAllowed.removeListener(_privacyChanged);
    widget.ads.guard.attached = false;
    WidgetsBinding.instance.removeObserver(this);
    _retry?.cancel();
    _removeAd();
    super.dispose();
  }
}
