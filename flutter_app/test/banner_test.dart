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
        expect(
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
      DiaryApp(store: store, catalog: catalog, ads: DiaryAds(store)),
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
    'diary push and keyboard keep banners off input routes and restore footer once',
    (tester) async {
      reset(tester);
      await mount(tester, 320, height: 568);
      final beforeSlot = slot(tester), beforeNav = nav(tester);
      await tester.scrollUntilVisible(
        find.text('日記を書く'),
        150,
        scrollable: find.descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(find.text('日記を書く'));
      await tester.pumpAndSettle();
      expect(find.byType(DiaryAdBanner), findsNothing);
      expect(find.byType(NavigationBar), findsNothing);
      await tester.scrollUntilVisible(
        find.byType(TextField),
        150,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.enterText(find.byType(TextField), '80');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      await tester.pump();
      expect(find.byType(DiaryAdBanner), findsNothing);
      expect(tester.takeException(), isNull);
      tester.view.viewInsets = const FakeViewPadding();
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('戻る'));
      await tester.pumpAndSettle();
      expect(slot(tester), beforeSlot);
      expect(nav(tester), beforeNav);
      expect(loads.length, 1);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
