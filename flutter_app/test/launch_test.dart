import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide Fake;
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/data/backup_data.dart';
import 'package:oshaberi_nikki/services/backup_service.dart';
import 'package:oshaberi_nikki/domain/home_speech.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/services/subscription.dart';
import 'package:oshaberi_nikki/services/diary_prompts.dart';
import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/ui/diary_navigation.dart';

import 'fixtures.dart' show diary;
import 'billing_fixture.dart' show Fake, info, start;
import 'entry_recovery_test.dart' show MemoryHistory;
import 'editor_test.dart' show MemoryStore;
import 'theme_test.dart' show PreviewAds;
import 'startup_character_test.dart' show DelayedStore;

class _SlowPortraitBundle extends CachingAssetBundle {
  final gate = Completer<void>();
  bool requested = false;
  @override
  Future<ByteData> load(String key) async {
    if (key.startsWith('assets/characters/') && key.endsWith('.webp')) {
      requested = true;
      await gate.future;
    }
    return rootBundle.load(key);
  }
}

class _DelayedHistory extends MemoryHistory {
  Completer<void>? gate;
  @override
  Future<String?> load() async {
    await gate?.future;
    return super.load();
  }
}

class _Store extends MemoryStore {
  @override
  Future<DiaryState> restoreBackup(
    RestorePlan plan, {
    required bool preferences,
  }) async => current = plan.apply(current, preferences: preferences);
  Completer<void>? gate;
  @override
  Future<DiaryState> open() async {
    await gate?.future;
    if (this.fail) throw StateError('read');
    return current;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CharacterCatalog catalog;
  final out = Platform.environment['LAUNCH_PREVIEW'];
  setUpAll(() async {
    catalog = CharacterCatalog(
      jsonMap(
        jsonDecode(await rootBundle.loadString('assets/characters.json')),
      ),
    );
    if (Platform.isMacOS) {
      final font = Directory('/System/Library/Fonts').listSync().firstWhere(
        (e) => e.path.contains('角') && e.path.contains(' W3.ttc'),
      );
      final data = ByteData.sublistView(await File(font.path).readAsBytes());
      for (final name in [
        'Roboto',
        'Ahem',
        'CupertinoSystemText',
        'CupertinoSystemDisplay',
        '.SF UI Text',
        '.SF UI Display',
      ]) {
        await (FontLoader(name)..addFont(Future.value(data))).load();
      }
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  Finder key(String k) => find.byKey(ValueKey(k));
  Future<void> capture(WidgetTester t, String file) async {
    if (out == null) return;
    final boundary = t.renderObject<RenderRepaintBoundary>(key('screen'));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$out/$file.png').writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  Future<void> decode(WidgetTester t, String name) async {
    await t.pump();
    await t.pump();
    final item = key(name);
    final image = t.widget<Image>(
      name == 'launch-icon'
          ? item
          : find.descendant(of: item, matching: find.byType(Image)),
    );
    final context = t.element(item);
    await t.runAsync(() => precacheImage(image.image, context));
    await t.pump();
    await t.pump();
  }

  Future<void> mount(
    WidgetTester t,
    _Store store, {
    Duration native = Duration.zero,
    bool small = false,
    AssetBundle? bundle,
    Future<bool> Function()? network,
  }) async {
    t.view.devicePixelRatio = 3;
    t.view.physicalSize = small
        ? const Size(960, 1704)
        : const Size(1179, 2556);
    t.view.padding = t.view.viewPadding = const FakeViewPadding(
      top: 177,
      bottom: 102,
    );
    if (small) t.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
      t.view.resetPadding();
      t.view.resetViewPadding();
      t.platformDispatcher.clearTextScaleFactorTestValue();
    });
    await t.runAsync(prepareLaunchIcon);
    await t.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('screen'),
        child: DefaultAssetBundle(
          bundle: bundle ?? rootBundle,
          child: DiaryApp(
            network: network,
            store: store,
            catalog: catalog,
            ads: PreviewAds(store),
            launchElapsed: () => native,
            clock: () => DateTime(2026, 12, 21, 14),
          ),
        ),
      ),
    );
  }

