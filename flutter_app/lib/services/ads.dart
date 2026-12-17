import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../data/diary_store.dart';
import '../domain/models.dart';

abstract interface class AdsGateway {
  Future<bool> reward();
  Future<void> preloadInterstitial();
  Future<void> returnHome();
  void dispose();
}

/// This migration branch contains only Google's official sample IDs.
/// No switch or environment variable can enable production ads here.
class TestAds implements AdsGateway {
  TestAds(this.store);
  final DiaryStore store;
  static String get bannerId => Platform.isIOS
      ? 'ca-app-pub-3940256099942544/2934735716'
      : 'ca-app-pub-3940256099942544/6300978111';
  static String get rewardId => Platform.isIOS
      ? 'ca-app-pub-3940256099942544/1712485313'
      : 'ca-app-pub-3940256099942544/5224354917';
  static String get interstitialId => Platform.isIOS
      ? 'ca-app-pub-3940256099942544/4411468910'
      : 'ca-app-pub-3940256099942544/1033173712';
  static const request = AdRequest(nonPersonalizedAds: true);
  Future<bool>? _initializing;
  bool _initialized = false;
  bool _presenting = false;
  bool _disposed = false;
  String? _shownDate;
  InterstitialAd? _interstitial;
  Future<void>? _preloading;
  Future<bool> initialize() async {
    if (_disposed) return false;
    if (_initialized) return true;
    final current = _initializing;
    if (current != null) return current;
    final future = () async {
      try {
        await MobileAds.instance.initialize().timeout(
          const Duration(seconds: 12),
        );
        _initialized = true;
        return true;
      } catch (_) {
        return false;
      }
    }();
    _initializing = future;
    try {
      return await future;
    } finally {
      _initializing = null;
    }
  }

  @override
  Future<bool> reward() async {
    if (_presenting || !await initialize() || _disposed) return false;
    _presenting = true;
    final loaded = Completer<RewardedAd?>();
    try {
      await RewardedAd.load(
        adUnitId: rewardId,
        request: request,
        rewardedAdLoadCallback: RewardedAdLoadCallback(
          onAdLoaded: (ad) {
            if (loaded.isCompleted || _disposed) {
              ad.dispose();
            } else {
              loaded.complete(ad);
            }
          },
          onAdFailedToLoad: (_) {
            if (!loaded.isCompleted) loaded.complete(null);
          },
        ),
      );
    } catch (_) {
      _presenting = false;
      return false;
    }
    final ad = await loaded.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () {
        loaded.complete(null);
        return null;
      },
    );
    if (ad == null || _disposed) {
      ad?.dispose();
      _presenting = false;
      return false;
    }
    final complete = Completer<bool>();
    var earned = false;
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        _presenting = false;
        if (!complete.isCompleted) complete.complete(earned);
      },
      onAdFailedToShowFullScreenContent: (ad, _) {
        ad.dispose();
        _presenting = false;
        if (!complete.isCompleted) complete.complete(false);
      },
    );
    try {
      await ad.show(
        onUserEarnedReward: (_, _) {
          earned = true;
        },
      );
    } catch (_) {
      ad.dispose();
      _presenting = false;
      return false;
    }
    // No synthetic reward on timeout; late OS callbacks only release ownership.
    return complete.future.timeout(
      const Duration(minutes: 3),
      onTimeout: () => false,
    );
  }

  @override
  Future<void> preloadInterstitial() {
    if (_preloading != null) return _preloading!;
    final future = _preload();
    _preloading = future;
    return future.whenComplete(() => _preloading = null);
  }

  Future<void> _preload() async {
    if (_disposed ||
        _interstitial != null ||
        _shownDate == dateKey(DateTime.now()) ||
        store.state.lastInterstitialDate == dateKey(DateTime.now()) ||
        !await initialize()) {
      return;
    }
    final complete = Completer<void>();
    try {
      await InterstitialAd.load(
        adUnitId: interstitialId,
        request: request,
        adLoadCallback: InterstitialAdLoadCallback(
          onAdLoaded: (ad) {
            if (_disposed || complete.isCompleted) {
              ad.dispose();
            } else {
              _interstitial = ad;
              complete.complete();
            }
          },
          onAdFailedToLoad: (_) {
            if (!complete.isCompleted) {
              complete.complete();
            }
          },
        ),
      );
    } catch (_) {
      if (!complete.isCompleted) {
        complete.complete();
      }
    }
    await complete.future.timeout(
      const Duration(seconds: 15),
      onTimeout: () {
        complete.complete();
      },
    );
  }

  @override
  Future<void> returnHome() async {
    if (_disposed ||
        _presenting ||
        _shownDate == dateKey(DateTime.now()) ||
        store.state.lastInterstitialDate == dateKey(DateTime.now())) {
      return;
    }
    try {
      await preloadInterstitial().timeout(const Duration(milliseconds: 1500));
    } catch (_) {
      return;
    }
    final ad = _interstitial;
    if (ad == null) return;
    _interstitial = null;
    _presenting = true;
    final complete = Completer<void>();
    ad.fullScreenContentCallback = FullScreenContentCallback(
      onAdShowedFullScreenContent: (_) {
        final date = dateKey(DateTime.now());
        _shownDate = date;
        unawaited(store.markInterstitial(date).catchError((_) => store.state));
      },
      onAdDismissedFullScreenContent: (ad) {
        ad.dispose();
        _presenting = false;
        if (!complete.isCompleted) {
          complete.complete();
        }
      },
      onAdFailedToShowFullScreenContent: (ad, _) {
        ad.dispose();
        _presenting = false;
        if (!complete.isCompleted) {
          complete.complete();
        }
      },
    );
    try {
      try {
        await ad.show();
      } catch (_) {
        ad.dispose();
        _presenting = false;
        return;
      }
      await complete.future.timeout(const Duration(minutes: 3));
    } catch (_) {
      /* Diary already saved; navigation remains available. */
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _interstitial?.dispose();
    _interstitial = null;
  }
}

