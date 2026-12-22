import 'billing_fixture.dart' show verifiedMembership;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'package:google_mobile_ads/src/ad_instance_manager.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/ui/input_modal.dart';
import 'package:oshaberi_nikki/ui/theme.dart';
import 'package:oshaberi_nikki/services/ads.dart';

import 'editor_test.dart' show MemoryStore;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const voice = MethodChannel('com.daitaina.oshaberi/voice');
  late CharacterCatalog catalog;
  final tokens = <String>[], loads = <int>[];
  final keyboardFixture = ValueNotifier<double>(0);
  String finalText = '';
  Completer<bool>? permission;
  Future<void> event(
    String token,
    String text, {
    bool done = false,
    bool ready = false,
  }) async {
    final complete = Completer<void>();
    messenger.handlePlatformMessage(
      voice.name,
      voice.codec.encodeMethodCall(
        MethodCall('event', {
          'token': token,
          'text': text,
          'done': done,
          'final': done,
          'ready': ready,
        }),
      ),
      (_) => complete.complete(),
    );
    await complete.future;
  }

  setUpAll(() async {
    catalog = CharacterCatalog(
      jsonMap(
        jsonDecode(await rootBundle.loadString('assets/characters.json')),
      ),
    );
    if (Platform.isMacOS) {
      final file = Directory('/System/Library/Fonts').listSync().firstWhere(
        (f) => f.path.contains(' W3.ttc') && f.path.contains('\u89d2'),
      );
      final bytes = await File(file.path).readAsBytes();
      await (FontLoader(
        'Roboto',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  setUp(() {
    tokens.clear();
    loads.clear();
    finalText = '';
    permission = null;
    messenger.setMockMethodCallHandler(voice, (call) async {
      final token = (call.arguments as Map)['token'] as String;
      if (call.method == 'start') {
        tokens.add(token);
        return permission?.future ?? true;
      }
      if (call.method == 'stop') await event(token, finalText, done: true);
      return null;
    });
    messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
      if (call.method == 'MobileAds#initialize') {
        return InitializationStatus({});
      }
      if (call.method == 'loadInterstitialAd') {
        throw PlatformException(code: 'qa_unavailable');
      }
      if (call.method == 'loadBannerAd') {
        loads.add((call.arguments as Map)['adId'] as int);
      }
      return null;
    });
    messenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      (_) async => null,
    );
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(voice, null);
    messenger.setMockMethodCallHandler(instanceManager.channel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
  });
  Future<MemoryStore> mount(
    WidgetTester t, {
    String baseline = '',
    Size size = const Size(390, 844),
    double scale = 1,
  }) async {
    t.view.physicalSize = size * 2;
    t.view.devicePixelRatio = 2;
    t.view.padding = const FakeViewPadding(top: 48, bottom: 68);
    t.view.viewPadding = const FakeViewPadding(top: 48, bottom: 68);
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPadding);
    addTearDown(t.view.resetViewPadding);
    addTearDown(t.view.resetViewInsets);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    keyboardFixture.value = 0;
    final store = MemoryStore();
    final date = targetDate(DateTime.now());
    store.current = store.current.copy(
      settings: DiarySettings({
        ...store.state.settings.stored,
        'selectedCharacterId': 'miria',
      }),
      drafts: {
        date: {
          'targetDate': date,
          'phase': 'choice',
          'score': '50',
          'content': baseline,
          'characterId': 'miria',
        },
      },
    );
    final theme = DiaryTheme.light;
    await t.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('modal-screen'),
        child: Stack(
          fit: StackFit.expand,
          alignment: Alignment.topLeft,
          children: [
            MaterialApp(
              debugShowCheckedModeBanner: false,
              locale: const Locale('ja'),
              supportedLocales: const [Locale('ja')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              theme: theme.copyWith(
                filledButtonTheme: FilledButtonThemeData(
                  style: theme.filledButtonTheme.style!.copyWith(
                    textStyle: WidgetStatePropertyAll(
                      theme.filledButtonTheme.style!.textStyle!
                          .resolve({})!
                          .copyWith(fontFamily: 'Roboto'),
                    ),
                  ),
                ),
              ),
              home: DiaryShell(
                store: store,
                catalog: catalog,
                ads: DiaryAds(store),
              ),
            ),
            ValueListenableBuilder<double>(
              valueListenable: keyboardFixture,
              builder: (_, height, _) => height == 0
                  ? const SizedBox.shrink()
                  : Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      height: height,
                      child: IgnorePointer(
                        child: Directionality(
                          textDirection: TextDirection.ltr,
                          child: ColoredBox(
                            color: const Color(0xffe4e5e8),
                            child: Center(
                              child: Text(
                                'キーボード領域の確保枠\n実OSキーボードではありません',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontFamily: 'Roboto',
                                  fontSize: 14,
                                  color: Color(0xff55555b),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('home-write')));
    await t.pumpAndSettle();
    return store;
  }

  Future<void> open(WidgetTester t, String mode) async {
    await t.tap(find.byKey(ValueKey('choose-$mode')));
    await t.pumpAndSettle();
  }

  TextField field(WidgetTester t) =>
      t.widget<TextField>(find.byKey(const ValueKey('modal-input')));
  Future<void> capture(WidgetTester t, String name) async {
    final dir = Platform.environment['INPUT_MODAL_QA'];
    if (dir == null) return;
    final portrait = find.byKey(const ValueKey('editor-portrait'));
    final asset = t.widget<Image>(
      find.descendant(of: portrait, matching: find.byType(Image)),
    );
    await t.runAsync(() => precacheImage(asset.image, t.element(portrait)));
    await t.pumpAndSettle();
    final boundary = t.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('modal-screen')),
    );
    await t.runAsync(() async {
      final shot = await boundary.toImage(pixelRatio: 2);
      final bytes = await shot.toByteData(format: ui.ImageByteFormat.png);
      await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
      shot.dispose();
    });
  }

  testWidgets(
    'skip asks before discarding pending manual text and cancel retains it',
    (t) async {
      final store = await mount(t);
      await open(t, 'manual');
      await t.enterText(find.byKey(const ValueKey('modal-input')), '未確定の本文');
      await t.tap(find.byKey(const ValueKey('input-close')));
      await t.pumpAndSettle();
      Future<void> skip() async {
        await t.tap(find.byKey(const ValueKey('skip-content')));
        await t.pumpAndSettle();
      }

      await skip();
      await capture(t, 'pending-confirm');
      expect(store.attempts, isEmpty);
      await t.tap(find.text('キャンセル'));
      await t.pumpAndSettle();
      expect(
        jsonMap(
          store.state.drafts[targetDate(DateTime.now())]!['pendingInput'],
        )['text'],
        '未確定の本文',
      );
      await skip();
      await t.tap(find.text('破棄して保存'));
      await t.pumpAndSettle();
      expect(store.attempts.single.content, '');
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'manual keyboard keeps fixed background and buttons visible; close preserves independent pending text',
    (t) async {
      final store = await mount(t, baseline: '\u5143\u306e\u672c\u6587');
      final portrait = t.getRect(find.byKey(const ValueKey('editor-portrait'))),
          bubble = t.getRect(find.byKey(const ValueKey('editor-comment'))),
          banner = t.getRect(find.byKey(const ValueKey('diary-banner-slot')));
      await open(t, 'manual');
      await t.tapAt(const Offset(8, 40));
      await t.pumpAndSettle();
      expect(find.byType(DiaryInputModal), findsOneWidget);
      t.view.viewInsets = const FakeViewPadding(bottom: 600);
      t.view.padding = const FakeViewPadding(top: 48);
      await t.pumpAndSettle();
      expect(
        t.getRect(find.byKey(const ValueKey('editor-portrait'))),
        portrait,
      );
      expect(t.getRect(find.byKey(const ValueKey('editor-comment'))), bubble);
      expect(
        t.getRect(find.byKey(const ValueKey('diary-banner-slot'))),
        banner,
      );
      expect(
        t
            .widget<IgnorePointer>(
              find.byKey(const ValueKey('diary-background-input-block')),
            )
            .ignoring,
        true,
      );
      expect(
        t
            .widget<ExcludeFocus>(
              find.byKey(const ValueKey('diary-background-focus')),
            )
            .excluding,
        true,
      );
      expect(
        t
            .widget<ExcludeSemantics>(
              find.byKey(const ValueKey('diary-background-semantics')),
            )
            .excluding,
        true,
      );
      expect(
        find.byKey(const ValueKey('nav-action-0')).hitTestable(),
        findsNothing,
      );
      for (final key in ['input-ok', 'input-redo']) {
        expect(
          t.getRect(find.byKey(ValueKey(key))).bottom,
          lessThanOrEqualTo(544),
        );
      }
      await t.enterText(
        find.byKey(const ValueKey('modal-input')),
        '\u307e\u3060\u78ba\u5b9a\u3057\u306a\u3044\n\u65b0\u3057\u3044\u5019\u88dc',
      );
      await t.pump(const Duration(seconds: 1));
      final draft = store.state.drafts[targetDate(DateTime.now())]!;
      expect(draft['content'], '\u5143\u306e\u672c\u6587');
      expect(
        jsonMap(draft['pendingInput'])['text'],
        '\u307e\u3060\u78ba\u5b9a\u3057\u306a\u3044\n\u65b0\u3057\u3044\u5019\u88dc',
      );
      expect(store.attempts, isEmpty);
      await t.tap(find.byKey(const ValueKey('input-close')));
      await t.pumpAndSettle();
      expect(find.byType(DiaryInputModal), findsNothing);
      expect(
        t.widget<DiaryAdBanner>(find.byType(DiaryAdBanner)).visible,
        false,
      );
      t.view.viewInsets = const FakeViewPadding();
      t.view.padding = const FakeViewPadding(top: 48, bottom: 68);
      await t.pumpAndSettle();
      expect(t.widget<DiaryAdBanner>(find.byType(DiaryAdBanner)).visible, true);
      await open(t, 'manual');
      expect(
        field(t).controller!.text,
        '\u307e\u3060\u78ba\u5b9a\u3057\u306a\u3044\n\u65b0\u3057\u3044\u5019\u88dc',
      );
      await t.enterText(find.byKey(const ValueKey('modal-input')), '再開後の変更');
      await t.tap(find.byKey(const ValueKey('input-redo')));
      await t.pumpAndSettle();
      expect(field(t).controller!.text, 'まだ確定しない\n新しい候補');
      await t.tap(find.byKey(const ValueKey('input-close')));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'small keyboard popup exposes OK and redo with a long native editing field',
    (t) async {
      await mount(t, size: const Size(320, 568), scale: 1.3);
      await open(t, 'manual');
      t.view.viewInsets = const FakeViewPadding(bottom: 500);
      t.view.padding = const FakeViewPadding(top: 48);
      await t.pumpAndSettle();
      await t.enterText(
        find.byKey(const ValueKey('modal-input')),
        List.filled(100, '\u9577\u3044\u672c\u6587\n').join(),
      );
      expect(field(t).controller!.text.length, 500);
      expect(
        find.byKey(const ValueKey('input-ok')).hitTestable(),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('input-redo')).hitTestable(),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
      t.view.viewInsets = const FakeViewPadding();
      await t.tap(find.byKey(const ValueKey('input-close')));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'voice partial replaces current text; redo protects baseline and invalidates old take; OK saves once',
    (t) async {
      final store = await mount(t, baseline: '\u5143\u306e\u672c\u6587\n');
      await open(t, 'voice');
      expect(tokens.length, 1);
      expect(
        find.text(
          '\u97f3\u58f0\u5165\u529b\u3092\u6e96\u5099\u3057\u3066\u3044\u307e\u3059',
        ),
        findsOneWidget,
      );
      final old = tokens.last;
      await event(old, '\u4eca\u65e5\u306f', ready: true);
      await t.pump();
      expect(
        field(t).controller!.text,
        '\u5143\u306e\u672c\u6587\n\u4eca\u65e5\u306f',
      );
      await event(old, '\u4eca\u65e5\u306f\u516c\u5712\u3078');
      await t.pump();
      expect(
        field(t).controller!.text,
        '\u5143\u306e\u672c\u6587\n\u4eca\u65e5\u306f\u516c\u5712\u3078',
      );
      await t.tap(find.byKey(const ValueKey('input-redo')));
      await t.pumpAndSettle();
      expect(tokens.length, 2);
      expect(field(t).controller!.text, '\u5143\u306e\u672c\u6587\n');
      await event(old, '\u53e4\u3044\u78ba\u5b9a', done: true);
      await t.pump();
      expect(field(t).controller!.text, '\u5143\u306e\u672c\u6587\n');
      await event(tokens.last, '\u65b0\u3057\u3044\u672c\u6587');
      await t.pump();
      finalText = '\u65b0\u3057\u3044\u672c\u6587\u306e\u78ba\u5b9a';
      await t.tap(find.byKey(const ValueKey('input-ok')));
      await t.tap(find.byKey(const ValueKey('input-ok')), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(store.attempts.length, 1);
      expect(
        store.state.entries[targetDate(DateTime.now())]!.content,
        '\u5143\u306e\u672c\u6587\n\u65b0\u3057\u3044\u672c\u6587\u306e\u78ba\u5b9a',
      );
      expect(find.byType(DiaryInputModal), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'permission pending close and background never lose pending text or restart recording',
    (t) async {
      permission = Completer<bool>();
      final store = await mount(t, baseline: '\u57fa\u6e96');
      await open(t, 'voice');
      await t.tap(find.byKey(const ValueKey('input-close')));
      await t.pumpAndSettle();
      permission!.complete(false);
      await t.pumpAndSettle();
      expect(find.byType(DiaryInputModal), findsNothing);
      expect(store.attempts, isEmpty);
      expect(
        store.state.drafts[targetDate(DateTime.now())]!['content'],
        '\u57fa\u6e96',
      );
      permission = null;
      await open(t, 'voice');
      await event(
        tokens.last,
        '\u4e2d\u65ad\u524d\u306e\u5019\u88dc',
        ready: true,
      );
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pumpAndSettle();
      final pending = jsonMap(
        store.state.drafts[targetDate(DateTime.now())]!['pendingInput'],
      );
      expect(
        pending['text'],
        '\u57fa\u6e96\u4e2d\u65ad\u524d\u306e\u5019\u88dc',
      );
      final count = tokens.length;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(tokens.length, count);
      await t.tap(find.byKey(const ValueKey('input-close')));
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'banner detaches during modal and reattaches once without a new request',
    (t) async {
      await mount(t);
      final id = loads.single;
      final c = Completer<void>();
      messenger.handlePlatformMessage(
        instanceManager.channel.name,
        instanceManager.channel.codec.encodeMethodCall(
          MethodCall('onAdEvent', {'adId': id, 'eventName': 'onAdLoaded'}),
        ),
        (_) => c.complete(),
      );
      await c.future;
      await t.pumpAndSettle();
      expect(find.byType(AdWidget), findsOneWidget);
      await open(t, 'manual');
      expect(find.byType(AdWidget), findsNothing);
      expect(loads.length, 1);
      await t.enterText(find.byKey(const ValueKey('modal-input')), 'a');
      await t.enterText(find.byKey(const ValueKey('modal-input')), 'abc');
      expect(loads.length, 1);
      await t.tap(find.byKey(const ValueKey('input-close')));
      await t.pumpAndSettle();
      expect(find.byType(AdWidget), findsOneWidget);
      expect(loads.length, 1);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('premium enabled during modal never reattaches the old banner', (
    t,
  ) async {
    await mount(t);
    final freeMenu = t.getRect(find.byType(NavigationBar));
    final ads = t.widget<DiaryAdBanner>(find.byType(DiaryAdBanner)).ads;
    final id = loads.single, done = Completer<void>();
    messenger.handlePlatformMessage(
      instanceManager.channel.name,
      instanceManager.channel.codec.encodeMethodCall(
        MethodCall('onAdEvent', {'adId': id, 'eventName': 'onAdLoaded'}),
      ),
      (_) => done.complete(),
    );
    await done.future;
    await t.pumpAndSettle();
    expect(find.byType(AdWidget), findsOneWidget);
    await open(t, 'manual');
    await verifiedMembership();
    ads.entitlementChanged();
    await t.tap(find.byKey(const ValueKey('input-close')));
    await t.pumpAndSettle();
    expect(find.byType(AdWidget), findsNothing);
    expect(loads.length, 1);
    expect(find.byKey(const ValueKey('diary-banner-slot')), findsNothing);
    expect(t.getRect(find.byType(NavigationBar)), freeMenu.shift(const Offset(0, 75)));
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('manual OK failure preserves the full candidate for retry', (
    t,
  ) async {
    final store = await mount(
      t,
      baseline: '\u524d\u304b\u3089\u3042\u308b\u672c\u6587',
    );
    await open(t, 'manual');
    await t.enterText(
      find.byKey(const ValueKey('modal-input')),
      '\u65b0\u3057\u304f\u78ba\u5b9a\u3059\u308b\u672c\u6587\n\u672b\u5c3e\u3082\u6b8b\u3059\n',
    );
    store.fail = true;
    await t.tap(find.byKey(const ValueKey('input-ok')));
    await t.pumpAndSettle();
    expect(find.byType(DiaryInputModal), findsNothing);
    expect(find.byKey(const ValueKey('retry-save')), findsOneWidget);
    final first = store.attempts.single;
    expect(
      first.content,
      '\u65b0\u3057\u304f\u78ba\u5b9a\u3059\u308b\u672c\u6587\n\u672b\u5c3e\u3082\u6b8b\u3059\n',
    );
    store.fail = false;
    await t.tap(find.byKey(const ValueKey('retry-save')));
    await t.pumpAndSettle();
    expect(identical(store.attempts[0], store.attempts[1]), true);
    expect(
      store.state.entries[targetDate(DateTime.now())]!.content,
      first.content,
    );
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'permission denial stays readable and close remains reachable on small display',
    (t) async {
      permission = Completer<bool>();
      await mount(
        t,
        size: const Size(320, 568),
        scale: 1.3,
        baseline: '\u5143\u306e\u672c\u6587',
      );
      await open(t, 'voice');
      permission!.complete(false);
      await t.pumpAndSettle();
      expect(field(t).controller!.text, '\u5143\u306e\u672c\u6587');
      expect(
        find.byKey(const ValueKey('input-close')).hitTestable(),
        findsOneWidget,
      );
      expect(t.takeException(), isNull);
      await t.tap(find.byKey(const ValueKey('input-close')));
      await t.pumpAndSettle();
      expect(tokens.length, 1);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('review two mock voice partial frames through the real modal', (
    t,
  ) async {
    await mount(t);
    await open(t, 'voice');
    await event(
      tokens.last,
      '\u4eca\u65e5\u306f\u516c\u5712\u3078',
      ready: true,
    );
    await t.pumpAndSettle();
    await capture(t, 'voice-partial-1');
    await event(
      tokens.last,
      '\u4eca\u65e5\u306f\u516c\u5712\u3078\u884c\u304d\u307e\u3057\u305f',
    );
    await t.pumpAndSettle();
    await capture(t, 'voice-partial-2');
    await t.tap(find.byKey(const ValueKey('input-close')));
    await t.pumpAndSettle();
    await open(t, 'manual');
    await t.enterText(
      find.byKey(const ValueKey('modal-input')),
      '\u4eca\u65e5\u306f\u516c\u5712\u3092\u6563\u6b69\u3057\u307e\u3057\u305f\u3002\n\u3088\u3044\u6c17\u5206\u8ee2\u63db\u306b\u306a\u308a\u307e\u3057\u305f\u3002',
    );
    await capture(t, 'manual-widget');
    await t.tap(find.byKey(const ValueKey('input-ok')));
    await t.pumpAndSettle();
    await capture(t, 'result-widget');
    await t.pumpWidget(const SizedBox());
  });
}
