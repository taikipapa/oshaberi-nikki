import 'package:oshaberi_nikki/ui/guide.dart';

import 'billing_fixture.dart' show verifiedMembership, Fake, info, start;
import 'grid_order.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show OffsetLayer;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide Fake;
import 'package:oshaberi_nikki/services/subscription.dart';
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

  for (final paid in [false, true]) {
    testWidgets('benefits keep a gap between every row paid=$paid', (t) async {
      final old = subscription;
      final api = Fake(true);
      if (paid) api.current = info(apple: true);
      final c = Subscription(api, sales: true, clock: () => start);
      useSubscriptionForTest(c);
      addTearDown(() {
        c.dispose();
        useSubscriptionForTest(old);
      });
      await c.refresh();
      t.view.padding = t.view.viewPadding = const FakeViewPadding(
        top: 59,
        bottom: 34,
      );
      addTearDown(t.view.resetPadding);
      addTearDown(t.view.resetViewPadding);
      final qa = Platform.environment['PREMIUM_QA'];
      if (qa != null) {
        final font = Directory('/System/Library/Fonts').listSync().firstWhere(
          (f) => f.path.contains(' W3.ttc') && f.path.contains('\u89d2'),
        );
        await t.runAsync(() async {
          final bytes = await File(font.path).readAsBytes();
          for (final name in ['Roboto', 'CupertinoSystemText']) {
            await (FontLoader(
              name,
            )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
          }
          await (FontLoader('MaterialIcons')
                ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
              .load();
        });
      }
      // NoAds has no banner. Take away the 75 points a free phone reserves.
      await mount(t, TestSettingsStore(), size: Size(393, paid ? 852 : 777));
      await t.tap(find.text('設定').last);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('setting-premium')));
      await t.pumpAndSettle();
      final page = find.byType(PremiumPlanPage);
      final icons = find.descendant(
        of: page,
        matching: find.byType(CircleAvatar),
      );
      expect(icons, findsNWidgets(7));
      for (var i = 1; i < 7; i++) {
        expect(
          t.getRect(icons.at(i)).top - t.getRect(icons.at(i - 1)).bottom,
          greaterThanOrEqualTo(10),
        );
      }
      expect(find.text('購入条件はストアで確認します'), findsNothing);
      if (qa != null) {
        await t.runAsync(() async {
          final view = t.binding.renderViews.first;
          // ignore: invalid_use_of_protected_member
          final layer = view.layer! as OffsetLayer;
          final shot = await layer.toImage(
            Offset.zero & Size(393, paid ? 852 : 777),
            pixelRatio: 2,
          );
          final png = await shot.toByteData(format: ui.ImageByteFormat.png);
          await File('$qa/plan-${paid ? 'paid' : 'free'}.png')
              .writeAsBytes(png!.buffer.asUint8List());
          shot.dispose();
        });
      }
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets('plan links slide in from the right like the guide', (t) async {
    final old = subscription;
    final c = Subscription(
      Fake(true)..current = info(apple: true),
      sales: true,
      clock: () => start,
    );
    useSubscriptionForTest(c);
    addTearDown(() {
      c.dispose();
      useSubscriptionForTest(old);
    });
    await c.refresh();
    await mount(t, TestSettingsStore());
    await t.tap(find.text('設定').last);
    await t.pumpAndSettle();
    Future<void> open(String id) async {
      final button = find.byKey(ValueKey(id));
      await t.ensureVisible(button);
      await t.pumpAndSettle();
      await t.tap(button);
      await t.pump();
    }

    Future<List<double>> measure(String id, Finder page) async {
      await open(id);
      await t.pump(const Duration(milliseconds: 80));
      final x = t.getTopLeft(page).dx;
      await t.pump(const Duration(milliseconds: 100));
      final y = t.getTopLeft(page).dx;
      expect(x, greaterThan(y));
      expect(y, greaterThan(0));
      await t.pumpAndSettle();
      expect(t.getTopLeft(page).dx, 0);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      return [x, y];
    }

    final guide = await measure('setting-guide', find.byType(GuidePage));
    await open('setting-premium');
    await t.pumpAndSettle();
    for (final id in ['character', 'theme']) {
      expect(
        await measure('premium-$id', find.byKey(ValueKey('plan-$id-page'))),
        guide,
      );
    }
  });
  for (final apple in [true, false]) {
    for (final kind in [
      UiThemeKind.blue,
      UiThemeKind.purple,
      UiThemeKind.navy,
    ]) {
      testWidgets(
        'paid plan stable from first frame and reentry $apple $kind',
        (t) async {
          final store = TestSettingsStore();
          await store.updateSettings(
            (_) => {'uiTheme': uiThemeUpdate(null, kind)},
          );
          final old = subscription;
          final api = Fake(apple)..current = info(apple: apple);
          final c = Subscription(api, sales: true, clock: () => start);
          useSubscriptionForTest(c);
          addTearDown(() {
            c.dispose();
            useSubscriptionForTest(old);
          });
          await c.refresh();
          await mount(t, store);
          await t.tap(find.text('設定').last);
          await t.pumpAndSettle();
          for (var visit = 0; visit < 2; visit++) {
            api.readGate = Completer<void>();
            await t.tap(find.byKey(const ValueKey('setting-premium')));
            await t.pump();
            final change = find.text('カラーテーマを選ぶ');
            final button = find.byKey(const ValueKey('premium-theme'));
            Color? surface() => t
                .widget<CircleAvatar>(
                  find.descendant(
                    of: button,
                    matching: find.byType(CircleAvatar),
                  ),
                )
                .backgroundColor;
            final first = surface();
            expect(first, isNotNull);
            expect(
              find.descendant(
                of: find.byType(PremiumPlanPage),
                matching: find.text('プレミアムプラン'),
              ),
              findsOneWidget,
            );
            expect(find.text('色を変更'), findsNothing);
            final thanks = find.text('ご加入いただき\nありがとうございます');
            expect(t.widget<Text>(thanks).textAlign, TextAlign.center);
            expect(t.widget<Text>(thanks).maxLines, 2);
            expect(find.textContaining('次回更新'), findsNothing);
            expect(c.active, isTrue);
            expect(c.busy, isFalse);
            await t.pump(const Duration(milliseconds: 16));
            expect(surface(), first);
            await t.pump(const Duration(milliseconds: 500));
            expect(surface(), first);
            expect(t.widget<InkWell>(button).onTap, isNotNull);
            expect(change.hitTestable(), findsOneWidget);
            final manage = find.text('ストアで契約管理・解約');
            expect(
              t
                  .widget<TextButton>(
                    find.ancestor(
                      of: manage,
                      matching: find.byType(TextButton),
                    ),
                  )
                  .onPressed,
              isNotNull,
            );
            final management = c.manage();
            expect(await c.manage(), false);
            expect(await management, true);
            expect(api.manages, visit + 1);
            expect(c.busy, isFalse);
            await t.pump();
            await t.tap(change);
            await t.pumpAndSettle();
            expect(find.byType(ThemeSelectionPage), findsOneWidget);
            await t.binding.handlePopRoute();
            await t.pumpAndSettle();
            api.readGate!.complete();
            await t.pumpAndSettle();
            expect(c.busy, isFalse);
            expect(surface(), first);
            if (visit == 1) {
              final row = find.byKey(const ValueKey('premium-character'));
              await t.tapAt(
                t.getTopRight(row) + Offset(-6, t.getSize(row).height / 2),
              );
              await t.pumpAndSettle();
              expect(
                find.byKey(const ValueKey('character-list')),
                findsOneWidget,
              );
              expect(find.byType(PremiumPlanPage), findsNothing);
              expect(find.byType(NavigationBar), findsOneWidget);
            } else {
              Navigator.of(t.element(find.byType(PremiumPlanPage))).pop();
            }
            await t.pumpAndSettle();
          }
          await t.pumpWidget(const SizedBox());
        },
      );
    }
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
    'bottom consecutive choices stay put until explicit sort or hidden reentry',
    (t) async {
      final store = TestSettingsStore();
      await verifiedMembership();
      await mount(t, store, size: const Size(320, 568));
      final tab = find.text('キャラクター').last;
      await t.tap(tab);
      await t.pumpAndSettle();
      final grid = find.byKey(const ValueKey('character-list'));
      final scroll = find.descendant(
        of: grid,
        matching: find.byType(Scrollable),
      );
      ScrollPosition position() => t.state<ScrollableState>(scroll).position;
      Finder card(String id) => find.byKey(ValueKey('character-card-$id'));
      final sort = find.byKey(const ValueKey('character-sort'));
      final ids = gridOrder(t);
      final origin = t.getTopLeft(card(ids.first));
      final genres = ['女性', '男性', '動物', 'ファンタジー'];
      final first = genres.indexWhere(
        (g) => find
            .descendant(of: sort, matching: find.text(g))
            .evaluate()
            .isNotEmpty,
      );
      expect(first, isNonNegative);
      position().jumpTo(position().maxScrollExtent);
      await t.pumpAndSettle();
      final offset = position().pixels;
      expect(offset, greaterThan(0));
      for (final id in ids.reversed.take(3)) {
        final bounds = t.getRect(card(id));
        await t.tap(card(id));
        await t.pumpAndSettle();
        expect(effectiveSelected(store.state.settings), id);
        expect(t.getRect(card(id)), bounds);
        expect(gridOrder(t), ids);
        expect(position().pixels, offset);
        expect(
          find.descendant(of: card(id), matching: find.text('選択中')),
          findsOneWidget,
        );
      }
      final chosen = ids[ids.length - 3];
      await t.tap(sort);
      await t.pumpAndSettle();
      expect(gridOrder(t).first, chosen);
      expect(position().pixels, 0);
      expect(
        find.descendant(of: sort, matching: find.text(genres[(first + 1) % 4])),
        findsOneWidget,
      );
      final last = gridOrder(t).last;
      position().jumpTo(position().maxScrollExtent);
      await t.pumpAndSettle();
      await t.tap(card(last));
      await t.pumpAndSettle();
      expect(position().pixels, greaterThan(0));
      await t.tap(find.text('カレンダー').last);
      await t.pumpAndSettle();
      expect(grid, findsNothing);
      await t.tap(tab);
      await t.pump();
      expect(position().pixels, 0);
      expect(gridOrder(t).first, last);
      expect(t.getTopLeft(card(last)), origin);
      final prepared = gridOrder(t);
      await t.pumpAndSettle();
      expect(gridOrder(t), prepared);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'all 82 scroll-select without permanent unlock and expiry uses hiyoko fallback',
    (t) async {
      final store = TestSettingsStore();
      final before = store.state.settings.unlocked;
      expect(catalog.characters.last['id'], 'riku');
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
        expect(order, ids);
        expect(order, hasLength(82));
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
      await t.tap(find.text('カラーテーマを選ぶ'));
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
        expect(find.text('月額プラン'), findsOneWidget);
        expect(find.text('ストアで確認'), findsNothing);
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