  for (final apple in [true, false]) {
    testWidgets(
      'connection gate accepts offline trial until exact expiry apple=$apple',
      (t) async {
        var now = start;
        final api = Fake(apple)
          ..current = info(
            apple: apple,
            trial: true,
            end: start.add(const Duration(seconds: 20)),
          );
        final history = MemoryHistory();
        Subscription create() => Subscription(
          api,
          sales: true,
          clock: () => now,
          history: history,
          account: () async => 'local',
          uptime: () async => 900000 + now.difference(start).inMilliseconds,
        );
        final seed = create();
        await seed.refresh();
        seed.dispose();
        api.offline = true;
        final original = subscription;
        final plan = create();
        useSubscriptionForTest(plan);
        addTearDown(() {
          plan.dispose();
          useSubscriptionForTest(original);
        });
        final store = _Store()
          ..current = DiaryState(
            settings: DiarySettings({'selectedCharacterId': 'miria'}),
          );
        await mount(t, store, network: () async => false, small: !apple);
        await decode(t, 'home-portrait');
        await t.pump(const Duration(seconds: 2));
        await t.pump();
        expect(key('home-write').hitTestable(), findsOneWidget);
        now = start.add(const Duration(seconds: 20));
        await t.pump(const Duration(seconds: 18));
        await t.pump();
        expect(find.text('再試行'), findsOneWidget);
        expect(
          t.getBottomLeft(find.text('再試行')).dy,
          lessThan(apple ? 818 : 534),
        );
        expect(find.text('無料プラン'), findsOneWidget);
        expect(find.text('プレミアムプラン'), findsOneWidget);
        expect(find.text('最大3日間（72時間）\nオフラインで使えます'), findsOneWidget);
        expect(find.text('再試行').hitTestable(), findsOneWidget);
        expect(t.takeException(), isNull);
        if (!apple) await capture(t, 'connection-small');
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('manual retry keeps same-day access through a save', (t) async {
    var online = false;
    final store = _Store()
      ..current = DiaryState(
        settings: DiarySettings({'selectedCharacterId': 'miria'}),
      );
    await mount(t, store, network: () async => online);
    await decode(t, 'home-portrait');
    await t.pump(const Duration(seconds: 2));
    await t.pump();
    expect(find.text('再試行'), findsOneWidget);
    expect(key('home-write').hitTestable(), findsNothing);
    await capture(t, 'connection');
    online = true;
    await t.tap(find.text('再試行'));
    await t.pumpAndSettle();
    await t.tap(key('home-write'));
    await t.pumpAndSettle();
    await t.tap(find.text('この点数で次へ'));
    await t.pumpAndSettle();
    online = false;
    await t.pump(const Duration(seconds: 31));
    await t.pump();
    expect(find.text('再試行'), findsNothing);
    store.fail = true;
    await t.tap(find.text('日記は書かない'));
    await t.pumpAndSettle();
    expect(find.text('もう一度保存する'), findsOneWidget);
    expect(store.state.drafts['2026-12-21'], isNull);
    expect(store.attempts.single.score, 50);
    store.fail = false;
    await t.tap(find.text('もう一度保存する'));
    await t.pumpAndSettle();
    expect(identical(store.attempts.first, store.attempts.last), true);
    expect(store.state.entries['2026-12-21']!.content, '');
    expect(find.text('再試行'), findsNothing);
    await t.pump(const Duration(seconds: 11));
    await t.pumpAndSettle();
    expect(find.text('再試行'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'automatic confirmation owns startup until skip and portrait readiness',
    (t) async {
      final store = _Store()..firstLaunch = true;
      store.current = DiaryState(
        revision: 1,
        settings: DiarySettings({
          backupKey: {
            'folder': 'demo',
            'current': 'b',
            'saved': 'a',
            'bytes': 1024,
          },
        }),
      );
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final policy = Completer<Map<String, bool>>();
      messenger.setMockMethodCallHandler(backupChannel, (call) async {
        if (call.method == 'policy') return policy.future;
        expect(call.method, isNot('write'));
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(backupChannel, null),
      );
      await mount(t, store);
      void hidden() {
        for (final name in [
          'home-portrait',
          'home-write',
          'diary-banner-slot',
        ]) {
          expect(find.byKey(ValueKey(name), skipOffstage: false), findsNothing);
        }
        expect(find.byType(DiaryNavigation, skipOffstage: false), findsNothing);
        expect(find.text('日記を引き継ぎますか？'), findsNothing);
      }

      await t.pump();
      await t.pump();
      await t.pump(const Duration(milliseconds: 1999));
      expect(key('launch-icon'), findsOneWidget);
      hidden();
      await t.pump(const Duration(milliseconds: 1));
      await t.pump();
      expect(key('launch-icon'), findsNothing);
      hidden();
      policy.complete({'protected': true, 'saved': true});
      for (var frame = 0; frame < 20; frame++) {
        await t.pump(const Duration(milliseconds: 16));
        hidden();
      }
      await t.tap(find.text('今回はしない'));
      await decode(t, 'home-portrait');
      await t.pumpAndSettle();
      expect(key('home-write').hitTestable(), findsOneWidget);
      expect(backupDue(store.state), isTrue);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('native artwork time counts toward the two seconds', (t) async {
    await mount(t, _Store(), native: const Duration(milliseconds: 1300));
    await decode(t, 'home-portrait');
    await t.pump(const Duration(milliseconds: 699));
    expect(key('launch-icon'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 1));
    await t.pump();
    expect(key('launch-icon'), findsNothing);
    expect(key('home-write').hitTestable(), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('long native preparation adds no extra hold', (t) async {
    await mount(t, _Store(), native: const Duration(seconds: 3));
    await decode(t, 'home-portrait');
    await t.pump();
    expect(key('launch-icon'), findsNothing);
    expect(key('home-write').hitTestable(), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('painted icon directly reveals selected home after two seconds', (
    t,
  ) async {
    final store = _Store()
      ..current = DiaryState(
        settings: DiarySettings({'selectedCharacterId': 'miria'}),
      );
    final original = store.current.settings.stored;
    await mount(t, store);
    expect(key('launch-icon'), findsOneWidget);
    expect(t.getSize(key('launch-icon')), const Size.square(393));
    final icon = t.getRect(key('launch-icon'));
    expect(icon.center.dx, 196.5);
    expect(icon.top, greaterThanOrEqualTo(59));
    expect(icon.top, 108);
    expect(icon.bottom, 501);
    expect(
      t
          .widget<RawImage>(
            find.descendant(
              of: key('launch-icon'),
              matching: find.byType(RawImage),
            ),
          )
          .image,
      isNotNull,
    );
    await capture(t, '01-icon');
    await decode(t, 'home-portrait');
    await t.pump(const Duration(milliseconds: 1999));
    expect(key('launch-icon'), findsOneWidget);
    expect(key('launch-portrait'), findsNothing);
    expect(key('launch-comment'), findsNothing);
    expect(key('launch-spinner'), findsNothing);
    expect(key('home-write').hitTestable(), findsNothing);
    await t.pump(const Duration(milliseconds: 1));
    await t.pump();
    expect(key('launch-icon'), findsNothing);
    expect(
      icon.bottom,
      closeTo(t.getRect(key('home-comment')).bottom + 18, .01),
    );
    expect(t.widget<CharacterPortrait>(key('home-portrait')).id, 'miria');
    expect(
      t.widget<CharacterPortrait>(key('home-portrait')).expression,
      'normal',
    );
    final line = t.widget<SpeechBubble>(key('home-comment')).text;
    expect(homeLines['miria']![HomeLine.noon], contains(line));
    await capture(t, '03-home');
    await t.pump(const Duration(milliseconds: 1999));
    expect(t.widget<SpeechBubble>(key('home-comment')).text, line);
    await t.pump(const Duration(milliseconds: 1));
    await t.pump();
    expect(
      t.widget<CharacterPortrait>(key('home-portrait')).expression,
      'content',
    );
    expect(store.current.settings.stored, original);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('background time cannot consume the icon hold', (t) async {
    await mount(t, _Store());
    await decode(t, 'home-portrait');
    await t.pump(const Duration(milliseconds: 1500));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump(const Duration(seconds: 8));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    await t.pump(const Duration(milliseconds: 1999));
    expect(key('launch-icon'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 1));
    await t.pump();
    expect(key('launch-icon'), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('portrait stall cannot indefinitely cover a readable diary', (
    t,
  ) async {
    final bundle = _SlowPortraitBundle();
    await mount(t, _Store(), bundle: bundle);
    await decode(t, 'launch-icon');
    await t.pump();
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    expect(bundle.requested, isTrue);
    expect(key('launch-icon'), findsOneWidget);
    expect(key('launch-write'), findsNothing);
    expect(key('home-write').hitTestable(), findsNothing);
    await t.pump(const Duration(milliseconds: 2999));
    expect(key('launch-icon'), findsOneWidget);
    await t.pump(const Duration(milliseconds: 1));
    await t.pump();
    await t.pump();
    expect(key('launch-icon'), findsNothing);
    expect(key('home-write').hitTestable(), findsOneWidget);
    final button = t.getRect(key('home-write'));
    bundle.gate.complete();
    await decode(t, 'home-portrait');
    expect(t.getRect(key('home-write')), button);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'slow diary read keeps the icon and reveals home as soon as ready',
    (t) async {
      final store = _Store()..gate = Completer<void>();
      await mount(t, store, small: true);
      await t.pump(const Duration(milliseconds: 200));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump(const Duration(seconds: 2));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      await t.pump(const Duration(seconds: 4));
      expect(key('launch-icon'), findsOneWidget);
      expect(key('home-portrait'), findsNothing);
      store.gate!.complete();
      await t.pump();
      await t.pump();
      await decode(t, 'home-portrait');
      await t.pump();
      expect(key('launch-spinner'), findsNothing);
      expect(key('home-write').hitTestable(), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final apple in [true, false]) {
    for (final scenario in [
      'paid',
      'free',
      'expired',
      'storeUnavailable',
      'cached',
      'slowHistory',
      'stale',
      'late',
      'fast',
    ]) {
      testWidgets('first frame membership $scenario apple=$apple', (t) async {
        final original = subscription;
        final history = _DelayedHistory();
        Subscription session(Fake api) => Subscription(
          api,
          sales: true,
          clock: () => start,
          history: history,
          account: () async => 'same-user',
          uptime: () async => 900000,
        );
        if (['cached', 'stale', 'slowHistory'].contains(scenario)) {
          final seed = session(Fake(apple)..current = info(apple: apple));
          await seed.refresh();
          expect(seed.active, isTrue);
          seed.dispose();
          if (scenario == 'slowHistory') history.gate = Completer<void>();
          if (scenario == 'stale') {
            final old = jsonDecode(history.value!) as Map<String, dynamic>;
            old['observed'] = start
                .subtract(const Duration(hours: 73))
                .toIso8601String();
            history.value = jsonEncode(old);
          }
        }
        final api = DelayedStore(apple)
          ..offline = ['storeUnavailable', 'cached', 'stale'].contains(scenario)
          ..current = info(
            apple: apple,
            paid: !['free', 'expired'].contains(scenario),
            end: scenario == 'expired'
                ? start.subtract(const Duration(hours: 1))
                : null,
          );
        final sub = session(api);
        useSubscriptionForTest(sub);
        addTearDown(() {
          sub.dispose();
          useSubscriptionForTest(original);
        });
        final store = _Store()
          ..current = DiaryState(
            settings: DiarySettings({'selectedCharacterId': 'miria'}),
          );
        await mount(
          t,
          store,
          native: apple ? const Duration(milliseconds: 1300) : Duration.zero,
        );
        await decode(t, 'home-portrait');
        List<Rect> positions() => [
          for (final name in ['home-portrait', 'home-comment', 'home-write'])
            t.getRect(key(name)),
          t.getRect(find.byType(DiaryNavigation)),
        ];
        final behind = positions();
        expect(behind.first.height, scenario == 'cached' ? 361 : 286);
        final frames = <List<Rect>>[];
        var sampling = true;
        addTearDown(() => sampling = false);
        void sample(Duration _) {
          if (!sampling) return;
          expect(key('launch-write'), findsNothing);
          expect(
            find.byWidgetPredicate((w) => w is ProgressIndicator),
            findsNothing,
          );
          if (key('launch-icon').evaluate().isNotEmpty) {
            expect(key('home-write').hitTestable(), findsNothing);
            expect(
              find.bySemanticsLabel(RegExp('日記を書く|書いた日記を見る')),
              findsNothing,
            );
          }
          if (key('launch-icon').evaluate().isEmpty &&
              key('home-write').hitTestable().evaluate().isNotEmpty) {
            frames.add(positions());
          }
          t.binding.addPostFrameCallback(sample);
        }

        t.binding.addPostFrameCallback(sample);
        if (scenario == 'fast') {
          api.gate.complete();
          await decode(t, 'home-portrait');
        }
        await t.pump(Duration(milliseconds: apple ? 699 : 1999));
        expect(key('launch-icon'), findsOneWidget);
        await t.pump(const Duration(milliseconds: 1));
        await t.pump();
        final visible = key('home-write').hitTestable().evaluate().isNotEmpty;
        final first = positions();
        expect(visible, isTrue);
        expect(key('launch-write'), findsNothing);
        expect(key('launch-icon'), findsNothing);
        if (scenario == 'late') {
          await t.pump(const Duration(seconds: 4));
          expect(key('home-write').hitTestable(), findsOneWidget);
          expect(sub.suppressAds, isTrue);
        }
        if (scenario == 'slowHistory') {
          history.gate!.complete();
          await decode(t, 'home-portrait');
          await t.pump();
          expect(sub.active, isTrue);
          expect(sub.checked, isFalse);
          expect(key('home-write').hitTestable(), findsOneWidget);
        }
        if (!api.gate.isCompleted) api.gate.complete();
        await decode(t, 'home-portrait');
        await t.pump();
        await t.pump();
        final after = positions();

        expect(key('launch-icon'), findsNothing);
        expect(key('home-write').hitTestable(), findsOneWidget);
        final paid = [
          'paid',
          'cached',
          'slowHistory',
          'fast',
          'late',
        ].contains(scenario);
        expect(sub.active, paid);
        if (paid || scenario == 'storeUnavailable') {
          expect(sub.suppressAds, isTrue);
        }
        if (scenario == 'free') expect(sub.freeForAds, isTrue);
        expect(after, first);
        expect(key('diary-banner-slot'), paid ? findsNothing : findsOneWidget);
        expect(
          after.first.height,
          ['cached', 'fast'].contains(scenario) ? 361 : 286,
        );
        expect(
          after.last.top,
          ['cached', 'fast'].contains(scenario) ? 738 : 663,
        );
        for (final ms in [16, 16, 100, 300, 1600, 300]) {
          await t.pump(Duration(milliseconds: ms));
          expect(positions(), after);
        }
        sampling = false;
        expect(frames, isNotEmpty);
        expect(frames, everyElement(equals(after)));
        debugPrint(
          'FRAME $scenario apple=$apple visibleAtHold=$visible samples=${frames.length} firstVisible=${frames.first} last=${frames.last}',
        );
        if (scenario == 'late') {
          await t.tap(find.text('カレンダー'));
          await t.pumpAndSettle();
          await t.tap(find.text('ホーム'));
          await t.pumpAndSettle();
          expect(positions().first.height, 361);
          expect(positions().last.top, 738);
        }
        await t.pumpWidget(const SizedBox());
      });
    }
    testWidgets('membership resolves during diary migration apple=$apple', (
      t,
    ) async {
      final original = subscription;
      final api = DelayedStore(apple)..current = info(apple: apple);
      final sub = Subscription(api, sales: true, clock: () => start);
      useSubscriptionForTest(sub);
      addTearDown(() {
        sub.dispose();
        useSubscriptionForTest(original);
      });
      final store = _Store()..gate = Completer<void>();
      await mount(t, store);
      await t.pump();
      expect(sub.busy, isTrue);
      expect(key('home-portrait'), findsNothing);
      api.gate.complete();
      await t.pump();
      expect(sub.active, isTrue);
      store.gate!.complete();
      await decode(t, 'home-portrait');
      await t.pump(const Duration(seconds: 2));
      await t.pump();
      expect(key('launch-icon'), findsNothing);
      expect(t.getRect(key('home-portrait')).height, 361);
      expect(key('diary-banner-slot'), findsNothing);
      await t.pumpWidget(const SizedBox());
    });
    testWidgets('unavailable offers never hold the diary home apple=$apple', (
      t,
    ) async {
      final original = subscription;
      final api = Fake(apple)..quoteGate = Completer<void>();
      final session = Subscription(api, sales: true, clock: () => start);
      useSubscriptionForTest(session);
      addTearDown(() {
        session.dispose();
        useSubscriptionForTest(original);
      });
      final store = _Store()
        ..current = DiaryState(
          settings: DiarySettings({
            'selectedCharacterId': 'kaito',
            'scoreInputMethod': 'manual',
          }),
        );
      await mount(t, store);
      await decode(t, 'home-portrait');
      await t.pump(const Duration(milliseconds: 2001));
      await t.pump();
      expect(key('home-write').hitTestable(), findsOneWidget);
      expect(session.busy, isTrue);
      await t.tap(key('home-write'));
      await t.pump(const Duration(seconds: 9));
      await t.pumpAndSettle();
      expect(key('home-write').hitTestable(), findsNothing);
      expect(session.checked, isTrue);
      expect(session.canBuy, isFalse);
      api.quoteGate!.complete();
      await t.pump();
      expect(session.quote, isNull);
      await t.pumpWidget(const SizedBox());
    });
    testWidgets('delayed paid response apple=$apple', (t) async {
      final original = subscription;
      final api = DelayedStore(apple)..current = info(apple: apple);
      final session = Subscription(api, sales: true, clock: () => start);
      useSubscriptionForTest(session);
      addTearDown(() {
        session.dispose();
        useSubscriptionForTest(original);
      });
      final store = _Store()
        ..current = DiaryState(
          settings: DiarySettings({'selectedCharacterId': 'kaito'}),
        );
      await mount(t, store, small: !apple);
      final icon = t.getRect(key('launch-icon'));
      expect(icon.left, 0);
      expect(icon.top, greaterThanOrEqualTo(59));
      expect(icon.bottom, apple ? 501 : 379);
      await capture(t, apple ? 'full-width' : 'small-width');
      expect(icon.size, Size.square(apple ? 393 : 320));
      await t.pump(const Duration(milliseconds: 1999));
      expect(key('launch-icon'), findsOneWidget);
      expect(key('home-write').hitTestable(), findsNothing);
      expect(key('launch-write'), findsNothing);
      await t.pump(const Duration(milliseconds: 1));
      await t.pump();
      expect(key('home-portrait'), findsNothing);
      expect(key('launch-icon'), findsNothing);
      expect(key('home-write').hitTestable(), findsOneWidget);
      final button = t.getRect(key('home-write'));
      final nav = t.getRect(find.byType(DiaryNavigation));
      final book = find.byIcon(Icons.menu_book_rounded);
      final hint = find.text(apple ? '点数だけでも日記を残せます' : '点数だけでも\n日記を残せます');
      expect(hint, findsOneWidget);
      if (apple) {
        expect(
          t.getBottomLeft(book).dy,
          lessThanOrEqualTo(t.getTopLeft(hint).dy),
        );
      } else {
        expect(book, findsNothing);
      }
      await capture(t, apple ? 'pending-ios' : 'pending-small');
      expect(key('diary-banner-slot'), findsOneWidget);
      api.gate.complete();
      await t.pump();
      await t.pump();
      await decode(t, 'home-portrait');
      await t.pump();
      expect(key('launch-icon'), findsNothing);
      expect(key('diary-banner-slot'), findsNothing);
      final initial = t.getRect(key('home-portrait'));
      if (apple) expect(initial.height, 286);
      expect(t.getRect(key('home-write')), button);
      expect(t.getRect(find.byType(DiaryNavigation)), nav);
      await capture(t, apple ? 'resolved-ios' : 'resolved-small');
      await t.pump(const Duration(seconds: 2));
      expect(t.getRect(key('home-portrait')), initial);
      expect(t.widget<CharacterPortrait>(key('home-portrait')).id, 'kaito');
      expect(t.widget<SpeechBubble>(key('home-comment')).name, 'カイト');
      await t.pumpWidget(const SizedBox());
    });
  }
  for (final apple in [true, false]) {
    testWidgets(
      'saved diary remains available during verification apple=$apple',
      (t) async {
        final original = subscription;
        final api = DelayedStore(apple)..current = info(apple: apple);
        final session = Subscription(api, sales: true, clock: () => start);
        useSubscriptionForTest(session);
        addTearDown(() {
          session.dispose();
          useSubscriptionForTest(original);
        });
        const date = '2026-12-21';
        final entry = diary(date);
        final store = _Store()
          ..current = DiaryState(
            settings: DiarySettings({'selectedCharacterId': 'kaito'}),
            entries: {date: entry},
          );
        await mount(
          t,
          store,
          native: apple ? const Duration(milliseconds: 1300) : Duration.zero,
        );
        await t.pump();
        await t.pump(Duration(milliseconds: apple ? 699 : 1999));
        expect(key('launch-icon'), findsOneWidget);
        expect(key('launch-write'), findsNothing);
        expect(find.bySemanticsLabel(RegExp('日記を書く|書いた日記を見る')), findsNothing);
        expect(key('home-write').hitTestable(), findsNothing);
        await t.tapAt(const Offset(196.5, 659.5));
        await t.pump();
        expect(key('launch-icon'), findsOneWidget);
        await t.pump(const Duration(milliseconds: 1));
        for (var frame = 0; frame < 6; frame++) {
          expect(key('launch-write'), findsNothing);
          expect(key('launch-icon'), findsNothing);
          expect(
            find.byWidgetPredicate((w) => w is ProgressIndicator),
            findsNothing,
          );
          expect(key('home-portrait'), findsNothing);
          expect(key('home-write').hitTestable(), findsOneWidget);
          expect(find.bySemanticsLabel('書いた日記を見る'), findsOneWidget);
          await t.pump(const Duration(milliseconds: 16));
        }
        await t.tap(key('home-write'));
        await t.pumpAndSettle();
        expect(key('home-write'), findsNothing);
        expect(session.busy, isTrue);
        expect(store.state.entries[date], same(entry));
        api.gate.complete();
        await t.pumpAndSettle();
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  for (final scenario in [
    'late',
    'paid',
    'free',
    'storeUnavailable',
    'small',
    'migrated',
    'dismissed',
  ]) {
    testWidgets('fresh restore geometry $scenario', (t) async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(promptChannel, (call) async => false);
      addTearDown(
        () => messenger.setMockMethodCallHandler(promptChannel, null),
      );
      final original = subscription;
      final api = DelayedStore(true)
        ..offline = scenario == 'storeUnavailable'
        ..current = info(paid: scenario != 'free');
      final session = Subscription(
        api,
        sales: true,
        clock: () => start,
        history: MemoryHistory(),
        account: () async => 'same-user',
        uptime: () async => 900000,
      );
      useSubscriptionForTest(session);
      addTearDown(() {
        session.dispose();
        useSubscriptionForTest(original);
      });
      final store = _Store()..firstLaunch = true;
      if (scenario != 'migrated') {
        store.current = DiaryState(revision: 1);
      } else {
        store.current = DiaryState(
          revision: 1,
          entries: {'2026-12-21': diary('2026-12-21')},
        );
      }
      final small = scenario == 'small';
      if (scenario == 'paid') api.gate.complete();
      await mount(t, store, small: small);
      final offer = scenario != 'migrated';
      void hidden() {
        expect(key('home-portrait'), findsNothing);
        expect(key('home-write'), findsNothing);
        expect(key('diary-banner-slot'), findsNothing);
        expect(find.byType(NavigationBar), findsNothing);
      }

      if (offer) {
        await t.pump();
        await t.pump();
        hidden();
      } else {
        await decode(t, 'home-portrait');
      }
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      final dialog = find.text('日記を引き継ぎますか？');
      final no = find.text('新しく始める');
      final yes = find.text('引き継ぐ');
      expect(dialog, offer ? findsOneWidget : findsNothing);
      expect(key('launch-icon'), findsNothing);
      if (offer) {
        hidden();
        await capture(t, 'restore-$scenario');
        expect(no.hitTestable(), findsOneWidget);
        expect(yes.hitTestable(), findsOneWidget);
        expect(key('restore-explanation'), findsOneWidget);
      }
      final choosing = offer && scenario != 'dismissed';
      if (scenario == 'dismissed') {
        await t.tap(no);
        await decode(t, 'home-portrait');
        await t.pumpAndSettle();
        expect(key('home-write').hitTestable(), findsOneWidget);
      }
      if (!api.gate.isCompleted) {
        expect(session.active, isFalse);
        expect(session.suppressAds, isTrue);
        api.gate.complete();
        for (var frame = 0; frame < 18; frame++) {
          await t.pump(const Duration(milliseconds: 16));
          if (choosing) hidden();
        }
        await t.pumpAndSettle();
      }
      final paid = !['free', 'storeUnavailable'].contains(scenario);
      expect(session.active, paid);
      if (scenario == 'storeUnavailable') expect(session.suppressAds, isTrue);
      if (choosing) {
        hidden();
        await t.tap(no);
        await t.pump();
        expect(key('home-write').hitTestable(), findsNothing);
      }
      await decode(t, 'home-portrait');
      await t.pumpAndSettle();
      expect(key('diary-banner-slot'), paid ? findsNothing : findsOneWidget);
      await capture(t, 'home-$scenario');
      if (!small) {
        expect(
          t.getRect(key('home-portrait')).height,
          paid && choosing ? 361 : 286,
        );
      }
      expect(key('home-write').hitTestable(), findsOneWidget);
      await t.pumpWidget(const SizedBox());
      store.firstLaunch = false;
      await mount(t, store, small: small);
      await decode(t, 'home-portrait');
      await t.pump(const Duration(seconds: 2));
      await t.pumpAndSettle();
      expect(dialog, findsNothing);
      if (!small) {
        expect(t.getRect(key('home-portrait')).height, paid ? 361 : 286);
      }
      await t.pumpWidget(const SizedBox());
    });
  }
  for (final (selected, prefs, paid, id) in [
    ('miria', true, null, 'miria'),
    ('miria', false, null, 'leon'),
    ('serina', true, false, 'miria'),
    ('serina', true, true, 'serina'),
    ('nyao', true, false, 'miria'),
    ('kaito', true, false, 'leon'),
  ]) {
    testWidgets(
      'first import retries and reveals only final home $selected prefs=$prefs paid=$paid',
      (t) async {
        final api = DelayedStore(true)..current = info(paid: paid ?? false);
        if (paid != null) {
          final original = subscription;
          final session = Subscription(api, sales: true, clock: () => start);
          useSubscriptionForTest(session);
          addTearDown(() {
            session.dispose();
            useSubscriptionForTest(original);
          });
        }
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        final store = _Store()
          ..firstLaunch = true
          ..current = DiaryState(revision: 1);
        final source = DiaryState(
          revision: 2,
          entries: {'2026-12-21': diary('2026-12-21')},
          settings: DiarySettings({
            'selectedCharacterId': selected,
            'unlockedCharacterIds': [selected],
            'uiTheme': {'version': 1, 'kind': 'dark'},
          }),
        );
        var reads = 0;
        messenger.setMockMethodCallHandler(backupChannel, (call) async {
          if (call.method != 'read') return null;
          if (++reads == 1) return Uint8List(10);
          return wrapPlain(backupBytes(source));
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(backupChannel, null),
        );
        await mount(t, store);
        await t.pump();
        await t.pump();
        await t.pump(const Duration(seconds: 2));
        await t.pumpAndSettle();
        void hidden() {
          expect(key('home-portrait'), findsNothing);
          expect(key('diary-banner-slot'), findsNothing);
          expect(find.byType(NavigationBar), findsNothing);
          expect(store.state.entries, isEmpty);
        }

        await t.tap(find.text('引き継ぐ'));
        await t.pumpAndSettle();
        hidden();
        expect(find.text('新しく始める'), findsOneWidget);
        for (final retry in [false, true]) {
          await t.tap(find.text('引き継ぐ'));
          for (
            var i = 0;
            i < 100 && find.text('復元する').evaluate().isEmpty;
            i++
          ) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 10)),
            );
            await t.pump(const Duration(milliseconds: 16));
            hidden();
          }
          await t.pumpAndSettle();
          hidden();
          expect(find.text('復元する'), findsOneWidget);
          if (!retry) {
            await t.tap(find.text('キャンセル'));
            await t.pumpAndSettle();
            hidden();
          }
        }
        if (!prefs) await t.tap(find.text('設定も復元する'));
        await t.pumpAndSettle();
        if (prefs && paid == null) await capture(t, 'import-confirm');
        await t.tap(find.text('復元する'));
        await t.pump();
        if (paid != null) {
          for (var i = 0; i < 20; i++) {
            await t.pump(const Duration(milliseconds: 16));
            expect(key('home-portrait'), findsNothing);
            expect(
              store.state.settings.fields['selectedCharacterId'],
              selected,
            );
            expect(store.state.settings.unlocked, isNot(contains(selected)));
          }
          expect(key('home-write').hitTestable(), findsOneWidget);
          api.gate.complete();
          await t.pumpAndSettle();
        }
        await decode(t, 'home-portrait');
        for (var i = 0; i < 24; i++) {
          await t.pump(const Duration(milliseconds: 16));
          expect(t.widget<CharacterPortrait>(key('home-portrait')).id, id);
          if (key('home-write').hitTestable().evaluate().isNotEmpty) {
            expect(
              Theme.of(t.element(key('home-write'))).brightness,
              prefs ? Brightness.dark : Brightness.light,
            );
          }
        }
        expect(key('home-write').hitTestable(), findsOneWidget);
        expect(store.state.entries.length, 1);
        if (prefs && paid == null) await capture(t, 'import-home');
        await t.pumpWidget(const SizedBox());
        final reopened = _Store()
          ..current = DiaryState.fromJson(
            jsonMap(jsonDecode(jsonEncode(store.state.toJson()))),
          );
        await mount(t, reopened);
        await decode(t, 'home-portrait');
        await t.pump(const Duration(seconds: 2));
        await t.pumpAndSettle();
        expect(find.text('日記を引き継ぎますか？'), findsNothing);
        expect(t.widget<CharacterPortrait>(key('home-portrait')).id, id);
        if (prefs) {
          expect(
            reopened.state.settings.fields['selectedCharacterId'],
            selected,
          );
        }
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('first launch offers restore only after the cover', (t) async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var ready = 0;
    messenger.setMockMethodCallHandler(promptChannel, (call) async {
      if (call.method == 'ready') ready++;
      return false;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(promptChannel, null));
    final store = _Store()
      ..firstLaunch = true
      ..current = DiaryState(revision: 1);
    await mount(t, store);
    await t.pump();
    await t.pump();
    expect(key('home-portrait'), findsNothing);
    expect(ready, 0);
    expect(find.text('日記を引き継ぎますか？'), findsNothing);
    await t.pump(const Duration(milliseconds: 2000));
    await t.pumpAndSettle();
    expect(ready, 0);
    expect(find.text('日記を引き継ぎますか？'), findsOneWidget);
    await t.tap(find.text('新しく始める'));
    await t.pumpAndSettle();
    await decode(t, 'home-portrait');
    await t.pumpAndSettle();
    expect(ready, 1);
    expect(key('home-write').hitTestable(), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('slow store allows writing without waiting for a purchase', (
    t,
  ) async {
    final original = subscription;
    final api = DelayedStore(true)..offline = true;
    final session = Subscription(api, sales: true, clock: () => start);
    useSubscriptionForTest(session);
    addTearDown(() {
      session.dispose();
      useSubscriptionForTest(original);
    });
    final store = _Store()
      ..current = DiaryState(
        settings: DiarySettings({
          'selectedCharacterId': 'kaito',
          'scoreInputMethod': 'manual',
        }),
      );
    await mount(t, store);
    await t.pump();
    await t.pump(const Duration(seconds: 2));
    await t.pump();
    expect(key('home-write').hitTestable(), findsOneWidget);
    expect(key('launch-write'), findsNothing);
    await t.tap(key('home-write'));
    await t.pumpAndSettle();
    expect(key('launch-spinner'), findsNothing);
    expect(key('home-write'), findsNothing);
    expect(session.busy, isTrue);
    expect(session.active, isFalse);
    expect(store.state.settings.fields['selectedCharacterId'], 'kaito');
    api.gate.complete();
    await t.pumpAndSettle();
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('read errors still allow retry', (t) async {
    final store = _Store()..fail = true;
    await mount(t, store);
    await t.pump();
    expect(find.text('もう一度確認する'), findsOneWidget);
    store.fail = false;
    await t.tap(find.text('もう一度確認する'));
    await t.pumpAndSettle();
    expect(key('home-write').hitTestable(), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });
}
