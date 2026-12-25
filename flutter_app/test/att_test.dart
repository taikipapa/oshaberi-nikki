import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:google_mobile_ads/src/ad_instance_manager.dart';
import 'package:oshaberi_nikki/services/ads.dart';

import 'ads_test.dart' show AdsStore;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late DiaryAds ads;
  final calls = <String>[];
  late Completer<String> answer;
  setUp(() {
    calls.clear();
    ads = DiaryAds(AdsStore(), ios: true);
    messenger.setMockMethodCallHandler(DiaryAds.tracking, (call) async {
      calls.add(call.method);
      return answer.future;
    });
    messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
      calls.add(call.method);
      if (call.method == 'MobileAds#initialize') {
        return InitializationStatus({});
      }
      if (call.method.startsWith('load')) {
        throw PlatformException(code: 'stop_fixture');
      }
      return null;
    });
  });
  tearDown(() {
    ads.dispose();
    messenger.setMockMethodCallHandler(DiaryAds.tracking, null);
    messenger.setMockMethodCallHandler(instanceManager.channel, null);
  });
  for (final status in [
    'authorized',
    'denied',
    'restricted',
    'notDetermined',
    'unknown',
    'failure',
  ]) {
    testWidgets('ATT $status gates all three formats', (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      answer = Completer<String>();
      await t.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: DiaryAdBanner(ads: ads),
        ),
      );
      final returning = ads.beforeResult();
      final reward = ads.reward();
      final preload = ads.preloadInterstitial();
      await t.pump(const Duration(seconds: 36));
      expect(calls, ['resolve']);
      if (status == 'failure') {
        answer.completeError(PlatformException(code: 'fixture'));
      } else {
        answer.complete(status);
      }
      await t.pump();
      await preload;
      await returning;
      expect(await reward, false);
      if (status == 'authorized' || status == 'denied') {
        expect(calls.where((c) => c != '_init').take(4), [
          'resolve',
          'MobileAds#updateRequestConfiguration',
          'MobileAds#disableMediationInitialization',
          'MobileAds#initialize',
        ]);
        expect(
          calls.where((c) => c.startsWith('load')),
          unorderedEquals([
            'loadBannerAd',
            'loadRewardedAd',
            'loadInterstitialAd',
          ]),
        );
      } else {
        expect(calls, ['resolve']);
      }
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
    'background invalidates pending answer and resume rechecks even after initialization',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      answer = Completer<String>();
      final first = ads.initialize();
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      ads.suspendAds();
      answer.complete('authorized');
      await t.pump();
      expect(await first, false);
      expect(await ads.initialize(), false);
      expect(calls, ['resolve']);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      answer = Completer<String>()..complete('denied');
      expect(await ads.initialize(), true);
      answer = Completer<String>()..complete('restricted');
      expect(await ads.reward(), false);
      // The ad SDK sends _init once per process, before its first use.
      expect(calls.where((c) => c != '_init'), [
        'resolve',
        'resolve',
        'MobileAds#updateRequestConfiguration',
        'MobileAds#disableMediationInitialization',
        'MobileAds#initialize',
        'resolve',
      ]);
    },
  );
}
