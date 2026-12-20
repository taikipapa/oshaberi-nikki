import 'dart:io';
import 'dart:ui' show AppLifecycleState;
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
// Exercise the plugin's real channel codec; no network or production IDs.
import 'package:google_mobile_ads/src/ad_instance_manager.dart';
import 'package:oshaberi_nikki/data/diary_store.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/services/ads.dart';

import 'fixtures.dart';

class MarkingAdsStore extends AdsStore {
  DiaryState current = DiaryState();
  int marks = 0;
  @override
  DiaryState get state => current;
  @override
  Future<DiaryState> markInterstitial(String date) async {
    marks++;
    return current = current.copy(lastInterstitialDate: date);
  }
}

class AdsStore extends DiaryStore {
  AdsStore() : super(Directory('unused-ad-fixture'), FakeLegacy({}));
  @override
  DiaryState get state => DiaryState();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(
    () => messenger.setMockMethodCallHandler(instanceManager.channel, null),
  );
  Future<void> event(
    int id,
    String name, {
    bool failed = false,
    RewardItem? reward,
  }) async {
    final done = Completer<void>();
    messenger.handlePlatformMessage(
      instanceManager.channel.name,
      instanceManager.channel.codec.encodeMethodCall(
        MethodCall('onAdEvent', {
          'adId': id,
          'eventName': name,
          if (failed) 'error': AdError(1, 'test', 'failed'),
          'rewardItem': ?reward,
        }),
      ),
      (_) => done.complete(),
    );
    await done.future;
  }