/// Fixed-size test banners are never scaled or clipped to fit a narrow view.
/// Reserve the same height before loading, after failure, and on narrow widths.
class TestAdBanner extends StatelessWidget {
  const TestAdBanner({super.key, required this.ads});
  final TestAds ads;
  static const reservedHeight = 50.0;
  static const minimumWidth = 320.0;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SizedBox(
      key: const ValueKey('diary-banner-slot'),
      width: double.infinity,
      height: reservedHeight,
      child: constraints.maxWidth < minimumWidth
          ? null
          : _TestBannerContent(ads: ads),
    ),
  );
}

class _TestBannerContent extends StatefulWidget {
  const _TestBannerContent({required this.ads});
  final TestAds ads;
  @override
  State<_TestBannerContent> createState() => _TestBannerContentState();
}

class _TestBannerContentState extends State<_TestBannerContent> {
  BannerAd? _ad;
  bool _loaded = false;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!await widget.ads.initialize() || !mounted) return;
    final ad = BannerAd(
      adUnitId: TestAds.bannerId,
      size: AdSize.banner,
      request: TestAds.request,
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (mounted && identical(_ad, ad)) setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, _) {
          if (!mounted || !identical(_ad, ad)) return;
          ad.dispose();
          setState(() {
            _ad = null;
            _loaded = false;
          });
        },
      ),
    );
    _ad = ad;
    try {
      await ad.load();
    } catch (_) {
      if (mounted && identical(_ad, ad)) {
        ad.dispose();
        setState(() {
          _ad = null;
          _loaded = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => !_loaded || _ad == null
      ? const SizedBox.shrink()
      : Center(
          child: SizedBox(width: 320, height: 50, child: AdWidget(ad: _ad!)),
        );
  @override
  void dispose() {
    _ad?.dispose();
    super.dispose();
  }
}
