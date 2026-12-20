import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:material_ui/material_ui.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../data/diary_store.dart';
import '../domain/models.dart';
import 'ad_units.dart';
import 'character_access.dart';
import 'subscription.dart';

abstract interface class AdsGateway {
  Future<bool> reward({bool Function()? canPresent});
  Future<void> preloadInterstitial();
  Future<void> returnHome({bool Function()? canPresent});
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
  static const tracking = MethodChannel('com.daitaina.oshaberi/tracking');
  bool get _active =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed ||
      (!ios && WidgetsBinding.instance.lifecycleState == null);
  final _trackingAllowed = ValueNotifier<bool>(false);
  bool get _allowed =>
      _active && !_disposed && !premium && (!ios || _trackingAllowed.value);
  String? _trackingStatus;
  DateTime? _loadedAt;
  final _pendingLoads = <void Function()>{};

  void _discardInterstitial() {
    _interstitial?.dispose();
    _interstitial = null;
    _loadedAt = null;
  }

  void _retireLoads() {
    _preloading = null;
    for (final cancel in _pendingLoads.toList()) {
      cancel();
    }
  }

  void _blockTracking() {
    _trackingAllowed.value = false;
    _trackingStatus = null;
    _discardInterstitial();
  }

  int _foregroundEpoch = 0;
  void suspendAds() {
    _foregroundEpoch++;
    // Quarantine ready stock. Reuse requires an unchanged ATT answer on resume.
    _trackingAllowed.value = false;
    _initializing = null;
    _retireLoads();
  }

  bool get _fresh {
    final at = _loadedAt;
    if (at == null) return false;
    final age = clock().difference(at);
    return !age.isNegative && age < const Duration(minutes: 55);
  }

  bool get _due {
    final day = dateKey(clock().toLocal());
    return _shownDate != day && store.state.lastInterstitialDate != day;
  }