  testWidgets(
    'background blocks Android rewards even after returning during load',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      int? id;
      var shows = 0;
      messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
        if (call.method == 'MobileAds#initialize') {
          return InitializationStatus({});
        }
        if (call.method == 'loadRewardedAd') {
          id = (call.arguments as Map)['adId'] as int;
        }
        if (call.method == 'showAdWithoutView') shows++;
        return null;
      });
      final ads = DiaryAds(AdsStore(), ios: false);
      for (final resumeFirst in [false, true]) {
        final request = ads.reward();
        await t.pump();
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        ads.suspendAds();
        expect(await ads.reward(), false);
        if (resumeFirst) {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        }
        await event(id!, 'onAdLoaded');
        await t.pump();
        expect(await request, false);
        expect(shows, 0);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      }
      ads.dispose();
    },
  );
  testWidgets(
    'cached iOS ad cannot show during ATT recheck or after restriction',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      var answer = Completer<String>()..complete('authorized');
      var shows = 0;
      messenger.setMockMethodCallHandler(
        DiaryAds.tracking,
        (_) async => answer.future,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(DiaryAds.tracking, null),
      );
      messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
        if (call.method == 'MobileAds#initialize') {
          return InitializationStatus({});
        }
        if (call.method == 'loadInterstitialAd') {
          final id = (call.arguments as Map)['adId'] as int;
          scheduleMicrotask(() => event(id, 'onAdLoaded'));
        }
        if (call.method == 'showAdWithoutView') shows++;
        return null;
      });
      final ads = DiaryAds(AdsStore(), ios: true);
      await ads.preloadInterstitial();
      answer = Completer<String>();
      final check = ads.initialize();
      await ads.beforeResult();
      answer.complete('restricted');
      expect(await check, false);
      await ads.beforeResult();
      expect(shows, 0);
      ads.dispose();
    },
  );
  for (final earned in [false, true]) {
    testWidgets(
      'missing dismissal releases ownership and preserves earned=$earned',
      (t) async {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        int? id;
        var loads = 0;
        messenger.setMockMethodCallHandler(instanceManager.channel, (
          call,
        ) async {
          if (call.method == 'MobileAds#initialize') {
            return InitializationStatus({});
          }
          if (call.method == 'loadRewardedAd') {
            loads++;
            id = (call.arguments as Map)['adId'] as int;
          }
          return null;
        });
        final ads = DiaryAds(AdsStore(), ios: false);
        final first = ads.reward();
        await t.pump();
        await event(id!, 'onAdLoaded');
        await t.pump();
        if (earned) {
          await event(
            id!,
            'onRewardedAdUserEarnedReward',
            reward: RewardItem(1, 'character'),
          );
          await t.pump();
          expect(await first, true);
          expect(ads.rewardEarnedAtUtc, isNotNull);
        }
        expect(await ads.reward(), false);
        await t.pump(const Duration(minutes: 5, seconds: 1));
        expect(await first, earned);
        final second = ads.reward();
        await t.pump();
        expect(loads, 2);
        await event(id!, 'onAdLoaded');
        await t.pump();
        await event(id!, 'onAdDismissedFullScreenContent');
        await t.pump();
        expect(await second, false);
        ads.dispose();
      },
    );
  }
  for (final earned in [false, true]) {
    test(
      'real reward callback earned=$earned stamps once before dismissal',
      () async {
        late DiaryAds ads;
        final dismissed = Completer<void>();
        DateTime? firstAt;
        String? firstGrant;
        messenger.setMockMethodCallHandler(instanceManager.channel, (
          call,
        ) async {
          if (call.method == 'MobileAds#initialize') {
            return InitializationStatus({});
          }
          if (call.method == 'loadRewardedAd') {
            final id = (call.arguments as Map)['adId'] as int;
            scheduleMicrotask(() => event(id, 'onAdLoaded'));
          }
          if (call.method == 'showAdWithoutView') {
            final id = (call.arguments as Map)['adId'] as int;
            scheduleMicrotask(() async {
              if (earned) {
                await event(
                  id,
                  'onRewardedAdUserEarnedReward',
                  reward: RewardItem(1, 'character'),
                );
                firstAt = ads.rewardEarnedAtUtc;
                firstGrant = ads.rewardGrantId;
                await event(
                  id,
                  'onRewardedAdUserEarnedReward',
                  reward: RewardItem(1, 'character'),
                );
              }
              await event(id, 'onAdDismissedFullScreenContent');
              dismissed.complete();
            });
          }
          return null;
        });
        ads = DiaryAds(AdsStore());
        expect(await ads.reward(), earned);
        await dismissed.future;
        expect(ads.rewardEarnedAtUtc, firstAt);
        expect(ads.rewardGrantId, firstGrant);
        if (earned) {
          expect(firstAt?.isUtc, true);
          expect(firstGrant, startsWith('reward-'));
        } else {
          expect(firstAt, isNull);
          expect(firstGrant, isNull);
        }
        ads.dispose();
      },
    );
  }

  test('background while preloading invalidates return ownership before native show', () async {
    final loaded = Completer<int>();
    var allowed = true;
    var shows = 0;
    messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
      if (call.method == 'MobileAds#initialize') {
        return InitializationStatus({});
      }
      if (call.method == 'loadInterstitialAd') {
        loaded.complete((call.arguments as Map)['adId'] as int);
      }
      if (call.method == 'showAdWithoutView') shows++;
      return null;
    });
    final ads = DiaryAds(AdsStore());
    final returning = ads.beforeResult(canPresent: () => allowed);
    final id = await loaded.future;
    allowed = false;
    await event(id, 'onAdLoaded');
    await returning;
    expect(shows, 0);
    ads.dispose();
  });
  for (final failShow in [false, true]) {
    test(
      'native show fail=$failShow marks only real display and limits daily repeats',
      () async {
        final store = MarkingAdsStore();
        var shows = 0;
        messenger.setMockMethodCallHandler(instanceManager.channel, (
          call,
        ) async {
          if (call.method == 'MobileAds#initialize') {
            return InitializationStatus({});
          }
          final args = call.arguments;
          if (call.method == 'loadInterstitialAd') {
            final id = (args as Map)['adId'] as int;
            scheduleMicrotask(() => event(id, 'onAdLoaded'));
          }
          if (call.method == 'showAdWithoutView') {
            shows++;
            final id = (args as Map)['adId'] as int;
            scheduleMicrotask(() async {
              if (failShow) {
                await event(
                  id,
                  'onFailedToShowFullScreenContent',
                  failed: true,
                );
              } else {
                await event(id, 'onAdShowedFullScreenContent');
                await event(id, 'onAdDismissedFullScreenContent');
              }
            });
          }
          return null;
        });
        final ads = DiaryAds(store);
        await ads.beforeResult();
        expect(store.marks, failShow ? 0 : 1);
        await ads.beforeResult();
        expect(shows, failShow ? 2 : 1);
        ads.dispose();
        if (!failShow) {
          final reopened = DiaryAds(store);
          await reopened.beforeResult();
          expect(shows, 1);
          reopened.dispose();
        }
      },
    );
  }
  test('failed native initialization can be retried', () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
      if (call.method == 'MobileAds#initialize') {
        calls++;
        if (calls == 1) throw PlatformException(code: 'temporary');
        return InitializationStatus({});
      }
      return null;
    });
    final ads = DiaryAds(AdsStore());
    expect(await ads.initialize(), isFalse);
    expect(await ads.initialize(), isTrue);
    expect(calls, 2);
    ads.dispose();
  });
  testWidgets('shared SDK initialization may take longer than 12 seconds', (
    t,
  ) async {
    final native = Completer<InitializationStatus>();
    var initializes = 0;
    final requested = <String>[];
    messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
      if (call.method == 'MobileAds#initialize') {
        initializes++;
        return native.future;
      }
      if (call.method == 'loadRewardedAd' ||
          call.method == 'loadInterstitialAd') {
        requested.add(call.method);
        throw PlatformException(code: 'fixture_stop_after_request');
      }
      return null;
    });
    final ads = DiaryAds(AdsStore());
    final reward = ads.reward();
    final interstitial = ads.preloadInterstitial();
    var finished = false;
    final initializing = ads.initialize().then((v) {
      finished = true;
      return v;
    });
    await t.pump();
    await t.pump(const Duration(seconds: 20));
    expect(finished, false);
    expect(requested, isEmpty);
    native.complete(InitializationStatus({}));
    await t.pump();
    expect(await initializing, true);
    expect(await reward, false);
    await interstitial;
    expect(initializes, 1);
    expect(requested, containsAll(['loadRewardedAd', 'loadInterstitialAd']));
    ads.dispose();
  });
  test(
    'reward load exception releases presentation and does not grant unlock',
    () async {
      var loads = 0;
      messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
        if (call.method == 'MobileAds#initialize') {
          return InitializationStatus({});
        }
        if (call.method == 'loadRewardedAd') {
          loads++;
          expect(
            (call.arguments as Map)['adUnitId'],
            startsWith('ca-app-pub-3940256099942544/'),
          );
          throw PlatformException(code: 'load_failed');
        }
        return null;
      });
      final ads = DiaryAds(AdsStore());
      expect(await ads.reward(), isFalse);
      expect(await ads.reward(), isFalse);
      expect(loads, 2);
      ads.dispose();
    },
  );
  test(
    'interstitial native load exception does not block returning home',
    () async {
      messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
        if (call.method == 'MobileAds#initialize') {
          return InitializationStatus({});
        }
        if (call.method == 'loadInterstitialAd') {
          throw PlatformException(code: 'load_failed');
        }
        return null;
      });
      final ads = DiaryAds(AdsStore());
      await ads.preloadInterstitial();
      await ads.beforeResult();
      ads.dispose();
    },
  );
}
