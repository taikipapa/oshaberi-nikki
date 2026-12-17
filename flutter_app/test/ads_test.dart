import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
// Exercise the plugin's real channel codec; no network or production IDs.
import 'package:google_mobile_ads/src/ad_instance_manager.dart';
import 'package:oshaberi_nikki/data/diary_store.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/services/ads.dart';

import 'fixtures.dart';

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
      await ads.returnHome();
      ads.dispose();
    },
  );
}