  // Bound the entire bridge call, including a missing native method response.
  // Only this request owns its result. A timeout never revives a late ad.
  Future<T?> _loadFullScreen<T extends Ad>(
    Future<void> Function(void Function(T), void Function()) requestAd,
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
    final timer = Timer(const Duration(seconds: 15), cancel);
    try {
      unawaited(
        Future<void>.sync(() => requestAd(loaded, cancel))
            .catchError((Object _) => cancel()),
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
      if (status == 'busy') return false;
      if (status != _trackingStatus) {
        _blockTracking();
        return false;
      }
      return true;
    } catch (_) {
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
    _entitlementEpoch++;
    _retireLoads();
    _initializing = null;
    if (premium) _discardInterstitial();
  }

  static String get bannerId => AdUnits.current.banner;
  static String get rewardId => AdUnits.current.reward;
  static String get interstitialId => AdUnits.current.interstitial;
  static const request = AdRequest(nonPersonalizedAds: true);
  Future<bool>? _initializing;
  bool _initialized = false;
  bool _presenting = false;
  // The reward may already be saved while the full-screen ad is still open.
  final _sinceAd = Stopwatch();
  bool get reviewBlocked =>
      _presenting ||
      (_sinceAd.isRunning && _sinceAd.elapsed < const Duration(minutes: 1));
  bool get presentingFullScreen => _presenting;
  bool _disposed = false;
  String? _shownDate;
  InterstitialAd? _interstitial;
  Future<void>? _preloading;
  Future<bool> initialize() async {
    if (_disposed || premium) return false;
    if (!_active) return false;
    if (_initialized && !ios) return true;
    final current = _initializing;
    if (current != null) return current;
    final epoch = _entitlementEpoch;
    final foreground = _foregroundEpoch;
    final future = () async {
      try {
        if (ios) {
          _trackingAllowed.value = false;
          final answer = await tracking
              .invokeMethod<String>('resolve')
              .timeout(const Duration(minutes: 2));
          if (foreground != _foregroundEpoch || _disposed) return false;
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
          if (_trackingStatus != answer) _discardInterstitial();
          _trackingStatus = answer;
          _trackingAllowed.value = true;
          if (_initialized) return true;
        }
        await MobileAds.instance.initialize().timeout(
          // The SDK's initialization callback can take up to 30 seconds.
          // Keep a bounded bridge margin rather than abandoning it at 12s.
          const Duration(seconds: 35),
        );
        _initialized = true;
        return _allowed &&
            foreground == _foregroundEpoch &&
            epoch == _entitlementEpoch;
      } catch (_) {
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
    final epoch = _entitlementEpoch;
    if (canPresent?.call() == false ||
        premium ||
        _presenting ||
        !await initialize() ||
        _presenting ||
        !_allowed ||
        _disposed ||
        premium ||
        epoch != _entitlementEpoch ||
        canPresent?.call() == false) {
      return false;
    }
    _presenting = true;
    final foreground = _foregroundEpoch;
    final rewardSession = ++_rewardSession;
    rewardPeriod = null;
    rewardGrantId = null;
    final ad = await _loadFullScreen<RewardedAd>(
      (loaded, failed) => RewardedAd.load(
        adUnitId: rewardId,
        request: request,
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: loaded,
          onAdFailedToLoad: (_) => failed(),
        ),
      ),
    );
    if (ad == null ||
        !_allowed ||
        foreground != _foregroundEpoch ||
        epoch != _entitlementEpoch ||
        !await _canShowNative(const Duration(milliseconds: 1500)) ||
        !_allowed ||
        foreground != _foregroundEpoch ||
        epoch != _entitlementEpoch ||
        canPresent?.call() == false) {
      ad?.dispose();
      _presenting = false;
      return false;
    }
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
      if (rewardSession == _rewardSession) _presenting = false;
      if (!complete.isCompleted) complete.complete(false);
    }

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (_) => close(),
      onAdFailedToShowFullScreenContent: (_, _) => close(),
    );
    watchdog = Timer(const Duration(minutes: 3), close);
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
                rewardPeriod = RewardPeriod.earned(at);
                rewardGrantId =
                    'reward-${at.microsecondsSinceEpoch}-${++_rewardSerial}';
                complete.complete(true);
              },
            )
            .catchError((Object _) => close()),
      );
    } catch (_) {
      close();
    }
    return complete.future;
  }

  @override
  Future<void> preloadInterstitial() {
    final pending = _preloading;
    if (pending != null) return pending;
    final future = _preload();
    _preloading = future;
    return future.whenComplete(() {
      if (identical(_preloading, future)) _preloading = null;
    });
  }

  Future<void> _preload() async {
    if (_disposed || premium || !_active || !_due) return;
    if (_interstitial != null && _fresh) return;
    _discardInterstitial();
    final epoch = _entitlementEpoch, foreground = _foregroundEpoch;
    bool current() =>
        _allowed &&
        foreground == _foregroundEpoch &&
        epoch == _entitlementEpoch &&
        _due;
    if (!await initialize() || !current()) return;
    final ad = await _loadFullScreen<InterstitialAd>(
      (loaded, failed) => InterstitialAd.load(
        adUnitId: interstitialId,
        request: request,
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: loaded,
          onAdFailedToLoad: (_) => failed(),
        ),
      ),
    );
    if (ad == null) return;
    if (!current() || _interstitial != null) {
      unawaited(ad.dispose());
      return;
    }
    _interstitial = ad;
    _loadedAt = clock();
  }

  @override
  Future<void> returnHome({bool Function()? canPresent}) async {
    final foreground = _foregroundEpoch, epoch = _entitlementEpoch;
    bool ownsReturn() =>
        !_disposed &&
        _active &&
        !premium &&
        !_presenting &&
        foreground == _foregroundEpoch &&
        epoch == _entitlementEpoch &&
        _due &&
        (canPresent?.call() ?? true);
    if (!ownsReturn() || (ios && _interstitial != null && !_allowed)) return;
    const budget = Duration(milliseconds: 1500);
    final elapsed = Stopwatch()..start();
    try {
      await preloadInterstitial().timeout(budget);
    } catch (_) {
      return;
    }
    final ad = _interstitial;
    if (ad == null ||
        !_allowed ||
        !ownsReturn() ||
        !_fresh ||
        !await _canShowNative(budget - elapsed.elapsed) ||
        !_allowed ||
        !ownsReturn() ||
        !_fresh ||
        !identical(ad, _interstitial)) {
      return;
    }
    _interstitial = null;
    _loadedAt = null;
    _presenting = true;
    final complete = Completer<void>();
    void close() {
      if (complete.isCompleted) return;
      complete.complete();
      _sinceAd
        ..reset()
        ..start();
      _presenting = false;
      unawaited(ad.dispose());
    }

    var confirmed = false;
    void shown() {
      if (complete.isCompleted || confirmed) return;
      confirmed = true;
      final date = dateKey(clock().toLocal());
      _shownDate = date;
      unawaited(store.markInterstitial(date).catchError((_) => store.state));
    }

    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) => shown(),
      onAdImpression: (_) => shown(),
      onAdDismissedFullScreenContent: (_) {
        shown();
        close();
      },
      onAdFailedToShowFullScreenContent: (_, _) => close(),
    );
    try {
      unawaited(ad.show().catchError((Object _) => close()));
      await complete.future.timeout(
        const Duration(minutes: 3),
        onTimeout: close,
      );
    } finally {
      close();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _retireLoads();
    _discardInterstitial();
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
    builder: (context, constraints) => SizedBox(
      key: const ValueKey('diary-banner-slot'),
      width: double.infinity,
      height: reservedHeight,
      child: ads.premium || constraints.maxWidth < minimumWidth
          ? null
          : _DiaryBannerContent(ads: ads, visible: visible),
    ),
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
  bool _loaded = false;
  Timer? _loadWatchdog;
  int _attempt = 0;
  bool _loading = false;
  bool _foreground = true;
  Timer? _retry;
  int _retries = 0;
  static const _retryDelay = Duration(seconds: 30);
  static const _maxRetries = 3;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    unawaited(_load());
  }

  void _removeAd() {
    _loadWatchdog?.cancel();
    _attempt++;
    _loading = false;
    final ad = _ad;
    final attached = _loaded;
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
    _retries = 0;
    if (_retry == null) unawaited(_load());
  }

  void _scheduleRetry() {
    if (!mounted || _retry != null || _ad != null || widget.ads.premium) return;
    // Recovery only after a failed/missing ad, never a refresh of a loaded ad.
    // Retain the cooldown while hidden; its callback cannot request offscreen.
    _retry = Timer(_retryDelay, () {
      _retry = null;
      if (_retries >= _maxRetries) return;
      _retries++;
      unawaited(_load());
    });
  }

  @override
  void didUpdateWidget(_DiaryBannerContent oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.ads, widget.ads)) {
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
    if (!_foreground && widget.ads.ios) {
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
    try {
      final ready = await ads.initialize();
      if (!mounted || attempt != _attempt) return;
      if (!ready ||
          !mounted ||
          !ads._allowed ||
          !identical(ads, widget.ads) ||
          epoch != ads.entitlementEpoch ||
          !_foreground ||
          !widget.visible) {
        _scheduleRetry();
        return;
      }
      final ad = BannerAd(
        adUnitId: DiaryAds.bannerId,
        size: AdSize.banner,
        request: DiaryAds.request,
        listener: BannerAdListener(
          onAdLoaded: (ad) {
            if (!mounted || !identical(_ad, ad)) {
              unawaited(ad.dispose());
              return;
            }
            if (!ads._allowed ||
                !identical(ads, widget.ads) ||
                epoch != ads.entitlementEpoch) {
              setState(_removeAd);
              _scheduleRetry();
              return;
            }
            _retry?.cancel();
            _retry = null;
            _retries = 0;
            _loadWatchdog?.cancel();
            setState(() => _loaded = true);
          },
          onAdFailedToLoad: (ad, _) {
            if (!mounted || !identical(_ad, ad)) return;
            setState(_removeAd);
            _scheduleRetry();
          },
        ),
      );
      _ad = ad;
      void failed() {
        if (!mounted || _loaded || !identical(_ad, ad)) return;
        setState(_removeAd);
        _scheduleRetry();
      }

      _loadWatchdog = Timer(const Duration(seconds: 30), failed);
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
    WidgetsBinding.instance.removeObserver(this);
    _retry?.cancel();
    _removeAd();
    super.dispose();
  }
}
