import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:google_mobile_ads/src/ad_instance_manager.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/data/diary_store.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/services/ads.dart';
import 'package:oshaberi_nikki/services/banner_guard.dart';
import 'package:oshaberi_nikki/services/backup_service.dart';
import 'package:oshaberi_nikki/ui/backup_page.dart';
import 'package:oshaberi_nikki/ui/app.dart';

import 'fixtures.dart';

class LayoutStore extends DiaryStore {
  LayoutStore() : super(Directory('unused-banner-fixture'), FakeLegacy({}));
  DiaryState current = DiaryState(
    revision: 1,
    settings: DiarySettings({
      'scoreInputMethod': 'manual',
      'contentInputMethod': 'manual',
    }),
  );
  @override
  DiaryState get state => current;
  @override
  Future<DiaryState> open() async => current;
  @override
  Future<DiaryState> saveDraft(Map<String, dynamic> draft) async =>
      current = current.copy(draft: draft);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final loads = <int>[];
  late CharacterCatalog catalog;
  setUp(() {
    loads.clear();
    messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
      if (call.method == 'MobileAds#initialize') {
        return InitializationStatus({});
      }
      if (call.method == 'loadBannerAd') {
        loads.add((call.arguments as Map)['adId'] as int);
        expectSync(
          (call.arguments as Map)['adUnitId'],
          startsWith('ca-app-pub-3940256099942544/'),
        );
      }
      return null;
    });
    messenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      (_) async => null,
    );
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(instanceManager.channel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
  });
  Future<void> event(int id, String name) async {
    final done = Completer<void>();
    messenger.handlePlatformMessage(
      instanceManager.channel.name,
      instanceManager.channel.codec.encodeMethodCall(
        MethodCall('onAdEvent', {
          'adId': id,
          'eventName': name,
          if (name == 'onAdFailedToLoad')
            'loadAdError': LoadAdError(3, 'test', 'unavailable', null),
        }),
      ),
      (_) => done.complete(),
    );
    await done.future;
  }

  Future<void> mount(
    WidgetTester tester,
    double width, {
    double scale = 1,
    double height = 700,
  }) async {
    tester.view.physicalSize = Size(width, height);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    tester.view.padding = const FakeViewPadding(bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(bottom: 34);
    catalog = CharacterCatalog(
      jsonMap(
        jsonDecode(
          (await tester.runAsync(
            () => rootBundle.loadString('assets/characters.json'),
          ))!,
        ),
      ),
    );
    final store = LayoutStore();
    await tester.pumpWidget(
      DiaryApp(
        clock: eveningClock,
        store: store,
        catalog: catalog,
        ads: DiaryAds(store),
      ),
    );
    await tester.pumpAndSettle();
  }

  void reset(WidgetTester tester) {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    addTearDown(tester.view.resetViewInsets);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  Rect slot(WidgetTester t) =>
      t.getRect(find.byKey(const ValueKey('diary-banner-slot')));
  Rect nav(WidgetTester t) => t.getRect(find.byType(NavigationBar));
  testWidgets(
    'ordinary settings routes preserve the native banner element, hit box and body on every frame',
    (t) async {
      reset(t);
      await mount(t, 390, height: 844);
      await event(loads.single, 'onAdLoaded');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('nav-action-3')));
      await t.pumpAndSettle();
      final ad = find.byType(AdWidget);
      final original = ad.evaluate().single;
      final rect = t.getRect(ad), fixed = slot(t), bar = nav(t);
      expect(fixed.contains(rect.center), isTrue);
      Future<void> frames() async {
        // Include the first 0 ms frame and the full 500 ms guide transition.
        for (var i = 0; i < 34; i++) {
          await t.pump(const Duration(milliseconds: 16));
          expect(ad.evaluate().single, same(original));
          expect(t.getRect(ad), rect);
          expect(nav(t), bar);
          expect(slot(t), fixed);
          expect(loads, hasLength(1));
        }
      }

      for (final id in [
        'notifications',
        'guide',
        'faq',
        'license',
        'terms',
        'backup',
      ]) {
        final item = find.byKey(ValueKey('setting-$id'));
        await t.ensureVisible(item);
        await t.pumpAndSettle();
        final start = t.getTopLeft(item);
        await t.tap(item);
        await frames();
        expect(item, findsNothing);
        await t.binding.handlePopRoute();
        await frames();
        expect(t.getTopLeft(item), start);
      }
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'backup file selection covers ad and blocks tab exit until cancelled',
    (t) async {
      reset(t);
      final picking = Completer<void>();
      var opened = false;
      messenger.setMockMethodCallHandler(backupChannel, (call) async {
        if (call.method == 'policy') return {'protected': true, 'saved': false};
        if (call.method == 'read') {
          opened = true;
          expect(find.byType(AdWidget, skipOffstage: false), findsNothing);
          await picking.future;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(backupChannel, null),
      );
      await mount(t, 390, height: 844);
      await event(loads.single, 'onAdLoaded');
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('nav-action-3')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('setting-backup')));
      await t.pumpAndSettle();
      final restore = find.text('バックアップから復元');
      await t.ensureVisible(restore);
      await t.pumpAndSettle();
      await t.tap(restore);
      await t.pumpAndSettle();
      expect(opened, isTrue);
      expect(find.byType(AdWidget), findsNothing);
      await t.tap(find.byKey(const ValueKey('nav-action-0')));
      await t.pumpAndSettle();
      expect(find.byType(BackupPage), findsOneWidget);
      picking.complete();
      await t.pumpAndSettle();
      expect(find.byType(AdWidget), findsOneWidget);
      expect(loads, hasLength(1));
      await t.tap(find.byKey(const ValueKey('nav-action-0')));
      await t.pumpAndSettle();
      expect(find.byType(BackupPage), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'settings offset is already zero offstage and on the first return frame',
    (t) async {
      reset(t);
      await mount(t, 375, height: 690);
      Future<void> tab(int index) async {
        await t.tap(find.byKey(ValueKey('nav-action-$index')));
        await t.pump();
      }

      await tab(3);
      await t.pumpAndSettle();
      final list = find.byKey(
        const ValueKey('settings-list'),
        skipOffstage: false,
      );
      final scroll = t.widget<SingleChildScrollView>(list).controller!;
      for (final index in [0, 1, 2]) {
        await t.drag(list, const Offset(0, -450));
        await t.pumpAndSettle();
        expect(scroll.offset, greaterThan(0));
        await tab(index);
        expect(scroll.offset, 0);
        await t.pumpAndSettle();
        expect(scroll.offset, 0);
        await tab(3);
        expect(scroll.offset, 0);
        expect(
          find.byKey(const ValueKey('setting-premium')).hitTestable(),
          findsOneWidget,
        );
        await t.pumpAndSettle();
      }
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'system sheets and nested page transitions preserve the accepted banner',
    (t) async {
      reset(t);
      await mount(t, 390);
      await event(loads.single, 'onAdLoaded');
      await t.pumpAndSettle();
      final nav = t.state<NavigatorState>(find.byType(Navigator).last);
      final ad = find.byType(AdWidget, skipOffstage: false);
      final original = slot(t);
      final first = Completer<void>(), second = Completer<void>();
      bool started = false;
      final a = BannerScope.system(nav.context, () async {
        started = ad.evaluate().isEmpty;
        await first.future;
      });
      final b = BannerScope.system(nav.context, () => second.future);
      expect(started, isFalse);
      await t.pump();
      expect(started, isTrue);
      first.complete();
      await a;
      await t.pump();
      expect(ad, findsNothing);
      second.complete();
      await b;
      await t.pumpAndSettle();
      expect(ad, findsOneWidget);
      final element = ad.evaluate().single;
      for (final opening in [true, false]) {
        if (opening) {
          unawaited(
            nav.push(
              MaterialPageRoute<void>(
                builder: (_) => const Scaffold(body: Text('page')),
              ),
            ),
          );
        } else {
          nav.pop();
        }
        for (var i = 0; i < 30; i++) {
          await t.pump(const Duration(milliseconds: 16));
          expect(ad.evaluate().single, same(element));
          expect(slot(t), original);
          expect(loads, hasLength(1));
        }
      }
      expect(slot(t), original);
      expect(loads, hasLength(1));
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final size in [320.0, 390.0]) {
    testWidgets(
      'loaded banner detaches through stacked routes and insets $size',
      (t) async {
        reset(t);
        await mount(t, size, scale: size == 320 ? 1.6 : 1, height: 600);
        await event(loads.single, 'onAdLoaded');
        await t.pumpAndSettle();
        final native = find.byType(AdWidget);
        expect(native, findsOneWidget);
        final original = slot(t);
        final nested = t.state<NavigatorState>(find.byType(Navigator).last);
        final root = t.state<NavigatorState>(find.byType(Navigator).first);
        void hidden() {
          expect(find.byType(AdWidget, skipOffstage: false), findsNothing);
          expect(slot(t), original);
          expect(loads, hasLength(1));
        }

        void open(NavigatorState n) {
          unawaited(
            n.push(
              DialogRoute<void>(
                context: n.context,
                builder: (_) => const AlertDialog(title: Text('確認')),
              ),
            ),
          );
        }

        open(nested);
        await t.pump();
        hidden();
        await t.pumpAndSettle();
        hidden();
        open(root);
        await t.pumpAndSettle();
        hidden();
        root.pop();
        await t.pump();
        hidden();
        await t.pump(const Duration(milliseconds: 70));
        hidden();
        await t.pumpAndSettle();
        hidden();
        nested.pop();
        await t.pump();
        hidden();
        open(root);
        await t.pumpAndSettle();
        hidden();
        t.view.viewInsets = const FakeViewPadding(bottom: 170);
        root.pop();
        await t.pumpAndSettle();
        hidden();
        t.view.viewInsets = const FakeViewPadding();
        await t.pumpAndSettle();
        expect(native, findsOneWidget);
        expect(loads, hasLength(1));
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'iOS banner stays detached during ATT and after a restricted resume',
    (t) async {
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      var answer = Completer<String>();
      messenger.setMockMethodCallHandler(
        DiaryAds.tracking,
        (_) async => answer.future,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(DiaryAds.tracking, null),
      );
      final ads = DiaryAds(LayoutStore(), ios: true);
      await t.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: DiaryAdBanner(ads: ads),
        ),
      );
      expect(loads, isEmpty);
      answer.complete('denied');
      await t.pump();
      await event(loads.single, 'onAdLoaded');
      await t.pumpAndSettle();
      expect(find.byType(AdWidget), findsOneWidget);
      answer = Completer<String>();
      final check = ads.initialize();
      await t.pump();
      expect(find.byType(AdWidget), findsNothing);
      answer.complete('restricted');
      expect(await check, false);
      await t.pump();
      expect(find.byType(AdWidget), findsNothing);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      ads.suspendAds();
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(loads.length, 1);
      expect(find.byType(AdWidget), findsNothing);
      await t.pumpWidget(const SizedBox());
      ads.dispose();
    },
  );
  testWidgets(
    'failed banner retries after 30 seconds and stops after success',
    (t) async {
      reset(t);
      await mount(t, 390);
      final before = slot(t);
      await event(loads.single, 'onAdFailedToLoad');
      await t.pump();
      await t.pump(const Duration(seconds: 29));
      expect(loads.length, 1);
      await t.pump(const Duration(seconds: 1));
      expect(loads.length, 2);
      expect(slot(t), before);
      await event(loads.last, 'onAdLoaded');
      await t.pumpAndSettle();
      expect(find.byType(AdWidget), findsOneWidget);
      await t.pump(const Duration(minutes: 2));
      expect(loads.length, 2);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('an initial SDK exception no longer strands a mounted banner', (
    t,
  ) async {
    reset(t);
    var initializes = 0;
    messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
      if (call.method == 'MobileAds#initialize') {
        initializes++;
        if (initializes == 1) {
          throw PlatformException(code: 'temporary_fixture');
        }
        return InitializationStatus({});
      }
      if (call.method == 'loadBannerAd') {
        loads.add((call.arguments as Map)['adId'] as int);
      }
      return null;
    });
    await mount(t, 390);
    expect(initializes, 1);
    expect(loads, isEmpty);
    await t.pump(const Duration(seconds: 30));
    expect(initializes, 2);
    expect(loads.length, 1);
    await event(loads.single, 'onAdLoaded');
    await t.pumpAndSettle();
    expect(find.byType(AdWidget), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'banner retries beyond three failures and disposal cancels recovery',
    (t) async {
      reset(t);
      await mount(t, 390);
      for (var attempt = 0; attempt < 4; attempt++) {
        expect(loads.length, attempt + 1);
        await event(loads.last, 'onAdFailedToLoad');
        await t.pump();
        await t.pump(const Duration(seconds: 30));
      }
      expect(loads.length, 5);
      await event(loads.last, 'onAdFailedToLoad');
      await t.pump();
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(minutes: 1));
      expect(loads.length, 5);
    },
  );

  testWidgets('banner renews at 55 minutes and recovers after watchdog', (
    t,
  ) async {
    reset(t);
    await mount(t, 390);
    await event(loads.single, 'onAdLoaded');
    await t.pump();
    await t.pump(const Duration(minutes: 55));
    expect(loads, hasLength(2));
    await t.pump(const Duration(seconds: 30));
    await t.pump(const Duration(seconds: 30));
    expect(loads, hasLength(3));
    await event(loads.last, 'onAdLoaded');
    await t.pumpAndSettle();
    expect(find.byType(AdWidget), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'background waits without requesting then recovers one banner on resume',
    (t) async {
      reset(t);
      await mount(t, 390);
      await event(loads.single, 'onAdFailedToLoad');
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump(const Duration(seconds: 30));
      expect(loads.length, 1);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(loads.length, 2);
      await event(loads.last, 'onAdLoaded');
      await t.pumpAndSettle();
      expect(find.byType(AdWidget), findsOneWidget);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      expect(find.byType(AdWidget), findsNothing);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.byType(AdWidget), findsOneWidget);
      expect(loads.length, 2);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'hidden input keeps cooldown and loaded native ad without duplicate request',
    (t) async {
      reset(t);
      t.view.physicalSize = const Size(390, 700);
      t.view.devicePixelRatio = 1;
      final ads = DiaryAds(LayoutStore());
      final visible = ValueNotifier(true);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: visible,
              builder: (_, value, _) => DiaryAdBanner(ads: ads, visible: value),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await event(loads.single, 'onAdFailedToLoad');
      await t.pump();
      visible.value = false;
      await t.pump();
      await t.pump(const Duration(seconds: 30));
      expect(loads.length, 1);
      visible.value = true;
      await t.pumpAndSettle();
      expect(loads.length, 2);
      await event(loads.last, 'onAdLoaded');
      await t.pumpAndSettle();
      visible.value = false;
      await t.pump();
      expect(find.byType(AdWidget), findsNothing);
      visible.value = true;
      await t.pumpAndSettle();
      expect(find.byType(AdWidget), findsOneWidget);
      expect(loads.length, 2);
      await t.pumpWidget(const SizedBox());
      visible.dispose();
      ads.dispose();
    },
  );
  testWidgets('narrowing removes a failed slot and cancels its pending retry', (
    t,
  ) async {
    reset(t);
    await mount(t, 390);
    await event(loads.single, 'onAdFailedToLoad');
    await t.pump();
    t.view.physicalSize = const Size(280, 700);
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 30));
    expect(loads.length, 1);
    expect(slot(t).height, 50);
    t.view.physicalSize = const Size(390, 700);
    await t.pumpAndSettle();
    expect(loads.length, 2);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'reserved bottom slot stays below navigation through load, refresh failure, tabs and retry',
    (tester) async {
      reset(tester);
      await mount(tester, 390);
      final beforeSlot = slot(tester), beforeNav = nav(tester);
      expect(beforeSlot.height, 50);
      expect(beforeSlot.bottom, 666);
      expect(beforeSlot.top - beforeNav.bottom, 25);
      expect(
        tester.getRect(find.byType(IndexedStack)).bottom,
        lessThanOrEqualTo(beforeNav.top),
      );
      expect(loads.length, 1);
      expect(find.byType(AdWidget), findsNothing);
      await event(loads.single, 'onAdLoaded');
      await tester.pumpAndSettle();
      expect(find.byType(AdWidget), findsOneWidget);
      expect(slot(tester), beforeSlot);
      expect(nav(tester), beforeNav);
      for (final label in ['カレンダー', 'キャラクター', '設定', 'ホーム']) {
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
        expect(slot(tester), beforeSlot);
        expect(nav(tester), beforeNav);
      }
      expect(loads.length, 1);
      await event(loads.single, 'onAdFailedToLoad');
      await tester.pumpAndSettle();
      expect(find.byType(AdWidget), findsNothing);
      expect(slot(tester), beforeSlot);
      expect(nav(tester), beforeNav);
      await tester.pumpWidget(const SizedBox());
      await mount(tester, 390);
      expect(loads.length, 2);
      await event(loads.last, 'onAdLoaded');
      await tester.pumpAndSettle();
      expect(slot(tester), beforeSlot);
      expect(nav(tester), beforeNav);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
  for (final width in [280.0, 320.0]) {
    testWidgets(
      'narrow $width and enlarged labels reserve height without scaling or overflow',
      (tester) async {
        reset(tester);
        await mount(tester, width, scale: 1.8, height: 568);
        expect(slot(tester).height, 50);
        expect(slot(tester).bottom, 534);
        expect(
          MediaQuery.textScalerOf(tester.element(find.byType(NavigationBar)))
              .scale(10),
          18,
        );
        expect(slot(tester).top - nav(tester).bottom, 25);
        if (width < 320) {
          expect(loads, isEmpty);
          expect(find.byType(AdWidget), findsNothing);
        } else {
          expect(loads.length, 1);
          await event(loads.single, 'onAdLoaded');
          await tester.pumpAndSettle();
          expect(tester.getSize(find.byType(AdWidget)).width, 320);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'inline diary retains the one footer and reserved banner through every phase',
    (tester) async {
      reset(tester);
      await mount(tester, 320, height: 568);
      final beforeSlot = slot(tester), beforeNav = nav(tester);
      await tester.tap(find.text('今日の日記を書く'));
      await tester.pumpAndSettle();
      for (final action in ['この点数で次へ']) {
        expect(slot(tester), beforeSlot);
        expect(nav(tester), beforeNav);
        expect(find.byType(DiaryAdBanner), findsOneWidget);
        expect(find.byType(Scrollable), findsNothing);
        await tester.tap(find.text(action));
        await tester.pumpAndSettle();
      }
      expect(slot(tester), beforeSlot);
      expect(nav(tester), beforeNav);
      expect(loads.length, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
