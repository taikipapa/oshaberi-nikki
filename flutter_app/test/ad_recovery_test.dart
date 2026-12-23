import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:oshaberi_nikki/services/diagnostics.dart';

import 'dart:convert';

import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/domain/models.dart';

import 'editor_test.dart' show MemoryStore;

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide Fake;
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:google_mobile_ads/src/ad_instance_manager.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/services/ads.dart';

import 'package:oshaberi_nikki/services/subscription.dart';

import 'billing_fixture.dart' show Fake, start;
import 'ads_test.dart' show MarkingAdsStore;
import 'fixtures.dart' show eveningClock;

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
  Future<void> event(
    int id,
    String name, {
    String domain = 'fixture',
    int code = 3,
  }) async {
    final ack = Completer<void>();
    await messenger.handlePlatformMessage(
      instanceManager.channel.name,
      instanceManager.channel.codec.encodeMethodCall(
        MethodCall('onAdEvent', {
          'adId': id,
          'eventName': name,
          if (name == 'onRewardedAdUserEarnedReward')
            'rewardItem': RewardItem(1, 'character'),
          if (name == 'onAdFailedToLoad')
            'loadAdError': LoadAdError(code, domain, 'no fill', null),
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

  testWidgets(
    'known No Fill and unrecognized domains remain distinct without guessing a cause',
    (t) async {
      resume(t);
      for (final (domain, code, fault) in [
        ('com.google.admob', 1, Fault.noFill),
        ('com.google.android.gms.ads', 3, Fault.noFill),
        ('fixture', 3, Fault.unknown),
      ]) {
        final request = ads.preloadInterstitial();
        await t.pump();
        await event(
          loads['loadInterstitialAd']!.last,
          'onAdFailedToLoad',
          domain: domain,
          code: code,
        );
        await t.pump();
        await request;
        final row = DiaryAds.reportFor(ads).rows.last;
        expect(row.area, Area.interstitial);
        expect(row.fault, fault);
        expect(row.nativeCode, code);
      }
      expect(shows, isEmpty);
    },
  );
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
      await t.pump(const Duration(seconds: 31));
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
      await ads.beforeResult();
      expect(shows, isEmpty);
      expect(await ads.initialize(), true);
      expect(shows, isEmpty);
      var covers = 0;
      final showing = ads.beforeResult(onCovered: () => covers++);
      await t.pump();
      expect(shows, [id]);
      await event(id, 'adWillPresentFullScreenContent');
      expect(covers, 0);
      await event(id, 'adDidRecordImpression');
      await t.pump(const Duration(seconds: 2));
      expect(covers, 0);
      await event(id, 'adWillDismissFullScreenContent');
      expect(covers, 1);
      await event(id, 'adDidDismissFullScreenContent');
      await showing;
      expect(store.marks, 1);
      await ads.beforeResult();
      expect(DiaryAds.reportFor(ads).rows.last.signal, Signal.dailyLimit);
      expect(shows, [id]);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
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
        expect(
          DiaryAds.reportFor(ads).rows
              .any((r) => r.area == Area.banner && r.retrySeconds == 30),
          true,
        );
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
    await ads.beforeResult();
    expect(disposed, isNot(contains(id)));
    busy = false;
    status = 'denied';
    await ads.beforeResult();
    expect(shows, isEmpty);
    expect(disposed, contains(id));
  });
  testWidgets('late load waits for another saved return and shows only once', (
    t,
  ) async {
    resume(t);
    final first = ads.beforeResult();
    await t.pump(const Duration(milliseconds: 1501));
    await first;
    final id = loads['loadInterstitialAd']!.single;
    await event(id, 'onAdLoaded');
    await t.pump();
    expect(shows, isEmpty);
    final both = Future.wait([ads.beforeResult(), ads.beforeResult()]);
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
  for (final reward in [true, false]) {
    testWidgets(
      'loaded banner detached before native show and reused after dismissal reward=$reward',
      (t) async {
        resume(t);
        final memory = MemoryStore();
        ads.dispose();
        ads = DiaryAds(memory, ios: true);
        await t.pumpWidget(
          DiaryApp(
            clock: eveningClock,
            store: memory,
            catalog: catalog,
            ads: ads,
          ),
        );
        await t.pumpAndSettle();
        for (final v in loads.values) {
          await event(v.single, 'onAdLoaded');
        }
        await t.pumpAndSettle();
        final banner = find.byType(AdWidget, skipOffstage: false);
        expect(banner, findsOneWidget);
        final nav = t.state<NavigatorState>(find.byType(Navigator).first);
        unawaited(
          nav.push(
            DialogRoute<void>(
              context: nav.context,
              builder: (_) => const AlertDialog(title: Text('確認')),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(banner, findsNothing);
        nav.pop();
        final Future<void> done = reward
            ? ads.reward().then((_) {})
            : ads.beforeResult();
        await t.pump();
        await t.pump(const Duration(milliseconds: 65));
        expect(shows, isEmpty);
        expect(banner, findsNothing);
        await t.pumpAndSettle();
        expect(shows, [
          loads[reward ? 'loadRewardedAd' : 'loadInterstitialAd']!.single,
        ]);
        expect(banner, findsNothing);
        await event(shows.single, 'onAdDismissedFullScreenContent');
        await done;
        await t.pumpAndSettle();
        expect(banner, findsOneWidget);
        expect(loads['loadBannerAd'], hasLength(1));
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  for (final back in [false, true]) {
    testWidgets('delayed reward after navigation, return=$back', (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      t.view.physicalSize = const Size(1179, 2556);
      t.view.devicePixelRatio = 3;
      final store = MemoryStore();
      ads.dispose();
      ads = DiaryAds(store, ios: true);
      await t.pumpWidget(
        DiaryApp(clock: eveningClock, store: store, catalog: catalog, ads: ads),
      );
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
      // A late preload remains unspent. It is not associated with the old tap.
      expect(shows, isEmpty);
      expect(disposed, isNot(contains(id)));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
      expect(disposed, contains(id));
      await t.pump(const Duration(seconds: 5));
      expect(shows, isEmpty);
    });
  }

  for (final ios in [true, false]) {
    testWidgets(
      'shared startup, reward ownership, refill and daily cap ios=$ios',
      (t) async {
        resume(t);
        ads.dispose();
        ads = DiaryAds(store, ios: ios);
        ads.start();
        ads.start();
        final preload = ads.preloadInterstitial();
        await t.pump();
        final i = loads['loadInterstitialAd']!.single,
            r = loads['loadRewardedAd']!.single;
        expect(shows, isEmpty);
        await event(i, 'onAdLoaded');
        await event(r, 'onAdLoaded');
        await t.pump();
        await preload;
        final first = ads.reward();
        expect(await ads.reward(), false);
        await t.pump();
        expect(shows, [r]);
        await event(r, 'onRewardedAdUserEarnedReward');
        expect(await first, true);
        expect(ads.rewardGrantId, isNotNull);
        expect(loads['loadRewardedAd'], hasLength(1));
        await event(r, 'onAdDismissedFullScreenContent');
        await t.pump();
        expect(loads['loadRewardedAd'], hasLength(2));
        final returning = ads.beforeResult();
        await t.pump();
        expect(shows, [r, i]);
        await event(i, 'onAdDismissedFullScreenContent');
        await returning;
        await t.pump();
        expect(loads['loadInterstitialAd'], hasLength(2));
        await event(loads['loadInterstitialAd']!.last, 'onAdLoaded');
        await t.pump();
        await ads.beforeResult();
        expect(shows, [r, i]);
        expect(store.marks, 1);
        ads.dispose();
        await t.pump();
      },
    );
  }
  for (final ios in [true, false]) {
    testWidgets('missing dismissal releases saved result ios=$ios', (t) async {
      resume(t);
      ads.dispose();
      ads = DiaryAds(store, ios: ios);
      final id = await ready(t);
      final result = ads.beforeResult();
      await t.pump();
      await event(id, 'onAdShowedFullScreenContent');
      await t.pump();
      expect(store.marks, 1);
      busy = true;
      if (!ios) {
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      }
      await t.pump(const Duration(minutes: 2));
      expect(ads.presentingFullScreen, isTrue);
      busy = false;
      resume(t);
      await t.pump(const Duration(seconds: 5));
      expect(ads.presentingFullScreen, isFalse);
      await result;
      expect(disposed.where((value) => value == id), hasLength(1));
      await ads.beforeResult();
      expect(shows, [id]);
    });
  }

  testWidgets('stuck native presentation has a five minute cap', (t) async {
    resume(t);
    final id = await ready(t);
    final result = ads.beforeResult();
    await t.pump();
    await event(id, 'onAdShowedFullScreenContent');
    busy = true;
    await t.pump(const Duration(minutes: 2));
    expect(ads.presentingFullScreen, isTrue);
    await t.pump(const Duration(minutes: 3));
    expect(ads.presentingFullScreen, isFalse);
    await result;
    expect(store.marks, 1);
    expect(disposed.where((value) => value == id), hasLength(1));
  });

  testWidgets('automatic 55 minute replacement, backoff and sanitized errors', (
    t,
  ) async {
    resume(t);
    ads.start();
    await t.pump();
    final ids = loads.values.map((v) => v.single).toList();
    expect(ids, hasLength(2));
    for (final id in ids) {
      await event(id, 'onAdLoaded');
    }
    await t.pump(const Duration(minutes: 54, seconds: 59));
    expect(disposed, isEmpty);
    await t.pump(const Duration(seconds: 1));
    expect(disposed, containsAll(ids));
    for (final v in loads.values) {
      expect(v, hasLength(2));
      await event(v.last, 'onAdFailedToLoad');
    }
    await t.pump();
    expect(
      DiaryAds.reportFor(ads).rows
          .any((r) => r.signal == Signal.sdkError && r.nativeCode == 3),
      true,
    );
    final copied = DiaryAds.reportFor(ads).encode('1.0.3 (22)', '18.2');
    expect(copied, contains('sdkError'));
    expect(copied, contains('interstitial'));
    expect(copied, contains('rewarded'));
    for (final private in ['fixture', 'no fill', 'ca-app-pub']) {
      expect(copied, isNot(contains(private)));
    }
    for (final seconds in [30, 60, 120, 240, 300, 300]) {
      final count = loads.values.first.length;
      ads.start();
      await t.pump(Duration(seconds: seconds - 1));
      expect(loads.values.first, hasLength(count));
      await t.pump(const Duration(seconds: 1));
      for (final v in loads.values) {
        expect(v, hasLength(count + 1));
        await event(v.last, 'onAdFailedToLoad');
      }
      await t.pump();
    }
    ads.dispose();
    await t.pump(const Duration(minutes: 6));
    expect(shows, isEmpty);
  });
  testWidgets(
    'unverified to verified free seeds both slots and pending drops late loads',
    (t) async {
      resume(t);
      final previous = subscription, api = Fake(true)..offline = true;
      final c = Subscription(api, sales: true, clock: () => start);
      useSubscriptionForTest(c);
      addTearDown(() {
        useSubscriptionForTest(previous);
        c.dispose();
      });
      var blocked = c.suppressAds;
      c.addListener(() {
        if (blocked != c.suppressAds) {
          blocked = c.suppressAds;
          ads.entitlementChanged();
        }
      });
      ads.start();
      await c.refresh();
      await t.pump();
      expect(loads, isEmpty);
      expect(DiaryAds.reportFor(ads).state.subscription, Signal.unknown);
      api.offline = false;
      await t.pump(const Duration(seconds: 30));
      expect(loads, hasLength(2));
      c.pending = true;
      ads.entitlementChanged();
      await t.pump();
      expect(DiaryAds.reportFor(ads).state.subscription, Signal.pending);
      for (final v in loads.values) {
        await event(v.single, 'onAdLoaded');
      }
      await t.pump();
      expect(disposed, hasLength(2));
      expect(await ads.reward(), false);
      ads.dispose();
      await t.pump();
    },
  );
  testWidgets('ATT changes while away replace both stocks without showing', (
    t,
  ) async {
    resume(t);
    ads.start();
    await t.pump();
    for (final v in loads.values) {
      await event(v.single, 'onAdLoaded');
    }
    await t.pump();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    ads.suspendAds();
    status = 'denied';
    resume(t);
    ads.start();
    await t.pump();
    expect(disposed, hasLength(2));
    expect(shows, isEmpty);
    for (final v in loads.values) {
      expect(v, hasLength(2));
    }
    ads.dispose();
    await t.pump();
  });

  testWidgets(
    'no SDK callback recovers once for all formats and ignores late init',
    (t) async {
      resume(t);
      var calls = 0;
      final lateInit = Completer<InitializationStatus>();
      messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
        if (call.method == 'MobileAds#initialize') {
          if (++calls == 1) return lateInit.future;
          return InitializationStatus({});
        }
        if (call.method.startsWith('load')) {
          (loads[call.method] ??= []).add(
            (call.arguments as Map)['adId'] as int,
          );
        }
        return null;
      });
      ads.start();
      await t.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: DiaryAdBanner(ads: ads),
        ),
      );
      await t.pump(const Duration(seconds: 35));
      expect(calls, 1);
      expect(loads, isEmpty);
      await t.pump(const Duration(seconds: 30));
      expect(calls, 2);
      expect(loads, hasLength(3));
      lateInit.complete(InitializationStatus({}));
      await t.pump();
      for (final v in loads.values) {
        expect(v, hasLength(1));
      }
      await t.pumpWidget(const SizedBox());
      ads.dispose();
      await t.pump();
    },
  );
  testWidgets(
    'reading diagnostics does not initialize, load, present or refresh subscriptions',
    (t) async {
      resume(t);
      final initial = DiaryAds.reportFor(ads);
      expect(initial.rows, isEmpty);
      final before = subscription.busy;
      for (var i = 0; i < 50; i++) {
        DiaryAds.reportFor(ads).encode('1.0.3 (22)', '18.2');
      }
      await t.pump();
      expect(loads, isEmpty);
      expect(shows, isEmpty);
      expect(subscription.busy, before);
      expect(DiaryAds.reportFor(ads).rows, isEmpty);
    },
  );
  for (final small in [false, true]) {
    testWidgets(
      'settings about accepts rounded corners and drift but not normal gestures small=$small',
      (t) async {
        resume(t);
        await t.binding.setSurfaceSize(
          small ? const Size(320, 568) : const Size(393, 852),
        );
        addTearDown(() => t.binding.setSurfaceSize(null));
        t.platformDispatcher.textScaleFactorTestValue = small ? 1.3 : 1;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final store = MemoryStore();
        ads.dispose();
        ads = DiaryAds(store, ios: defaultTargetPlatform == TargetPlatform.iOS);
        await t.pumpWidget(
          DiaryApp(
            clock: eveningClock,
            store: store,
            catalog: catalog,
            ads: ads,
          ),
        );
        await t.pumpAndSettle();
        await t.tap(find.text('設定').last);
        await t.pumpAndSettle();
        final about = find.byKey(const ValueKey('setting-about'));
        await t.scrollUntilVisible(
          about,
          220,
          scrollable: find.byType(Scrollable).hitTestable().last,
        );
        await t.tap(about);
        await t.pumpAndSettle();
        final surface = find.byKey(const ValueKey('about-surface'));
        final rect = t.getRect(surface);
        final close = t.getRect(find.widgetWithText(TextButton, '閉じる'));
        debugPrint('ABOUT surface=$rect close=$close');
        final prompt = find.byType(TextField);
        final label = find.byKey(const ValueKey('about-close-label'));
        void feedback(bool hidden) {
          expect(t.widget<Opacity>(label).opacity, hidden ? 0 : 1);
          expect(t.getRect(surface), rect);
          expect(t.getRect(find.widgetWithText(TextButton, '閉じる')), close);
          expect(
            find.descendant(
              of: surface,
              matching: find.bySemanticsLabel('閉じる'),
            ),
            findsOneWidget,
          );
        }

        for (final mode in [
          'short',
          'wrong',
          'up',
          'cancel',
          'move',
          'multi',
          'background',
        ]) {
          final g = await t.startGesture(
            (mode == 'wrong'
                ? rect.topRight + const Offset(-24, 24)
                : rect.topLeft + const Offset(24, 24)),
          );
          await t.pump(const Duration(milliseconds: 499));
          feedback(false);
          if (mode == 'short') await g.up();
          await t.pump(const Duration(milliseconds: 1));
          feedback(mode != 'short' && mode != 'wrong');
          switch (mode) {
            case 'short':
              break;
            case 'cancel':
              await g.cancel();
              break;
            case 'multi':
              final other = await t.startGesture(rect.center);
              await other.up();
              break;
            case 'move':
              await g.moveBy(const Offset(21, 0));
              break;
            case 'background':
              t.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.inactive,
              );
              t.binding.handleAppLifecycleStateChanged(
                AppLifecycleState.resumed,
              );
              break;
            default:
              await g.up();
          }
          await t.pump();
          feedback(false);
          if (['multi', 'move', 'background'].contains(mode)) await g.up();
          await t.pump(const Duration(seconds: 3));
          feedback(false);
          expect(prompt, findsNothing);
        }
        Future<void> press(
          int index,
          double inset,
          Offset drift, {
          bool valid = false,
        }) async {
          final bounds = rect.deflate(inset);
          final point = [
            bounds.topLeft,
            bounds.bottomLeft,
            bounds.bottomRight,
            bounds.topRight,
          ][index];
          final g = await t.startGesture(point);
          await t.pump(const Duration(milliseconds: 499));
          feedback(false);
          await t.pump(const Duration(milliseconds: 1));
          if (valid) feedback(true);
          await g.moveBy(drift);
          await t.pump(const Duration(milliseconds: 2499));
          if (valid) feedback(true);
          await t.pump(const Duration(milliseconds: 1));
          feedback(false);
          expect(prompt, findsNothing);
          await g.up();
          await t.pumpAndSettle();
          expect(surface, findsOneWidget);
        }

        await t.tapAt(rect.center);
        await t.tapAt(rect.topLeft + const Offset(26, 26));
        for (final index in [1, 2, 3]) {
          await press(index, 24, Offset.zero);
        }
        expect(prompt, findsNothing);
        // A start outside the zone, a wrong order and an excessive drift
        // cannot be repaired by completing the remaining three corners.
        for (final invalid in ['outside', 'order', 'drift']) {
          await press(
            0,
            invalid == 'outside' ? 57 : 24,
            invalid == 'drift' ? const Offset(21, 0) : Offset.zero,
          );
          if (invalid == 'order') await press(2, 24, Offset.zero);
          for (final index in [1, 2, 3]) {
            await press(index, 24, Offset.zero);
          }
          expect(prompt, findsNothing, reason: invalid);
        }
        for (final inset in [1.0, 55.0]) {
          for (final index in [0, 1, 2, 3]) {
            await press(
              index,
              inset,
              Offset(index < 2 ? 20 : -20, 0),
              valid: true,
            );
          }
          expect(prompt, findsOneWidget);
          expect(t.widget<TextField>(prompt).obscureText, true);
          await t.tap(find.text('キャンセル'));
          await t.pumpAndSettle();
        }
        expect(close.right, lessThanOrEqualTo(rect.right - 56));
        await t.tap(find.text('閉じる'));
        await t.pumpAndSettle();
        expect(surface, findsNothing);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.mobile(),
    );
  }
  testWidgets('app info omits public diagnostics and SDK errors', (t) async {
    resume(t);
    final store = MemoryStore();
    ads.dispose();
    ads = DiaryAds(store, ios: true);
    await t.pumpWidget(
      DiaryApp(clock: eveningClock, store: store, catalog: catalog, ads: ads),
    );
    await t.pumpAndSettle();
    for (final v in loads.values) {
      await event(v.single, 'onAdFailedToLoad');
    }
    await t.tap(find.text('設定').last);
    await t.pumpAndSettle();
    final about = find.byKey(const ValueKey('setting-about'));
    await t.scrollUntilVisible(
      about,
      220,
      scrollable: find.byType(Scrollable).hitTestable().last,
    );
    await t.tap(about);
    await t.pumpAndSettle();
    expect(find.text('広告の診断'), findsNothing);
    expect(find.textContaining('SDKエラー'), findsNothing);
    expect(find.text('閉じる'), findsOneWidget);
    expect(find.textContaining('fixture'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'restriction and undetermined never call SDK and resume recovers all three',
    (t) async {
      resume(t);
      status = 'restricted';
      ads.start();
      await t.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: DiaryAdBanner(ads: ads),
        ),
      );
      await t.pump();
      expect(loads, isEmpty);
      expect(DiaryAds.reportFor(ads).state.att, Signal.restricted);
      expect(DiaryAds.reportFor(ads).state.sdk, Signal.unavailable);
      status = 'notDetermined';
      await t.pump(const Duration(seconds: 30));
      expect(loads, isEmpty);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      ads.suspendAds();
      status = 'denied';
      resume(t);
      ads.start();
      await t.pump();
      await t.pump(const Duration(seconds: 30));
      expect(
        loads.keys,
        containsAll(['loadBannerAd', 'loadRewardedAd', 'loadInterstitialAd']),
      );
      expect(shows, isEmpty);
      await t.pumpWidget(const SizedBox());
      ads.dispose();
      await t.pump();
    },
  );

  testWidgets(
    'a late startup response cannot present without a new operation',
    (t) async {
      resume(t);
      ads.start();
      await t.pump();
      expect(await ads.reward(), false);
      await ads.beforeResult();
      for (final v in loads.values) {
        await event(v.single, 'onAdLoaded');
      }
      await t.pump();
      expect(shows, isEmpty);
      expect(store.marks, 0);
      final show = ads.reward();
      await t.pump();
      expect(shows, [loads['loadRewardedAd']!.single]);
      await event(shows.single, 'onAdDismissedFullScreenContent');
      expect(await show, false);
      ads.dispose();
      await t.pump();
    },
  );
}
