import 'dart:convert';

import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/domain/models.dart';

import 'editor_test.dart' show MemoryStore;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:google_mobile_ads/src/ad_instance_manager.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/services/ads.dart';

import 'ads_test.dart' show MarkingAdsStore;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late MarkingAdsStore store;
  late DiaryAds ads;
  final loads = <String, List<int>>{};
  final shows = <int>[], disposed = <int>[];
  String status = 'authorized';
  String? stall;
  bool busy = false;
  late Completer<void> bridge;
  Future<void> event(int id, String name) async {
    final ack = Completer<void>();
    await messenger.handlePlatformMessage(
      instanceManager.channel.name,
      instanceManager.channel.codec.encodeMethodCall(
        MethodCall('onAdEvent', {
          'adId': id,
          'eventName': name,
          if (name == 'onAdFailedToLoad')
            'loadAdError': LoadAdError(3, 'fixture', 'no fill', null),
        }),
      ),
      (_) => ack.complete(),
    );
    await ack.future;
  }

  setUp(() {
    store = MarkingAdsStore();
    ads = DiaryAds(store, ios: true);
    loads.clear();
    shows.clear();
    disposed.clear();
    status = 'authorized';
    stall = null;
    busy = false;
    bridge = Completer<void>();
    messenger.setMockMethodCallHandler(
      DiaryAds.tracking,
      (call) async =>
          call.method == 'presentationStatus' && busy ? 'busy' : status,
    );
    messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
      if (call.method == 'MobileAds#initialize') {
        return InitializationStatus({});
      }
      final args = call.arguments;
      if (args is Map && args['adId'] is int) {
        final id = args['adId'] as int;
        if (call.method.startsWith('load')) {
          (loads[call.method] ??= []).add(id);
          if (stall == call.method) await bridge.future;
        }
        if (call.method == 'showAdWithoutView') shows.add(id);
        if (call.method == 'disposeAd') disposed.add(id);
      }
      return null;
    });
    messenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      (_) async => null,
    );
  });
  tearDown(() {
    ads.dispose();
    messenger.setMockMethodCallHandler(instanceManager.channel, null);
    messenger.setMockMethodCallHandler(DiaryAds.tracking, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
  });
  void resume(WidgetTester t) =>
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  Future<int> ready(WidgetTester t) async {
    final request = ads.preloadInterstitial();
    await t.pump();
    final id = loads['loadInterstitialAd']!.last;
    await event(id, 'onAdLoaded');
    await t.pump();
    await request;
    return id;
  }

  for (final method in ['loadRewardedAd', 'loadInterstitialAd']) {
    testWidgets('stalled native $method does not strand the next attempt', (
      t,
    ) async {
      resume(t);
      stall = method;
      var done = false;
      bool? earned;
      Future<void> request() async {
        if (method == 'loadRewardedAd') {
          earned = await ads.reward();
        } else {
          await ads.preloadInterstitial();
        }
        done = true;
      }

      final first = request();
      await t.pump();
      final id = loads[method]!.single;
      await t.pump(const Duration(seconds: 16));
      expect(done, true);
      await first;
      expect(ads.presentingFullScreen, false);
      stall = null;
      final second = request();
      await t.pump();
      expect(loads[method], hasLength(2));
      bridge.complete();
      await event(id, 'onAdLoaded');
      await t.pump();
      expect(disposed, contains(id));
      expect(shows, isEmpty);
      await event(loads[method]!.last, 'onAdFailedToLoad');
      await t.pump();
      await second;
      if (method == 'loadRewardedAd') expect(earned, false);
    });
  }
  testWidgets(
    'inactive retains fresh interstitial until matching ATT recheck and new return',
    (t) async {
      resume(t);
      final id = await ready(t);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      ads.suspendAds();
      expect(disposed, isNot(contains(id)));
      resume(t);
      await ads.returnHome();
      expect(shows, isEmpty);
      expect(await ads.initialize(), true);
      expect(shows, isEmpty);
      final showing = ads.returnHome();
      await t.pump();
      expect(shows, [id]);
      await event(id, 'onAdImpression');
      await event(id, 'onAdDismissedFullScreenContent');
      await showing;
      expect(store.marks, 1);
      await ads.returnHome();
      expect(shows, [id]);
    },
  );
  for (final stuck in [false, true]) {
    testWidgets(
      'missing banner completion recovers once, stalled bridge=$stuck',
      (t) async {
        resume(t);
        if (stuck) stall = 'loadBannerAd';
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(body: DiaryAdBanner(ads: ads)),
          ),
        );
        await t.pumpAndSettle();
        final first = loads['loadBannerAd']!.single;
        await t.pump(const Duration(seconds: 31));
        await t.pump(const Duration(seconds: 30));
        expect(loads['loadBannerAd'], hasLength(2));
        expect(disposed, contains(first));
        if (stuck) bridge.complete();
        await event(loads['loadBannerAd']!.last, 'onAdLoaded');
        await t.pumpAndSettle();
        expect(find.byType(AdWidget), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('busy presenter defers, changed ATT discards cached ad', (
    t,
  ) async {
    resume(t);
    final id = await ready(t);
    busy = true;
    await ads.returnHome();
    expect(disposed, isNot(contains(id)));
    busy = false;
    status = 'denied';
    await ads.returnHome();
    expect(shows, isEmpty);
    expect(disposed, contains(id));
  });
  testWidgets('late load waits for another saved return and shows only once', (
    t,
  ) async {
    resume(t);
    final first = ads.returnHome();
    await t.pump(const Duration(milliseconds: 1501));
    await first;
    final id = loads['loadInterstitialAd']!.single;
    await event(id, 'onAdLoaded');
    await t.pump();
    expect(shows, isEmpty);
    final both = Future.wait([ads.returnHome(), ads.returnHome()]);
    await t.pump();
    expect(shows, [id]);
    await event(id, 'onAdDismissedFullScreenContent');
    await both;
    expect(store.marks, 1);
  });
  testWidgets('55 minute stock is replaced before showing', (t) async {
    resume(t);
    ads.dispose();
    var now = DateTime(2026, 12, 20, 12);
    ads = DiaryAds(store, ios: true, clock: () => now);
    final old = await ready(t);
    now = now.add(const Duration(minutes: 55));
    final fresh = await ready(t);
    expect(disposed, contains(old));
    expect(fresh, isNot(old));
    expect(shows, isEmpty);
  });
  late CharacterCatalog catalog;
  setUpAll(() async {
    catalog = CharacterCatalog(
      jsonMap(
        jsonDecode(await rootBundle.loadString('assets/characters.json')),
      ),
    );
  });
  for (final back in [false, true]) {
    testWidgets('delayed reward after navigation, return=$back', (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      t.view.physicalSize = const Size(1179, 2556);
      t.view.devicePixelRatio = 3;
      final store = MemoryStore();
      ads.dispose();
      ads = DiaryAds(store, ios: true);
      await t.pumpWidget(DiaryApp(store: store, catalog: catalog, ads: ads));
      await t.pumpAndSettle();
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap(find.text('キャラクター').last);
      await tap(find.byKey(const ValueKey('character-select-tsubaki')));
      await tap(find.text('広告を見る'));
      final id = loads['loadRewardedAd']!.single;
      await tap(find.text('ホーム').last);
      await tap(find.byKey(const ValueKey('home-write')));
      expect(find.byType(Slider), findsOneWidget);
      if (back) await tap(find.text('キャラクター').last);
      await event(id, 'onAdLoaded');
      await t.pump();
      expect(disposed, contains(id));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 5));
      expect(shows, isEmpty);
    });
  }
}
