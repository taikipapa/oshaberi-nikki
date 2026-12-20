import 'billing_fixture.dart' show verifiedMembership;
import 'grid_order.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:google_mobile_ads/src/ad_instance_manager.dart';
import 'package:oshaberi_nikki/data/diary_store.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/domain/ui_theme.dart';
import 'package:oshaberi_nikki/services/ads.dart';
import 'package:oshaberi_nikki/services/premium_access.dart';
import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/ui/theme_settings.dart';

import 'editor_test.dart' show MemoryStore, NoAds;
import 'fixtures.dart';

class TestSettingsStore extends MemoryStore {
  bool failSettings = false;
  int writes = 0;
  Completer<void>? pending;
  @override
  Future<DiaryState> updateSettings(
    Map<String, dynamic> Function(DiarySettings) change,
  ) async {
    writes++;
    await pending?.future;
    if (failSettings) throw StateError('disk full');
    return super.updateSettings(change);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CharacterCatalog catalog;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUpAll(
    () async => catalog = CharacterCatalog(
      jsonMap(
        jsonDecode(await rootBundle.loadString('assets/characters.json')),
      ),
    ),
  );
  tearDown(
    () => messenger.setMockMethodCallHandler(instanceManager.channel, null),
  );
  Future<void> event(int id, String name) async {
    final done = Completer<void>();
    messenger.handlePlatformMessage(
      instanceManager.channel.name,
      instanceManager.channel.codec.encodeMethodCall(
        MethodCall('onAdEvent', {'adId': id, 'eventName': name}),
      ),
      (_) => done.complete(),
    );
    await done.future;
  }

  Future<void> mount(
    WidgetTester t,
    TestSettingsStore store, {
    Size size = const Size(390, 844),
    double scale = 1,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(DiaryApp(store: store, catalog: catalog, ads: NoAds()));
    await t.pumpAndSettle();
  }

  test('legacy enabled flag survives reopen as inert data', () async {
    final dir = await Directory.systemTemp.createTemp('oshaberi-legacy-');
    try {
      final store = DiaryStore(dir, FakeLegacy({}));
      await store.open();
      await store.updateSettings(
        (s) => {
          'premiumTest': {
            'enabled': true,
            'previousUiTheme': uiThemeUpdate(null, UiThemeKind.blue),
          },
          'uiTheme': uiThemeUpdate(null, UiThemeKind.purple),
          'futureFlag': 42,
        },
      );
      final before = jsonEncode(store.state.toJson());
      final reopen = DiaryStore(dir, FakeLegacy({}));
      await reopen.open();
      expect(hasPremium(reopen.state.settings), false);
      expect(effectiveTheme(reopen.state.settings), UiThemeKind.blue);
      expect(jsonEncode(reopen.state.toJson()), before);
      final ads = DiaryAds(reopen);
      expect(ads.premium, false);
      ads.dispose();
    } finally {
      await dir.delete(recursive: true);
    }
  });
  testWidgets(
    'all 52 scroll-select without permanent unlock and expiry uses hiyoko fallback',
    (t) async {
      final store = TestSettingsStore();
      final before = store.state.settings.unlocked;
      expect(catalog.characters.last['id'], 'hiyoko');
      await verifiedMembership();
      await mount(t, store, size: const Size(320, 568), scale: 1.3);
      final footer = t.getRect(find.byType(NavigationBar));
      await t.tap(find.text('キャラクター').last);
      await t.pumpAndSettle();
      final ids = gridOrder(t);
      expect(ids.toSet(), catalog.characters.map((c) => c['id']).toSet());
      for (final id in ids) {
        final button = find.byKey(ValueKey('character-select-$id'));
        await t.scrollUntilVisible(
          button,
          200,
          scrollable: find.descendant(
            of: find.byKey(const ValueKey('character-list')),
            matching: find.byType(Scrollable),
          ),
        );
        await t.pumpAndSettle();
        await t.ensureVisible(button);
        await t.pumpAndSettle();
        await t.tap(button);
        await t.pumpAndSettle();
        expect(effectiveSelected(store.state.settings), id);
        final order = gridOrder(t);
        expect(order.first, id);
        expect(order, hasLength(52));
        expect(order.toSet(), ids.toSet());
        expect(store.state.settings.unlocked, before);
        expect(t.getRect(find.byType(NavigationBar)), footer);
        expect(t.takeException(), isNull);
      }

      // Return to the animal group to exercise the existing hiyoko fallback.
      for (var i = 0; i < 4; i++) {
        if (i > 0 && find.text('動物').evaluate().isNotEmpty) break;
        await t.tap(find.byKey(const ValueKey('character-sort')));
        await t.pumpAndSettle();
      }
      final hiyoko = find.byKey(const ValueKey('character-select-hiyoko'));
      await t.scrollUntilVisible(
        hiyoko,
        160,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('character-list')),
          matching: find.byType(Scrollable),
        ),
      );
      await t.pumpAndSettle();
      await t.ensureVisible(hiyoko);
      await t.pumpAndSettle();
      expect(hiyoko.hitTestable(), findsOneWidget);
      await t.tap(hiyoko);
      await t.pumpAndSettle();
      expect(effectiveSelected(store.state.settings), 'hiyoko');
      await t.tap(find.text('設定').last);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('premium-test-switch')), findsNothing);
      await t.tap(find.byKey(const ValueKey('setting-premium')));
      await t.pumpAndSettle();
      await verifiedMembership(paid: false);
      await t.pumpAndSettle();
      expect(effectiveSelected(store.state.settings), 'leon');
      expect(store.state.settings.unlocked, before);
      await t.pumpWidget(const SizedBox());
    },
  );
  test('premium suppresses initialization and all ad requests/shows without marking a day', () async {
    final store = TestSettingsStore();
    await verifiedMembership();
    final calls = <String>[];
    messenger.setMockMethodCallHandler(instanceManager.channel, (c) async {
      calls.add(c.method);
      return null;
    });
    final ads = DiaryAds(store);
    expect(await ads.initialize(), false);
    await ads.preloadInterstitial();
    await ads.beforeResult();
    expect(await ads.reward(), false);
    expect(calls, isEmpty);
    expect(store.state.lastInterstitialDate, '2026-12-16');
    ads.dispose();
  });
  for (final kind in ['loadInterstitialAd', 'loadRewardedAd']) {
    test('premium ON invalidates pending $kind before native show', () async {
      final store = TestSettingsStore();
      final loaded = Completer<int>();
      var shows = 0;
      messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
        if (call.method == 'MobileAds#initialize') {
          return InitializationStatus({});
        }
        if (call.method == kind) {
          loaded.complete((call.arguments as Map)['adId'] as int);
        }
        if (call.method == 'showAdWithoutView') shows++;
        return null;
      });
      final ads = DiaryAds(store);
      final future = kind == 'loadInterstitialAd'
          ? ads.beforeResult()
          : ads.reward();
      final id = await loaded.future;
      await verifiedMembership();
      ads.entitlementChanged();
      await event(id, 'onAdLoaded');
      await future;
      expect(shows, 0);
      expect(store.state.lastInterstitialDate, '2026-12-16');
      ads.dispose();
    });
  }
  testWidgets(
    'premium banner has no native widget or request and keeps reserved height',
    (t) async {
      final store = TestSettingsStore();
      await verifiedMembership();
      var requests = 0;
      messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
        requests++;
        return null;
      });
      final ads = DiaryAds(store);
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: DiaryAdBanner(ads: ads)),
        ),
      );
      await t.pumpAndSettle();
      expect(find.byType(AdWidget), findsNothing);
      expect(requests, 0);
      expect(
        t.getSize(find.byKey(const ValueKey('diary-banner-slot'))).height,
        50,
      );
      await t.pumpWidget(const SizedBox());
      ads.dispose();
    },
  );
  testWidgets(
    'verified subscription retains unknown original theme on expiry',
    (t) async {
      final store = TestSettingsStore();
      const original = {'version': 90, 'kind': 'future', 'keep': 'raw'};
      await store.updateSettings((s) => {'uiTheme': original});
      await verifiedMembership();
      await mount(t, store);
      await t.tap(find.text('設定').last);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('setting-premium')));
      await t.pumpAndSettle();
      await t.tap(find.text('色を変更'));
      await t.pumpAndSettle();
      expect(find.byType(ThemeSelectionPage), findsOneWidget);
      await t.ensureVisible(find.byKey(const ValueKey('theme-purple')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('theme-purple')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('theme-save')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('theme-save')));
      await t.pumpAndSettle();
      expect(store.state.settings.uiTheme, UiThemeKind.purple);
      await verifiedMembership(paid: false);
      expect(
        store.state.settings.fields['freeThemeBeforeSubscription'],
        original,
      );
      expect(effectiveTheme(store.state.settings), isNull);
      expect(hasPremium(store.state.settings), false);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final config in [
    (const Size(390, 844), 1.0),
    (const Size(320, 568), 1.3),
  ]) {
    testWidgets(
      'premium and settings pages reach every prepared item without purchase ${config.$1}',
      (t) async {
        final store = TestSettingsStore();
        await mount(t, store, size: config.$1, scale: config.$2);
        final before = jsonEncode(store.state.toJson());
        await t.tap(find.text('設定').last);
        await t.pumpAndSettle();
        final seen = <String>{};
        for (var page = 0; page < 30; page++) {
          for (final el in find.byType(ListTile).evaluate()) {
            final k = el.widget.key;
            if (k is ValueKey<String>) seen.add(k.value);
          }
          final next = find.byWidgetPredicate(
            (w) => w is IconButton && w.tooltip == '次のページ',
          );
          if (next.evaluate().isEmpty ||
              t.widget<IconButton>(next).onPressed == null) {
            break;
          }
          await t.tap(next);
          await t.pumpAndSettle();
        }
        for (final id in [
          'premium',
          'theme',
          'guide',
          'faq',
          'contact',
          'privacy',
          'homepage',
          'terms',
          'ad-privacy',
          'about',
          'license',
        ]) {
          expect(seen, contains('setting-$id'));
        }
        expect(seen, isNot(contains('setting-restore')));
        expect(seen, isNot(contains('setting-ad-report')));
        expect(find.text('不適切な広告の報告もこちら'), findsOneWidget);
        expect(find.text('購入を復元'), findsNothing);
        final navBefore = t.getRect(find.byType(NavigationBar));
        await t.ensureVisible(find.byKey(const ValueKey('setting-license')));
        await t.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('setting-license')).hitTestable(),
          findsOneWidget,
        );
        expect(t.getRect(find.byType(NavigationBar)), navBefore);
        await t.ensureVisible(find.byKey(const ValueKey('setting-premium')));
        await t.pumpAndSettle();
        for (
          var i = 0;
          i < 30 &&
              find.byKey(const ValueKey('setting-premium')).evaluate().isEmpty;
          i++
        ) {
          await t.tap(find.byTooltip('前のページ').last);
          await t.pumpAndSettle();
        }
        final footer = t.getRect(find.byType(NavigationBar));
        await t.tap(find.byKey(const ValueKey('setting-premium')));
        await t.pumpAndSettle();
        expect(t.getRect(find.byType(NavigationBar)), footer);
        expect(find.text('月額300円'), findsOneWidget);
        expect(find.text('初回1か月無料'), findsOneWidget);
        expect(find.byType(PremiumMark), findsOneWidget);
        expect(find.byTooltip('次のページ'), findsNothing);
        expect(find.textContaining('準備中'), findsNothing);
        expect(find.textContaining('現在：'), findsNothing);
        final buy = find.byKey(const ValueKey('premium-buy'));
        expect(t.widget<FilledButton>(buy).onPressed, isNull);
        expect(find.byType(Switch), findsNothing);
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('購入する'), findsOneWidget);
        final restore = find.widgetWithText(TextButton, '購入を復元');
        expect(
          t.widget<TextButton>(restore).style!.side!.resolve({}),
          BorderSide.none,
        );
        await t.tap(restore);
        await t.pumpAndSettle();
        expect(find.text('現在準備中です'), findsOneWidget);
        await t.tap(find.text('閉じる'));
        await t.pumpAndSettle();
        expect(find.byType(Scrollable), findsNothing);
        expect(jsonEncode(store.state.toJson()), before);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
