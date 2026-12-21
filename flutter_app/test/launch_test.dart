import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide Fake;
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/launch_lines.dart';
import 'package:oshaberi_nikki/domain/home_speech.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/services/subscription.dart';
import 'package:oshaberi_nikki/services/diary_prompts.dart';
import 'package:oshaberi_nikki/ui/app.dart';

import 'billing_fixture.dart' show Fake, info, start;
import 'editor_test.dart' show MemoryStore;
import 'theme_test.dart' show PreviewAds;
import 'startup_character_test.dart' show DelayedStore;

class _Store extends MemoryStore {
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

  Future<void> showIntroduction(WidgetTester t) async {
    await decode(t, 'launch-portrait');
    await t.pump(const Duration(milliseconds: 1999));
    expect(key('launch-icon'), findsOneWidget);
    expect(key('launch-spinner'), findsNothing);
    await t.pump(const Duration(milliseconds: 1));
    await t.pump();
    expect(key('launch-spinner'), findsOneWidget);
  }

  Future<void> mount(
    WidgetTester t,
    _Store store, {
    String id = 'kaito',
    bool small = false,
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
        child: DiaryApp(
          store: store,
          catalog: catalog,
          ads: PreviewAds(store),
          launchId: id,
          clock: () => DateTime(2026, 12, 21, 14),
        ),
      ),
    );
  }

  test('one unique introduction per catalog entry', () {
    expect(
      launchLines.keys.toSet(),
      catalog.characters.map((c) => c['id']).toSet(),
    );
    expect(launchLines.values.toSet(), hasLength(52));
    final rng = Random(42);
    expect({
      for (int i = 0; i < 1500; i++) randomIntroduction(rng),
    }, launchLines.keys.toSet());
    for (final text in launchLines.values) {
      expect(text.split('\n'), hasLength(2));
      for (final line in text.split('\n')) {
        expect(line.characters.length, inInclusiveRange(1, 18));
        expect(line, isNot(matches(RegExp('[、。，,.]|[！？].'))));
      }
    }
  });
  testWidgets('all 52 scripts fit the real compact bubble with enlarged text', (
    t,
  ) async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    for (final entry in launchLines.entries) {
      expect(
        manifest.listAssets(),
        contains(characterPortraitAsset(catalog, entry.key, 'normal')),
      );
      await t.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
            child: Center(
              child: SizedBox(
                width: 288,
                height: 130,
                child: SpeechBubble(
                  compact: true,
                  name: catalog.name(entry.key),
                  text: entry.value,
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text(entry.value), findsOneWidget);
      expect(find.text(catalog.name(entry.key)), findsOneWidget);
      expect(t.takeException(), isNull);
    }
  });

  testWidgets(
    'painted icon and introduction for two seconds each then a fresh home greeting',
    (t) async {
      final store = _Store()
        ..current = DiaryState(
          settings: DiarySettings({'selectedCharacterId': 'miria'}),
        );
      final original = store.current.settings.stored;
      await mount(t, store);
      expect(key('launch-icon'), findsOneWidget);
      expect(t.getSize(key('launch-icon')).width, 369);
      final icon = t.getRect(key('launch-icon'));
      expect(icon.center.dx, 196.5);
      expect(icon.top, greaterThanOrEqualTo(59));
      expect(icon.bottom, 493);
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
      await showIntroduction(t);
      await decode(t, 'home-portrait');
      expect(key('launch-icon'), findsNothing);
      expect(key('launch-spinner'), findsOneWidget);
      final rect = t.getRect(key('launch-portrait'));
      final bubble = t.getRect(key('launch-comment'));
      expect(icon.bottom, closeTo(bubble.bottom, .01));
      expect(t.widget<SpeechBubble>(key('launch-comment')).name, 'カイト');
      expect(
        t.widget<SpeechBubble>(key('launch-comment')).text,
        launchLines['kaito'],
      );
      final spinner = t.getRect(key('launch-spinner'));
      expect(spinner.size, const Size.square(56));
      expect(spinner.center.dx, 196.5);
      expect(spinner.center.dy, closeTo((bubble.bottom + 818) / 2, .01));
      expect(key('home-write').hitTestable(), findsNothing);
      await t.pump(const Duration(milliseconds: 1999));
      await capture(t, '02-introduction');
      expect(key('launch-spinner'), findsOneWidget);
      await t.pump(const Duration(milliseconds: 1));
      await t.pump();
      expect(key('launch-spinner'), findsNothing);
      expect(t.getRect(key('home-portrait')), rect);
      expect(t.getRect(key('home-comment')), bubble);
      expect(t.widget<CharacterPortrait>(key('home-portrait')).id, 'miria');
      expect(
        t.widget<CharacterPortrait>(key('home-portrait')).expression,
        'normal',
      );
      final line = t.widget<SpeechBubble>(key('home-comment')).text;
      expect(homeLines['miria']![HomeLine.noon], contains(line));
      await capture(t, '03-home');
      await t.pump(const Duration(milliseconds: 999));
      expect(t.widget<SpeechBubble>(key('home-comment')).text, line);
      await t.pump(const Duration(milliseconds: 1));
      await t.pump();
      expect(
        t.widget<CharacterPortrait>(key('home-portrait')).expression,
        'content',
      );
      expect(store.current.settings.stored, original);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('background time cannot consume the icon hold', (t) async {
    await mount(t, _Store());
    await decode(t, 'launch-portrait');
    await t.pump(const Duration(milliseconds: 1500));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump(const Duration(seconds: 8));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    await showIntroduction(t);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'slow diary read and resume retain the cameo without a second wait',
    (t) async {
      final store = _Store()..gate = Completer<void>();
      await mount(t, store, id: 'ren', small: true);
      await showIntroduction(t);
      await t.pump(const Duration(milliseconds: 200));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump(const Duration(seconds: 2));
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      await t.pump(const Duration(seconds: 4));
      expect(t.widget<CharacterPortrait>(key('launch-portrait')).id, 'ren');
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
      await showIntroduction(t);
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
      await mount(t, store, id: 'sakura', small: !apple);
      final icon = t.getRect(key('launch-icon'));
      expect(icon.left, 12);
      expect(icon.top, greaterThanOrEqualTo(59));
      expect(icon.bottom, lessThanOrEqualTo(apple ? 818 : 534));
      expect(icon.size, Size.square(apple ? 369 : 296));
      await showIntroduction(t);
      await t.pump(const Duration(seconds: 4));
      expect(key('home-portrait'), findsNothing);
      expect(key('launch-write').hitTestable(), findsOneWidget);
      expect(
        t.getRect(key('launch-write')).bottom,
        lessThanOrEqualTo(apple ? 818 : 534),
      );
      expect(
        t.getRect(key('launch-spinner')).top,
        greaterThan(t.getRect(key('launch-comment')).bottom),
      );
      expect(
        t.getRect(key('launch-spinner')).bottom,
        lessThan(t.getRect(key('launch-write')).top),
      );
      expect(t.widget<SpeechBubble>(key('launch-comment')).name, 'さくら');
      api.gate.complete();
      await t.pump();
      await t.pump();
      await decode(t, 'home-portrait');
      await t.pump();
      expect(key('launch-spinner'), findsNothing);
      expect(t.widget<CharacterPortrait>(key('home-portrait')).id, 'kaito');
      expect(t.widget<SpeechBubble>(key('home-comment')).name, 'カイト');
      await t.pumpWidget(const SizedBox());
    });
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
    await showIntroduction(t);
    await decode(t, 'home-portrait');
    expect(ready, 0);
    expect(find.text('日記を引き継ぎますか？'), findsNothing);
    await t.pump(const Duration(milliseconds: 2000));
    await t.pumpAndSettle();
    expect(ready, 1);
    expect(find.text('日記を引き継ぎますか？'), findsOneWidget);
    await t.tap(find.text('新しく始める'));
    await t.pumpAndSettle();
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
    await mount(t, store, id: 'sakura');
    await showIntroduction(t);
    await t.pump(const Duration(seconds: 4));
    await t.tap(key('launch-write'));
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
