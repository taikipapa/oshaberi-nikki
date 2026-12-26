import 'billing_fixture.dart' as fixture show Fake, info, start;

import 'package:oshaberi_nikki/domain/voice_tips.dart';
import 'package:oshaberi_nikki/domain/word_book.dart';
import 'package:oshaberi_nikki/domain/voice_tips_data.dart';
import 'package:oshaberi_nikki/domain/voice_noise.dart';
import 'package:oshaberi_nikki/services/subscription.dart';

import 'billing_fixture.dart' show verifiedMembership;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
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
import 'package:oshaberi_nikki/ui/theme_catalog.dart';
import 'package:oshaberi_nikki/domain/ui_theme.dart';
import 'package:oshaberi_nikki/services/ads.dart';

import 'editor_test.dart' show MemoryStore;
import 'fixtures.dart' show eveningClock;

void main() {
  test(
    'meter keeps each amplitude as it travels left and expires missing audio',
    () {
      final meter = VoiceMeterHistory();
      addTearDown(meter.dispose);
      expect(meter.columns, 0);
      for (final (i, level) in [.12, .95, .3, 0.0].indexed) {
        meter.sample(level);
        meter.advance(Duration(milliseconds: 50 * (i + 1)));
      }
      expect(List.generate(5, meter.at), [0, .3, .95, .12, 0]);
      expect(meter.columns, 4);
      meter.advance(const Duration(milliseconds: 225));
      expect(meter.fraction, .5);
      meter.advance(const Duration(seconds: 12));
      expect(meter.columns, VoiceMeterHistory.capacity);
      expect(List.generate(192, meter.at), everyElement(0));
    },
  );
  test('room noise stays a dot and speech above it becomes a bar', () {
    final random = math.Random(7);
    double noise(double floor) => floor + random.nextDouble() * .1;
    for (final floor in [0.0, .15, .3, .45, .55]) {
      final gate = VoiceNoiseGate();
      expect(gate.apply(.95), 0, reason: 'microphone pop');
      for (int i = 0; i < 80; i++) {
        expect(gate.apply(noise(floor)), 0, reason: '$floor $i');
      }
      final soft = gate.apply(floor + .25), loud = gate.apply(floor + .4);
      expect(soft, greaterThan(0), reason: '$floor');
      expect(loud, greaterThan(soft), reason: '$floor');
      expect(gate.apply(1), 1);
      expect(gate.apply(noise(floor)), 0);
    }
    // Speech from the first moment, and long speech without a pause.
    final gate = VoiceNoiseGate();
    for (int i = 0; i < 200; i++) {
      final bar = gate.apply(.85);
      if (i >= VoiceNoiseGate.warmup) expect(bar, greaterThan(.3));
    }
    // A louder room is learned instead of filling the gauge forever.
    final moved = VoiceNoiseGate();
    for (int i = 0; i < 60; i++) {
      moved.apply(noise(.05));
    }
    expect(moved.apply(.45), greaterThan(0));
    for (int i = 0; i < 60; i++) {
      moved.apply(noise(.4));
    }
    expect(moved.apply(.45), 0);
  });

  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const voice = MethodChannel('com.daitaina.oshaberi/voice');
  late CharacterCatalog catalog;
  final tokens = <String>[], loads = <int>[];
  final keyboardFixture = ValueNotifier<double>(0);
  final capacities = <int>[], longForms = <bool>[];
  final hints = <List>[];
  String finalText = '';
  Completer<bool>? permission;
  Future<void> event(
    String token,
    String text, {
    bool done = false,
    bool ending = false,
    bool ready = false,
    double? level,
  }) async {
    final complete = Completer<void>();
    messenger.handlePlatformMessage(
      voice.name,
      voice.codec.encodeMethodCall(
        MethodCall('event', {
          'token': token,
          'text': text,
          'done': done,
          'ending': ending,
          'final': done,
          'ready': ready,
          'level': level,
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
    capacities.clear();
    longForms.clear();
    loads.clear();
    finalText = '';
    permission = null;
    messenger.setMockMethodCallHandler(voice, (call) async {
      final token = (call.arguments as Map)['token'] as String;
      if (call.method == 'start') {
        tokens.add(token);
        capacities.add((call.arguments as Map)['remainingMs'] as int);
        longForms.add((call.arguments as Map)['longForm'] as bool);
        hints.add((call.arguments as Map)['hints'] as List);
        return permission?.future ?? true;
      }
      if (call.method == 'cancel') await event(token, '遅れた結果', done: true);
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
    int score = 50,
    Size size = const Size(390, 844),
    double scale = 1,
    UiThemeKind? kind,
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
    store.current = store.current.copy(
      settings: DiarySettings({
        ...store.state.settings.stored,
        'selectedCharacterId': 'miria',
      }),
      drafts: const {},
    );
    final theme = DiaryTheme.forKind(kind);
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
                clock: eveningClock,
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
    final slider = find.byKey(const ValueKey('score-slider'));
    expect(slider, findsOneWidget);
    expect(store.state.drafts, isEmpty);
    t.widget<Slider>(slider).onChanged!(score.toDouble());
    await t.pumpAndSettle();
    await t.tap(find.text('この点数で次へ'));
    await t.pumpAndSettle();
    expect(store.state.drafts, isEmpty);
    return store;
  }

  TextField field(WidgetTester t) =>
      t.widget<TextField>(find.byKey(const ValueKey('modal-input')));
  Future<void> capture(
    WidgetTester t,
    String name, {
    bool settle = true,
  }) async {
    final dir = Platform.environment['INPUT_MODAL_QA'];
    if (dir == null) return;
    final portrait = find.byKey(
      ValueKey(
        find.byKey(const ValueKey('voice-portrait')).evaluate().isEmpty
            ? 'editor-portrait'
            : 'voice-portrait',
      ),
    );
    final asset = t.widget<Image>(
      find.descendant(of: portrait, matching: find.byType(Image)),
    );
    await t.runAsync(() => precacheImage(asset.image, t.element(portrait)));
    if (settle) await t.pumpAndSettle();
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

  // The gauge never settles while the microphone is on.
  Future<void> listen(WidgetTester t) async {
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
  }

  Future<void> open(WidgetTester t, String mode, {String? sample}) async {
    final before = tokens.length;
    final frame = t.getRect(find.byKey(const ValueKey('editor-portrait')));
    final comment = t.getRect(find.byKey(const ValueKey('editor-comment')));
    await t.tap(find.byKey(ValueKey('choose-$mode')));
    if (mode == 'voice') {
      for (final ms in [0, 16, 50, 100]) {
        await t.pump(Duration(milliseconds: ms));
        if (find.byKey(const ValueKey('voice-comment')).evaluate().isNotEmpty) {
          expect(find.byKey(const ValueKey('voice-start')), findsNothing);
          expect(find.byKey(const ValueKey('input-close')), findsNothing);
          expect(
            t.getRect(find.byKey(const ValueKey('voice-portrait'))),
            frame,
          );
          expect(
            t.getRect(find.byKey(const ValueKey('voice-comment'))),
            comment,
          );
        }
      }
    }
    await t.pumpAndSettle();
    if (mode == 'voice') {
      // Choosing voice input already started the microphone, exactly once.
      expect(tokens.length, before + 1);
      expect(t.getRect(find.byKey(const ValueKey('voice-portrait'))), frame);
      expect(t.getRect(find.byKey(const ValueKey('voice-comment'))), comment);
      expect(find.byKey(const ValueKey('voice-edit-pen')), findsNothing);
      if (sample != null) await capture(t, '$sample-wait');
    }
  }

  test('mic and wave stay visible on every theme', () {
    for (final kind in [null, ...UiThemeKind.values]) {
      final theme = DiaryTheme.forKind(kind);
      final bg = theme.scaffoldBackgroundColor;
      final accent = theme.extension<DiaryColours>()!.accent;
      final ink = voiceControlInk(accent, bg, theme.colorScheme.surface);
      for (final surface in [
        bg,
        theme.colorScheme.surface,
        Color.alphaBlend(accent.withValues(alpha: .09), bg),
      ]) {
        expect(
          uiContrast(ink, surface),
          greaterThanOrEqualTo(3),
          reason: '$kind',
        );
      }
    }
  });
  for (final kind in [UiThemeKind.mint, UiThemeKind.pink, UiThemeKind.navy]) {
    testWidgets('voice controls follow theme $kind', (t) async {
      await verifiedMembership();
      await mount(t, kind: kind);
      await t.tap(find.byKey(const ValueKey('choose-voice')));
      await t.pumpAndSettle();
      final theme = DiaryTheme.forKind(kind);
      final ink = voiceControlInk(
        theme.extension<DiaryColours>()!.accent,
        theme.scaffoldBackgroundColor,
        theme.colorScheme.surface,
      );
      expect(find.byIcon(Icons.mic), findsNothing);
      await capture(t, '${kind.name}-start');
      await event(tokens.single, '今日は海まで散歩したよ', ready: true, level: .6);
      await t.pump();
      await t.pump(const Duration(milliseconds: 130));
      expect(t.widget<Icon>(find.byIcon(Icons.mic_off_rounded)).color, ink);
      await capture(t, '${kind.name}-wave', settle: false);
      await t.tap(find.byKey(const ValueKey('voice-stop')));
      await t.pumpAndSettle();
      expect(t.widget<Icon>(find.byIcon(Icons.mic)).color, ink);
      await t.pumpWidget(const SizedBox());
    });
  }
  for (final small in [true, false]) {
    testWidgets(
      'manual clear respects Japanese composing, pointer cancellation and release small=$small',
      (t) async {
        final store = await mount(
          t,
          size: small ? const Size(320, 568) : const Size(393, 852),
          scale: small ? 1.8 : 1,
        );
        final saved = jsonEncode(
          store.state.entries.map((k, v) => MapEntry(k, v.fields)),
        );
        await open(t, 'manual');
        final dialog = find.byType(DiaryInputModal);
        final back = find.byKey(const ValueKey('input-close'));
        final redo = find.byKey(const ValueKey('input-redo'));
        expect(
          find.descendant(of: dialog, matching: find.text('手入力')),
          findsNothing,
        );
        expect(
          find.descendant(of: dialog, matching: find.byIcon(Icons.close)),
          findsNothing,
        );
        expect(back.hitTestable(), findsOneWidget);
        expect(redo, findsNothing);
        t.view.viewInsets = FakeViewPadding(bottom: small ? 500 : 672);
        t.view.padding = const FakeViewPadding(top: 48);
        await t.pumpAndSettle();
        const composing = TextEditingValue(
          text: '今日はにっき',
          selection: TextSelection.collapsed(offset: 6),
          composing: TextRange(start: 3, end: 6),
        );
        t.testTextInput.updateEditingValue(composing);
        await t.pump();
        expect(field(t).controller!.value, composing);
        expect(back, findsNothing);
        expect(find.text('長押し'), findsNothing);
        final point = t.getCenter(redo);
        final cancelled = await t.startGesture(point);
        await cancelled.cancel();
        await t.pump();
        expect(field(t).controller!.value, composing);
        await t.tap(redo);
        await t.pump();
        expect(field(t).controller!.text, isEmpty);
        expect(field(t).controller!.value.composing, TextRange.empty);
        expect(back, findsOneWidget);
        expect(redo, findsNothing);
        await t.pumpAndSettle();
        expect(dialog, findsOneWidget);
        expect(field(t).focusNode!.hasFocus, isTrue);
        t.testTextInput.updateEditingValue(
          const TextEditingValue(text: '今日は日記'),
        );
        await t.pump();
        expect(redo, findsOneWidget);
        t.testTextInput.updateEditingValue(TextEditingValue.empty);
        await t.pump();
        expect(back.hitTestable(), findsOneWidget);
        await t.tap(back);
        await t.pumpAndSettle();
        expect(dialog, findsNothing);
        expect(find.byKey(const ValueKey('choose-manual')), findsOneWidget);
        expect(store.attempts, isEmpty);
        expect(
          jsonEncode(store.state.entries.map((k, v) => MapEntry(k, v.fields))),
          saved,
        );
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'dismissed text is discarded and score-only save needs no draft confirmation',
    (t) async {
      final store = await mount(t);
      await open(t, 'manual');
      await t.enterText(find.byKey(const ValueKey('modal-input')), '未確定の本文');
      await t.pump(const Duration(seconds: 2));
      expect(field(t).controller!.text, '未確定の本文');
      expect(store.state.drafts, isEmpty);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('discard-unsaved')));
      await t.pumpAndSettle();
      expect(store.attempts, isEmpty);
      expect(store.state.drafts, isEmpty);
      await t.tap(find.byKey(const ValueKey('skip-content')));
      await t.pumpAndSettle();
      expect(find.text('破棄して保存'), findsNothing);
      expect(store.attempts.single.content, '');
      expect(store.state.drafts, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'manual keyboard keeps fixed background and closing discards temporary text',
    (t) async {
      final store = await mount(t);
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
      for (final key in ['input-ok', 'input-close']) {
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
      expect(store.state.drafts, isEmpty);
      expect(field(t).controller!.text, 'まだ確定しない\n新しい候補');
      expect(store.attempts, isEmpty);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('discard-unsaved')));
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
      expect(field(t).controller!.text, isEmpty);
      expect(store.state.drafts, isEmpty);
      await t.enterText(find.byKey(const ValueKey('modal-input')), '新しい入力');
      await t.pump();
      await t.tap(find.byKey(const ValueKey('input-redo')));
      await t.pump();
      expect(field(t).controller!.text, isEmpty);
      await t.pumpAndSettle();
      expect(find.byType(DiaryInputModal), findsOneWidget);
      expect(store.attempts, isEmpty);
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
      await t.pump();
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
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'voice partial replaces current text; redo clears the current take and invalidates old take; OK saves once',
    (t) async {
      await verifiedMembership();
      final store = await mount(t);
      await open(t, 'voice');
      expect(tokens.length, 1);
      expect(find.bySemanticsLabel(RegExp('準備')), findsOneWidget);
      expect(find.text('戻る'), findsNothing);
      expect(find.byIcon(Icons.close), findsNothing);
      final old = tokens.last;
      await event(old, '\u4eca\u65e5\u306f', ready: true);
      await t.pump();
      expect(field(t).controller!.text, '\u4eca\u65e5\u306f');
      await event(old, '\u4eca\u65e5\u306f\u516c\u5712\u3078');
      await t.pump();
      expect(field(t).controller!.text, '\u4eca\u65e5\u306f\u516c\u5712\u3078');
      expect(find.byKey(const ValueKey('input-ok')), findsNothing);
      final stop = find.byKey(const ValueKey('voice-stop'));
      final rect = t.getRect(stop);
      expect(rect.width, greaterThan(280));
      final finger = await t.startGesture(rect.center + const Offset(34, 0));
      await finger.up();
      await t.pumpAndSettle();
      expect(
        t.getSize(find.byKey(const ValueKey('voice-continue'))),
        const Size.square(124),
      );
      final redo = find.byKey(const ValueKey('input-redo'));
      expect(find.byIcon(Icons.mic), findsOneWidget);
      await t.tap(redo);
      await t.pumpAndSettle();
      expect(find.text('戻る'), findsOneWidget);
      expect(tokens.length, 1);
      await t.tap(find.byKey(const ValueKey('voice-continue')));
      await t.pumpAndSettle();
      expect(tokens.length, 2);
      expect(field(t).controller!.text, isEmpty);
      await event(old, '\u53e4\u3044\u78ba\u5b9a', done: true);
      await t.pump();
      expect(field(t).controller!.text, isEmpty);
      await event(
        tokens.last,
        '\u65b0\u3057\u3044\u672c\u6587\u306e\u78ba\u5b9a',
      );
      await t.pump();
      await t.tap(stop);
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('input-ok')));
      await t.tap(find.byKey(const ValueKey('input-ok')), warnIfMissed: false);
      await t.pumpAndSettle();
      expect(store.attempts.length, 1);
      expect(
        store.state.entries[targetDate(DateTime.now())]!.content,
        '\u65b0\u3057\u3044\u672c\u6587\u306e\u78ba\u5b9a',
      );
      expect(find.byType(DiaryInputModal), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'voice text stays in memory during backgrounding and is discarded on close',
    (t) async {
      permission = Completer<bool>();
      final store = await mount(t);
      await open(t, 'voice');
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      permission!.complete(false);
      await t.pumpAndSettle();
      expect(find.byType(DiaryInputModal), findsNothing);
      expect(store.attempts, isEmpty);
      expect(store.state.drafts, isEmpty);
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
      expect(store.state.drafts, isEmpty);
      final count = tokens.length;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(tokens.length, count);
      expect(field(t).controller!.text, '中断前の候補');
      expect(store.state.drafts, isEmpty);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('discard-unsaved')));
      await t.pumpAndSettle();
      await open(t, 'manual');
      expect(field(t).controller!.text, isEmpty);
      expect(store.state.drafts, isEmpty);
      expect(store.attempts, isEmpty);
      await t.binding.handlePopRoute();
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
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('discard-unsaved')));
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
    expect(
      t.getRect(find.byType(NavigationBar)),
      freeMenu.shift(const Offset(0, 75)),
    );
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('manual OK failure preserves the full candidate for retry', (
    t,
  ) async {
    final store = await mount(t);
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
  testWidgets('unsaved text needs a decision before leaving the editor', (
    t,
  ) async {
    final store = await mount(t);
    await open(t, 'manual');
    await t.enterText(find.byKey(const ValueKey('modal-input')), '残したい本文');
    store.fail = true;
    await t.tap(find.byKey(const ValueKey('input-ok')));
    await t.pumpAndSettle();
    final retry = find.byKey(const ValueKey('retry-save'));
    const warning = '保存していない日記があります';
    final calendar = find.text('カレンダー').last;
    await t.tap(calendar);
    await t.pumpAndSettle();
    expect(find.text(warning), findsOneWidget);
    await t.tap(find.text('戻る').last);
    await t.pumpAndSettle();
    expect(retry.hitTestable(), findsOneWidget);
    store.fail = false;
    await t.tap(retry);
    await t.pumpAndSettle();
    expect(store.attempts.last.content, '残したい本文');
    await t.pumpWidget(const SizedBox());

    final second = await mount(t);
    await open(t, 'manual');
    await t.enterText(find.byKey(const ValueKey('modal-input')), '手放す本文');
    second.fail = true;
    await t.tap(find.byKey(const ValueKey('input-ok')));
    await t.pumpAndSettle();
    await t.tap(find.text('カレンダー').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('discard-unsaved')));
    await t.pumpAndSettle();
    expect(find.text(warning), findsNothing);
    expect(find.byType(DiaryEditor), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  for (final mode in ['manual', 'voice']) {
    testWidgets('system back asks before discarding $mode text', (t) async {
      final store = await mount(t);
      await open(t, mode);
      if (mode == 'voice') {
        await event(tokens.single, '残したい本文', ready: true);
        await t.pump();
      } else {
        await t.enterText(find.byKey(const ValueKey('modal-input')), '残したい本文');
      }
      const warning = 'このまま戻ると消えます';
      Future<void> back() async {
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
      }

      await back();
      expect(find.text(warning), findsOneWidget);
      // Back on the question itself also keeps the text.
      await back();
      expect(find.text(warning), findsNothing);
      expect(field(t).controller!.text, '残したい本文');
      await back();
      await t.tap(find.text('入力を続ける'));
      await t.pumpAndSettle();
      expect(field(t).controller!.text, '残したい本文');
      await back();
      await t.tap(find.byKey(const ValueKey('discard-unsaved')));
      await t.pumpAndSettle();
      expect(find.byType(DiaryInputModal), findsNothing);
      expect(store.attempts, isEmpty);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
    'voice redo removes one take at a time, even after a silent one',
    (t) async {
      await mount(t);
      await open(t, 'voice');
      Future<void> take(String text) async {
        await event(tokens.last, text, ready: true);
        await t.pump();
        await t.tap(find.byKey(const ValueKey('voice-wave')));
        await t.pumpAndSettle();
      }

      Future<void> press(String key) async {
        await t.tap(find.byKey(ValueKey(key)));
        await t.pumpAndSettle();
      }

      String body() => field(t).controller!.text;
      await take('一つ目');
      final first = body();
      await press('voice-continue');
      await take('二つ目');
      final both = body();
      expect(both, allOf(contains('一つ目'), contains('二つ目')));
      await press('voice-continue');
      await take('');
      expect(body(), both);
      await press('input-redo');
      expect(body(), first);
      await press('input-redo');
      expect(body(), isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'permission denial stays readable and close remains reachable on small display',
    (t) async {
      permission = Completer<bool>();
      await mount(t, size: const Size(320, 568), scale: 1.3);
      await open(t, 'voice');
      permission!.complete(false);
      await t.pumpAndSettle();
      expect(field(t).controller!.text, isEmpty);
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
  testWidgets('advice stays until the first words and time starts there', (
    t,
  ) async {
    final store = await mount(t);
    await open(t, 'voice');
    final tip = find.byKey(const ValueKey('voice-tip'));
    await event(tokens.last, '', ready: true);
    for (var i = 0; i < 40; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(find.byKey(const ValueKey('voice-wave')), findsOneWidget);
    expect(tip, findsOneWidget);
    await capture(t, 'voice-tip', settle: false);
    await event(tokens.last, '今日は');
    await t.pump();
    expect(tip, findsNothing);
    // Forty silent seconds were not charged, so fifty more still fit.
    for (var i = 0; i < 50; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    expect(find.byKey(const ValueKey('voice-wave')), findsOneWidget);
    for (var i = 0; i < 11; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('voice-wave')), findsNothing);
    expect(field(t).controller!.text, '今日は');
    expect(voiceTipsShown(store.state.settings.fields), 1);
    await t.pumpWidget(const SizedBox());
  });
  for (final (size, scale) in [
    (const Size(393, 852), 1.0),
    (const Size(320, 568), 1.0),
    (const Size(320, 568), 2.0),
  ]) {
    testWidgets('all advice fits on one line $size x$scale', (t) async {
      await mount(t, size: size, scale: scale);
      await open(t, 'voice');
      final tip = find.byKey(const ValueKey('voice-tip'));
      final frame = t.getRect(find.byKey(const ValueKey('voice-comment')));
      final box = t.getRect(tip);
      expect(box.top, greaterThan(frame.top));
      expect(box.bottom, lessThan(frame.bottom));
      final words = t.widget<Text>(
        find.descendant(of: tip, matching: find.byType(Text)),
      );
      final room = t.getRect(find.byType(TextField)).width - 14 - 52;
      var least = 1.0;
      for (final line in [
        ...voicePrompts.values,
        for (final tips in voiceTips.values) ...tips,
      ]) {
        final painter = TextPainter(
          text: TextSpan(text: line, style: words.style),
          textDirection: TextDirection.ltr,
          textScaler: TextScaler.linear(scale),
        )..layout();
        least = math.min(least, room / painter.width);
        painter.dispose();
      }
      debugPrint('ADVICE $size x$scale room=$room least=$least');
      // The longest lines shrink a little on an ordinary iPhone.
      if (size.width == 393) expect(least, greaterThan(.9));
      expect(t.takeException(), isNull);
      await capture(t, 'voice-tip-${size.width.toInt()}-$scale', settle: false);
      await t.pumpWidget(const SizedBox());
    });
  }
  for (final paid in [true, false]) {
    testWidgets('a corrected name can be registered on the spot paid=$paid', (
      t,
    ) async {
      if (paid) await verifiedMembership();
      final store = await mount(t, size: const Size(393, 852));
      await open(t, 'voice');
      await event(tokens.last, 'えーと今日は大樹くんと遊んだ', ready: true);
      await t.pump();
      expect(field(t).controller!.text, '今日は大樹くんと遊んだ');
      await t.tap(find.byKey(const ValueKey('voice-stop')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('modal-input')));
      await t.pumpAndSettle();
      final f = find.byKey(const ValueKey('modal-input'));
      await t.enterText(f, '今日は大輝くんと遊んだ');
      await t.enterText(f, '今日は泰生くんと遊んだ');
      await t.pump();
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      final ask = find.text('次からこう出しますか？');
      if (!paid) {
        expect(ask, findsNothing);
        await t.pumpWidget(const SizedBox());
        return;
      }
      expect(ask, findsOneWidget);
      expect(find.text('大樹 → 泰生'), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('fix-yes')));
      await t.pumpAndSettle();
      expect(find.text('ふりがなを入力してください'), findsOneWidget);
      await t.enterText(find.byKey(const ValueKey('fix-reading')), 'たいき');
      await t.pump();
      expect(find.text('ふりがなを入力してください'), findsNothing);
      await capture(t, 'word-fix');
      await t.tap(find.byKey(const ValueKey('fix-yes')));
      await t.pumpAndSettle();
      expect(ask, findsNothing);
      final word = registeredWords(store.state.settings).single;
      expect(
        (word.word, word.reading, word.mistakes.single),
        ('泰生', 'たいき', '大樹'),
      );
      // The very next words already use it, and the phone is told as well.
      await t.tap(find.byKey(const ValueKey('voice-continue')));
      await t.pump();
      expect(hints.last, ['泰生']);
      await event(tokens.last, '大樹くんは元気', ready: true);
      await t.pump();
      expect(field(t).controller!.text, endsWith('泰生くんは元気'));
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets('the question about corrected words can be turned off', (
    t,
  ) async {
    await verifiedMembership();
    final store = await mount(t);
    await store.updateSettings((_) => {askFixedWordsKey: false});
    await open(t, 'voice');
    await event(tokens.last, '大樹くんと遊んだ', ready: true);
    await t.pump();
    await t.tap(find.byKey(const ValueKey('voice-stop')));
    await t.pumpAndSettle();
    final f = find.byKey(const ValueKey('modal-input'));
    await t.tap(f);
    await t.pumpAndSettle();
    await t.enterText(f, '泰生くんと遊んだ');
    await t.pump();
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(find.text('次からこう出しますか？'), findsNothing);
    expect(field(t).controller!.text, '泰生くんと遊んだ');
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('mixed letters corrected to a registered word join its list', (
    t,
  ) async {
    await verifiedMembership();
    final store = await mount(t);
    await store.updateSettings(
      (_) => {
        wordsKey: storedWords(const [
          RegisteredWord('泰生', 'たいき', ['大樹', '大輝']),
        ]),
      },
    );
    await open(t, 'voice');
    await event(tokens.last, '大きと遊んだ', ready: true);
    await t.pump();
    await t.tap(find.byKey(const ValueKey('voice-stop')));
    await t.pumpAndSettle();
    final f = find.byKey(const ValueKey('modal-input'));
    await t.tap(f);
    await t.pumpAndSettle();
    await t.enterText(f, '泰生と遊んだ');
    await t.pump();
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(find.text('大き → 泰生'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('fix-yes')));
    await t.pumpAndSettle();
    final words = registeredWords(store.state.settings);
    expect(words.single.mistakes, ['大樹', '大輝', '大き']);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('letters and numbers can be registered after OK', (t) async {
    await verifiedMembership();
    final store = await mount(t, size: const Size(393, 852));
    await open(t, 'voice');
    await event(tokens.last, '今日はM 1を見た', ready: true);
    await t.pump();
    await t.tap(find.byKey(const ValueKey('voice-stop')));
    await t.pumpAndSettle();
    final f = find.byKey(const ValueKey('modal-input'));
    await t.tap(f);
    await t.pumpAndSettle();
    await t.enterText(f, '今日はM-1を見た');
    await t.pump();
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(find.text('M 1 → M-1'), findsOneWidget);
    // It is replaced as written, so no reading is asked for.
    expect(find.byKey(const ValueKey('fix-reading')), findsNothing);
    await capture(t, 'word-latin');
    await t.tap(find.byKey(const ValueKey('fix-yes')));
    await t.pumpAndSettle();
    final word = registeredWords(store.state.settings).single;
    expect((word.word, word.reading), ('M-1', ''));
    expect(word.mistakes, ['M 1']);
    await t.pumpWidget(const SizedBox());
  });

  // Each question is asked once while the app runs.
  for (final (said, remove) in [('待機', false), ('大気', true)]) {
    testWidgets('a wrong entry can be removed after OK $remove', (t) async {
      await verifiedMembership();
      final store = await mount(t, size: const Size(393, 852));
      await store.updateSettings(
        (_) => {
          wordsKey: storedWords([
            RegisteredWord('泰生', 'たいき', ['大樹', said]),
          ]),
        },
      );
      await open(t, 'voice');
      await event(tokens.last, '家で$saidしていた', ready: true);
      await t.pump();
      await t.tap(find.byKey(const ValueKey('voice-stop')));
      await t.pumpAndSettle();
      final f = find.byKey(const ValueKey('modal-input'));
      await t.tap(f);
      await t.pumpAndSettle();
      expect(field(t).controller!.text, '家で泰生していた');
      await t.enterText(f, '家で$saidしていた');
      await t.pump();
      expect(find.text('この登録を消しますか？'), findsNothing);
      await t.tap(find.text('OK'));
      await t.pumpAndSettle();
      expect(find.text('この登録を消しますか？'), findsOneWidget);
      expect(find.text('$said → 泰生'), findsOneWidget);
      if (!remove) await capture(t, 'word-wrong');
      await t.tap(find.byKey(ValueKey(remove ? 'wrong-yes' : 'wrong-no')));
      await t.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(registeredWords(store.state.settings).single.mistakes, [
        '大樹',
        if (!remove) said,
      ]);
      expect(find.textContaining('家で$saidしていた'), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets('every corrected word is asked about in turn after OK', (
    t,
  ) async {
    await verifiedMembership();
    final store = await mount(t, size: const Size(393, 852));
    await open(t, 'voice');
    await event(tokens.last, '優奈ちゃんと健太くんと翔くんと優奈ちゃんの家', ready: true);
    await t.pump();
    await t.tap(find.byKey(const ValueKey('voice-stop')));
    await t.pumpAndSettle();
    final f = find.byKey(const ValueKey('modal-input'));
    await t.tap(f);
    await t.pumpAndSettle();
    final spoken = field(t).controller!.text;
    await t.enterText(f, spoken.replaceAll('優奈', 'ゆうな'));
    await t.pump(const Duration(seconds: 1));
    await t.enterText(
      f,
      spoken
          .replaceAll('優奈', 'ゆうな')
          .replaceAll('健太', '謙太')
          .replaceAll('翔', '奨'),
    );
    await t.pump(const Duration(seconds: 1));
    final ask = find.text('次からこう出しますか？');
    expect(ask, findsNothing);
    await t.tap(find.text('OK'));
    await t.pumpAndSettle();
    expect(find.text('優奈 → ゆうな'), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('fix-yes')));
    await t.pumpAndSettle();
    expect(find.text('健太 → 謙太'), findsOneWidget);
    // Refusing one still asks about the next.
    await t.tap(find.byKey(const ValueKey('fix-no')));
    await t.pumpAndSettle();
    expect(find.text('翔 → 奨'), findsOneWidget);
    await t.enterText(find.byKey(const ValueKey('fix-reading')), 'ショウ');
    await t.tap(find.byKey(const ValueKey('fix-yes')));
    await t.pumpAndSettle();
    // The same name in two places is one question.
    expect(ask, findsNothing);
    expect(
      [
        for (final w in registeredWords(store.state.settings))
          (w.word, w.reading, w.mistakes.single),
      ],
      [('ゆうな', 'ゆうな', '優奈'), ('奨', 'しょう', '翔')],
    );
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('a minute of silence closes the microphone for free', (t) async {
    await mount(t);
    await open(t, 'voice');
    await event(tokens.last, '', ready: true);
    for (var i = 0; i < 61; i++) {
      await t.pump(const Duration(seconds: 1));
    }
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('voice-wave')), findsNothing);
    await t.tap(find.byKey(const ValueKey('voice-continue')));
    await t.pumpAndSettle();
    expect(tokens, hasLength(2));
    expect(capacities.last, 60000);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('spoken sentences are shown and saved on their own lines', (
    t,
  ) async {
    final store = await mount(t);
    await open(t, 'voice');
    Future<void> sentence(String words, int round) async {
      final message = const StandardMethodCodec().encodeMethodCall(
        MethodCall('event', {
          'token': tokens.last,
          'ready': true,
          'piece': words,
          'round': round,
          'final': true,
        }),
      );
      await t.binding.defaultBinaryMessenger.handlePlatformMessage(
        voice.name,
        message,
        (_) {},
      );
      await t.pump();
    }

    await sentence('今日は泰生と公園に行きました', 1);
    await sentence('帰りにアイスを食べました', 2);
    await sentence('明日は雨が降りそうなので家で映画を見ます', 3);
    const lines =
        '今日は泰生と公園に行きました\n帰りにアイスを食べました\n'
        '明日は雨が降りそうなので\n家で映画を見ます';
    expect(field(t).controller!.text, lines);
    await listen(t);
    await capture(t, 'voice-lines', settle: false);
    await t.tap(find.byKey(const ValueKey('voice-wave')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('input-ok')));
    await t.pumpAndSettle();
    expect(store.attempts.single.content, lines);
    await t.pumpWidget(const SizedBox());
  });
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
    await listen(t);
    await capture(t, 'voice-partial-1', settle: false);
    await event(
      tokens.last,
      '\u4eca\u65e5\u306f\u516c\u5712\u3078\u884c\u304d\u307e\u3057\u305f',
    );
    await listen(t);
    await capture(t, 'voice-partial-2', settle: false);
    await t.binding.handlePopRoute();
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
  for (final paid in [false, true]) {
    for (final small in [false, true]) {
      testWidgets('voice stop edit and budget paid=$paid small=$small', (
        t,
      ) async {
        await verifiedMembership(paid: paid);
        final store = await mount(
          t,
          size: small ? const Size(320, 568) : const Size(393, 852),
          scale: small ? 1.6 : 1,
          score: 92,
        );
        if (!small) {
          t.view.padding = t.view.viewPadding = const FakeViewPadding(
            top: 118,
            bottom: 68,
          );
          await t.pumpAndSettle();
        }
        final prefix = '${paid ? "premium" : "free"}${small ? "-small" : ""}';
        await open(t, 'voice', sample: prefix);
        final original = tokens.single;
        expect(capacities.single, paid ? 300000 : 60000);
        expect(longForms.single, paid);
        final f = find.byKey(const ValueKey('modal-input'));
        final stop = find.byKey(const ValueKey('voice-stop'));
        final resume = find.byKey(const ValueKey('voice-continue'));
        final ok = find.byKey(const ValueKey('input-ok'));
        final portrait = find.byKey(const ValueKey('voice-portrait'));
        expect(t.widget<CharacterPortrait>(portrait).expression, 'happy');
        expect(
          t
              .widget<ExcludeSemantics>(
                find.byKey(const ValueKey('diary-background-semantics')),
              )
              .excluding,
          isTrue,
        );
        expect(
          t
              .widget<IgnorePointer>(
                find.byKey(const ValueKey('diary-background-input-block')),
              )
              .ignoring,
          isTrue,
        );
        expect(t.getRect(portrait).bottom, lessThan(t.getRect(f).top));
        await t.pump(const Duration(seconds: 8));
        expect(find.byKey(const ValueKey('voice-time')), findsNothing);
        const part = '海まで散歩した。\n風が気持ちよくて、帰りに駅前のカフェに寄った。';
        await event(original, part, ready: true);
        await t.pump(const Duration(seconds: 12));
        await listen(t);
        expect(find.byKey(const ValueKey('voice-time')), findsNothing);
        final name = '${paid ? "premium" : "free"}${small ? "-small" : ""}';
        final originalRect = t.getRect(portrait);
        expect(find.text('聞き取り中'), findsNothing);
        expect(find.text('やり直す'), findsNothing);
        expect(ok, findsNothing);
        expect(find.bySemanticsLabel('やり直す'), findsNothing);
        final pen = find.byKey(const ValueKey('voice-edit-pen'));
        expect(pen, findsNothing);
        final micRect = t.getRect(stop);
        expect(micRect.height, 136);
        final wave = find.byKey(const ValueKey('voice-wave'));
        final gauge = t.getRect(wave);
        final indicator = t.getRect(find.byIcon(Icons.mic_off_rounded));
        expect(gauge.width, greaterThan(t.getSize(f).width * .85));
        expect(indicator.top, greaterThan(gauge.bottom));
        expect(indicator.center.dx, greaterThan(gauge.right - 12));
        expect(t.getCenter(stop).dx, closeTo(t.getCenter(f).dx, 0.1));
        await capture(t, '$name-listen', settle: false);
        expect(find.byKey(const ValueKey('voice-wave')), findsOneWidget);
        expect(
          find.descendant(of: stop, matching: find.byIcon(Icons.mic)),
          findsNothing,
        );
        bool moving() => t.binding.transientCallbackCount > 0;
        expect(moving(), isTrue);
        await event(original, part, level: .6);
        await t.pump();
        await t.pump(const Duration(milliseconds: 130));
        expect(moving(), isTrue);
        expect(t.getRect(stop), micRect);
        await capture(t, '$name-speaking', settle: false);
        if (paid && !small && Platform.environment['VOICE_FRAMES'] != null) {
          for (int frame = 0; frame < 12; frame++) {
            await capture(t, 'motion-$frame', settle: false);
            await t.pump(const Duration(milliseconds: 47));
          }
        }
        t.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
        await t.pumpAndSettle();
        expect(moving(), isFalse);
        await event(original, part, level: 0);
        await t.pumpAndSettle();
        finalText = '$part\nまた行こう。';
        await event(original, finalText);
        // Too wide for one line, so it is divided after the comma.
        finalText = finalText.replaceFirst('て、', 'て、\n');
        await t.pump();
        expect(find.byIcon(Icons.mic_off_rounded), findsOneWidget);
        if (small) {
          await t.tap(find.byIcon(Icons.mic_off_rounded));
        } else {
          await t.tap(wave);
        }
        await t.pumpAndSettle();
        expect(field(t).readOnly, isFalse);
        expect(field(t).controller!.text, finalText);
        expect(store.attempts, isEmpty);
        expect(field(t).focusNode!.hasFocus, isFalse);
        expect(find.byIcon(Icons.mic_off_rounded), findsNothing);
        final stoppedTop = t.getTopLeft(f).dy;
        final editorState = t.state<EditableTextState>(
          find.byType(EditableText),
        );
        if (!small) await t.tapAt(t.getTopLeft(f) + const Offset(50, 36));
        if (small) expect(resume, findsOneWidget);
        if (small) {
          expect(pen, findsOneWidget);
          expect(
            t.getRect(pen).bottomRight,
            t.getRect(f).bottomRight - const Offset(2, 2),
          );
          expect(
            t.getRect(find.byType(EditableText)).right,
            lessThanOrEqualTo(t.getRect(pen).left),
          );
          await t.tap(pen);
        }
        await t.pumpAndSettle();
        expect(field(t).focusNode!.hasFocus, isTrue);
        expect(t.testTextInput.isVisible, isTrue);
        expect(
          t.state<EditableTextState>(find.byType(EditableText)),
          same(editorState),
        );
        expect(t.getTopLeft(f).dy, lessThanOrEqualTo(stoppedTop + 1));
        expect(pen, findsNothing);
        final inset = small ? 270.0 : 336.0;
        keyboardFixture.value = inset;
        t.view.viewInsets = FakeViewPadding(bottom: inset * 2);
        await t.pumpAndSettle();
        const corrected = '今日は友達と海まで散歩した。\n風が気持ちよかった。';
        await t.enterText(f, corrected);
        await t.pumpAndSettle();
        await event(original, '古いセッションの結果', done: true);
        await t.pump(const Duration(seconds: 30));
        expect(field(t).controller!.text, corrected);
        expect(ok, findsOneWidget);
        expect(find.text('OK'), findsOneWidget);
        expect(find.text('やり直す'), findsNothing);
        expect(find.byKey(const ValueKey('edit-undo')), findsOneWidget);
        expect(find.byKey(const ValueKey('edit-redo')), findsOneWidget);
        expect(t.getRect(portrait), originalRect);
        final shade = find.byKey(const ValueKey('voice-shade'));
        expect(t.widget<ColoredBox>(shade).color, Colors.black54);
        final screen = t.view.physicalSize / t.view.devicePixelRatio;
        expect(t.getRect(shade), Offset.zero & screen);
        final card = find
            .ancestor(
              of: f,
              matching: find.byWidgetPredicate(
                (w) => w is Material && w.type == MaterialType.card,
              ),
            )
            .first;
        final outer = t.getRect(card);
        expect(outer.bottom, lessThanOrEqualTo(screen.height - inset - 16));
        expect(outer.center.dx, closeTo(screen.width / 2, .1));
        expect(t.getRect(f).top, outer.top + 12);
        expect(field(t).decoration!.labelText, '日記の内容');
        expect(t.getRect(ok).bottom, lessThanOrEqualTo(outer.bottom));
        await capture(t, '$name-edit');
        expect(find.byKey(const ValueKey('voice-edit-ok')), findsNothing);
        if (!small) {
          t.view.viewInsets = const FakeViewPadding(bottom: 790);
          await t.pumpAndSettle();
          expect(t.getRect(portrait), originalRect);
          final clip = find
              .ancestor(of: portrait, matching: find.byType(ClipRect))
              .first;
          final visible = t
              .widget<ClipRect>(clip)
              .clipper!
              .getClip(t.getSize(clip));
          expect(
            t.getTopLeft(clip).dy + visible.bottom,
            lessThanOrEqualTo(t.getRect(card).bottom),
          );
          t.view.viewInsets = FakeViewPadding(bottom: inset * 2);
          await t.pumpAndSettle();
        }
        if (small) {
          await t.tap(ok);
        } else {
          await t.tapAt(const Offset(25, 52));
        }
        await t.pump();
        expect(field(t).focusNode!.hasFocus, isFalse);
        expect(store.attempts, isEmpty);
        expect(tokens, hasLength(1));
        t.view.resetViewInsets();
        keyboardFixture.value = 0;
        await t.pumpAndSettle();
        expect(t.getRect(portrait), originalRect);
        expect(field(t).controller!.text, corrected);
        expect(resume, findsOneWidget);
        expect(find.byKey(const ValueKey('voice-shade')), findsNothing);
        expect(t.getSize(resume), const Size.square(124));
        expect(find.text('やり直す'), findsOneWidget);
        expect(find.text('長押し'), findsNothing);
        expect(find.text('保存'), findsOneWidget);
        expect(pen, findsOneWidget);
        expect(find.byKey(const ValueKey('voice-wave')), findsNothing);
        expect(
          find.descendant(of: resume, matching: find.byIcon(Icons.mic)),
          findsOneWidget,
        );
        final left = t.getRect(find.byKey(const ValueKey('input-redo')));
        final right = t.getRect(ok);
        final mic = t.getRect(resume);
        expect(left.center.dy, right.center.dy);
        expect(
          left.center.dx + right.center.dx,
          closeTo(mic.center.dx * 2, .1),
        );
        expect(left.right, lessThan(mic.left));
        expect(right.left, greaterThan(mic.right));
        expect(right.width, lessThanOrEqualTo(74));
        await capture(t, '$name-stopped');
        {
          await t.tap(resume);
          await t.pumpAndSettle();
          expect(
            capacities.last,
            paid
                ? inInclusiveRange(285000, 288000)
                : inInclusiveRange(45000, 48000),
          );
          final second = tokens.last;
          expect(second, isNot(original));
          await event(second, '夕日もきれい', ready: true);
          await event(original, '上書き禁止', done: true);
          await t.pumpAndSettle();
          expect(field(t).controller!.text, '$corrected\n夕日もきれい');
          finalText = '夕日もきれいだった。';
          await event(second, finalText);
          await t.pump();
          await t.tap(stop);
          await t.pumpAndSettle();
          expect(store.attempts, isEmpty);
          expect(field(t).controller!.text, '$corrected\n$finalText');
          expect(resume.hitTestable(), findsOneWidget);
        }
        await t.tap(ok);
        await t.pumpAndSettle();
        expect(store.attempts.single.content, '$corrected\n$finalText');
        await t.pumpWidget(const SizedBox());
      });
    }
    testWidgets('restarting the microphone adds no hint paid=$paid', (t) async {
      await verifiedMembership(paid: paid);
      await mount(t);
      await open(t, 'voice');
      expect(field(t).decoration!.hint, isNotNull);
      await event(tokens.single, '最初の言葉', ready: true);
      await t.pump();
      expect(field(t).decoration!.hint, isNull);
      await t.tap(find.byKey(const ValueKey('voice-stop')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('voice-continue')));
      await t.pump();
      expect(field(t).decoration!.hint, isNull);
      await event(tokens.last, '', ready: true);
      await t.pump();
      expect(field(t).decoration!.hint, isNull);
      expect(field(t).controller!.text, '最初の言葉');
      await t.pumpWidget(const SizedBox());
    });
    testWidgets('voice session limit and OS completion paid=$paid', (t) async {
      await verifiedMembership(paid: paid);
      final store = await mount(t);
      await open(t, 'voice');
      await event(tokens.single, '最初の言葉', ready: true);
      await t.pump();
      final resume = find.byKey(const ValueKey('voice-continue'));
      if (paid) {
        await t.pump(const Duration(minutes: 3));
        await event(tokens.single, '最初の言葉', done: true);
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('voice-time')), findsNothing);
        await t.tap(resume);
        await t.pumpAndSettle();
        expect(capacities.last, 120000);
        await event(tokens.last, '最後の言葉', ready: true);
      }
      await t.pump(Duration(seconds: paid ? 120 : 60));
      await t.pumpAndSettle();
      expect(resume, findsNothing);
      expect(find.byKey(const ValueKey('voice-time')), findsNothing);
      expect(field(t).controller!.text, paid ? '最初の言葉最後の言葉' : '最初の言葉');
      expect(field(t).readOnly, isFalse);
      expect(store.attempts, isEmpty);
      // Used up: a slashed microphone that cannot be pressed.
      final off = find.byKey(const ValueKey('voice-off'));
      expect(t.widget<IconButton>(off).onPressed, isNull);
      expect(
        find.descendant(of: off, matching: find.byIcon(Icons.mic_off_rounded)),
        findsOneWidget,
      );
      if (!paid) await capture(t, 'voice-limit');
      // Undoing gives back only the time of the words that were removed.
      final started = tokens.length;
      await t.tap(find.byKey(const ValueKey('input-redo')));
      await t.pumpAndSettle();
      expect(field(t).controller!.text, paid ? '最初の言葉' : '');
      expect(off, findsNothing);
      expect(find.byIcon(Icons.mic_off_rounded), findsNothing);
      await t.tap(resume);
      await t.pumpAndSettle();
      expect(tokens.length, started + 1);
      expect(capacities.last, paid ? 120000 : 60000);
      await event(tokens.last, 'もう一度', ready: true);
      await t.pump();
      expect(field(t).controller!.text, paid ? '最初の言葉もう一度' : 'もう一度');
      await t.pump(Duration(seconds: paid ? 120 : 60));
      await t.pumpAndSettle();
      expect(off, findsOneWidget);
      if (paid) {
        await t.tap(find.byKey(const ValueKey('input-redo')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('input-redo')));
        await t.pumpAndSettle();
        expect(field(t).controller!.text, '');
        await t.tap(resume);
        await t.pumpAndSettle();
        expect(capacities.last, 300000);
      }
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('expiry stops a long take and never restarts automatically', (
    t,
  ) async {
    var now = fixture.start;
    final api = fixture.Fake(true)
      ..current = fixture.info(end: now.add(const Duration(minutes: 1)));
    final session = Subscription(api, sales: false, clock: () => now);
    final original = subscription;
    useSubscriptionForTest(session);
    addTearDown(() {
      session.dispose();
      useSubscriptionForTest(original);
    });
    await session.refresh();
    session.foreground(false);
    final store = await mount(t);
    await open(t, 'voice');
    await event(tokens.single, '残す本文', ready: true);
    await t.pump();
    expect(longForms.single, isTrue);
    now = now.add(const Duration(minutes: 2));
    api.current = fixture.info(paid: false, at: now);
    await session.refresh();
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(field(t).readOnly, isFalse);
    expect(find.byKey(const ValueKey('voice-continue')), findsOneWidget);
    expect(field(t).controller!.text, '残す本文');
    expect(store.attempts, isEmpty);
    expect(tokens, hasLength(1));
    await t.pumpWidget(const SizedBox());
  });

  for (final paid in [false, true]) {
    testWidgets('voice stopping by itself skips start mic paid=$paid', (
      t,
    ) async {
      if (paid) await verifiedMembership();
      await mount(t);
      await open(t, 'voice');
      final id = tokens.single;
      await event(id, '途中', ready: true);
      await t.pump();
      final wave = find.byKey(const ValueKey('voice-wave'));
      final original = t.getRect(wave);
      finalText = '確定した本文';
      await event(id, '途中', ending: true);
      for (final ms in [0, 16, 150, 350]) {
        await t.pump(Duration(milliseconds: ms));
        expect(t.getRect(wave), original);
        expect(find.byIcon(Icons.mic), findsNothing);
        expect(find.byKey(const ValueKey('input-ok')), findsNothing);
      }
      await event(id, finalText, done: true);
      await t.pump();
      await t.pump();
      expect(wave, findsNothing);
      expect(find.text('保存'), findsOneWidget);
      expect(find.text('やり直す'), findsOneWidget);
      expect(field(t).controller!.text, finalText);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets(
    'continuous partial results appear before stop and manual redo stays local',
    (t) async {
      final store = await mount(t);
      await open(t, 'voice');
      final id = tokens.single;
      for (final words in ['今', '今日', '今日は', '今日は海', '今日は海へ']) {
        await event(id, words, ready: true);
        await t.pump();
        expect(field(t).controller!.text, words);
        expect(find.byKey(const ValueKey('voice-wave')), findsOneWidget);
      }
      await t.tap(find.byKey(const ValueKey('voice-wave')));
      await t.pumpAndSettle();
      final f = find.byKey(const ValueKey('modal-input'));
      final pen = find.byKey(const ValueKey('voice-edit-pen'));
      final undo = find.byKey(const ValueKey('edit-undo'));
      final redo = find.byKey(const ValueKey('edit-redo'));
      bool on(Finder b) => t.widget<IconButton>(b).onPressed != null;
      String text() => field(t).controller!.text;
      await t.tap(pen);
      await t.pumpAndSettle();
      // Nothing typed yet: only a way back, never a way to erase.
      expect(find.text('やり直す'), findsNothing);
      expect(undo, findsNothing);
      expect(find.text('戻る'), findsOneWidget);
      await t.tap(find.text('戻る'));
      await t.pumpAndSettle();
      expect(text(), '今日は海へ');
      expect(find.byType(DiaryInputModal), findsOneWidget);

      await t.tap(pen);
      await t.pumpAndSettle();
      Future<void> type(String value, {bool composing = false}) async {
        t.testTextInput.updateEditingValue(
          TextEditingValue(
            text: value,
            selection: TextSelection.collapsed(offset: value.length),
            composing: composing
                ? TextRange(start: 5, end: value.length)
                : TextRange.empty,
          ),
        );
        await t.pump(const Duration(milliseconds: 600));
      }

      await type('今日は海へ行った');
      await type('今日は海へ行った。楽しい');
      expect(on(undo), isTrue);
      expect(on(redo), isFalse);
      await capture(t, 'undo-redo');
      await t.tap(undo);
      await t.pump();
      expect(text(), '今日は海へ行った');
      await t.tap(undo);
      await t.pump();
      expect(text(), '今日は海へ');
      // The spoken words are the end of the line, on every route.
      expect(on(undo), isFalse);
      expect(on(redo), isTrue);
      expect(UndoManager.client, isA<State<DiaryInputModal>>());
      UndoManager.client!.handlePlatformUndo(UndoDirection.undo);
      await t.pump();
      expect(text(), '今日は海へ');
      await t.tap(redo);
      await t.pump();
      await t.tap(redo);
      await t.pump();
      expect(text(), '今日は海へ行った。楽しい');
      expect(on(redo), isFalse);
      await t.tap(undo);
      await t.pump();
      await t.tap(undo);
      await t.pump();
      // An unconfirmed conversion can be undone as well.
      await type('今日は海へよる', composing: true);
      expect(on(undo), isTrue);
      expect(on(redo), isFalse);
      await t.tap(undo);
      await t.pump();
      expect(text(), '今日は海へ');
      // Only the keyboard's own delete key removes the spoken words.
      await type('');
      expect(text(), isEmpty);
      await t.tap(undo);
      await t.pump();
      expect(text(), '今日は海へ');
      expect(t.testTextInput.isVisible, isTrue);
      await t.tap(find.byKey(const ValueKey('input-ok')));
      await t.pumpAndSettle();
      expect(text(), '今日は海へ');
      // A later edit starts its own history.
      await t.tap(pen);
      await t.pumpAndSettle();
      expect(undo, findsNothing);
      expect(find.text('戻る'), findsOneWidget);
      expect(f, findsOneWidget);
      expect(store.attempts, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final ms in [30, 450, 700]) {
    testWidgets(
      'pressing anywhere in the stopped bubble for ${ms}ms opens the editor',
      (t) async {
        await mount(t);
        await open(t, 'voice');
        const words = '今日は海へ行って楽しかった';
        await event(tokens.single, words, ready: true);
        await t.pump();
        // A slow press also stops listening.
        final stop = await t.startGesture(
          t.getCenter(find.byKey(const ValueKey('voice-wave'))),
        );
        await t.pump(Duration(milliseconds: ms));
        await stop.up();
        await t.pumpAndSettle();
        final bubble = find.byKey(const ValueKey('voice-comment'));
        final box = t.getRect(bubble);
        for (final fy in [.02, .3, .6, .97]) {
          for (final fx in [.02, .3, .7, .97]) {
            final press = await t.startGesture(
              Offset(box.left + box.width * fx, box.top + box.height * fy),
            );
            await t.pump(Duration(milliseconds: ms));
            await press.up();
            await t.pump(const Duration(milliseconds: 400));
            await t.pumpAndSettle();
            final at = '$fx $fy';
            expect(
              find.byKey(const ValueKey('voice-shade')),
              findsOneWidget,
              reason: at,
            );
            expect(field(t).focusNode!.hasFocus, isTrue, reason: at);
            // No word may be left selected, or typing would replace it.
            expect(
              field(t).controller!.selection.isCollapsed,
              isTrue,
              reason: at,
            );
            await t.tap(find.byKey(const ValueKey('input-ok')));
            await t.pumpAndSettle();
            expect(field(t).controller!.text, words);
            expect(bubble, findsOneWidget);
          }
        }
        await t.pumpWidget(const SizedBox());
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.iOS,
      }),
    );
  }

  testWidgets(
    'only lifting inside the bubble opens the editor',
    (t) async {
      await mount(t);
      await open(t, 'voice');
      const words = '今日は海へ行って楽しかった';
      await event(tokens.single, words, ready: true);
      await t.pump();
      // Sliding along the gauge still stops on release.
      await t.drag(
        find.byKey(const ValueKey('voice-wave')),
        const Offset(60, 5),
      );
      await t.pumpAndSettle();
      final shade = find.byKey(const ValueKey('voice-shade'));
      final box = t.getRect(find.byKey(const ValueKey('voice-comment')));
      for (final wait in [0, 600]) {
        Future<void> slide(Offset by) async {
          final g = await t.startGesture(box.center);
          await t.pump(Duration(milliseconds: wait));
          await g.moveBy(by / 2);
          await g.moveBy(by / 2);
          await g.up();
          await t.pumpAndSettle();
        }

        await slide(Offset(0, box.height));
        expect(shade, findsNothing);
        for (final by in [const Offset(90, 0), const Offset(0, 40)]) {
          await slide(by);
          expect(shade, findsOneWidget, reason: '$wait $by');
          expect(field(t).controller!.selection.isCollapsed, isTrue);
          await t.tap(find.byKey(const ValueKey('input-ok')));
          await t.pumpAndSettle();
        }
      }
      expect(field(t).controller!.text, words);
      await t.pumpWidget(const SizedBox());
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.android,
      TargetPlatform.iOS,
    }),
  );

  testWidgets('dragging stopped words scrolls without opening the editor', (
    t,
  ) async {
    await mount(t);
    await open(t, 'voice');
    final long = List.generate(25, (i) => '散歩の記録$i').join('\n');
    await event(tokens.single, long, ready: true);
    await t.pump();
    await t.tap(find.byKey(const ValueKey('voice-wave')));
    await t.pumpAndSettle();
    final scroll = field(t).scrollController!;
    final before = scroll.offset;
    await t.drag(
      find.byKey(const ValueKey('modal-input')),
      const Offset(0, 80),
    );
    await t.pumpAndSettle();
    expect(scroll.offset, lessThan(before));
    expect(find.byKey(const ValueKey('voice-shade')), findsNothing);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets('one box from gauge to icon stops listening at once', (t) async {
    for (final ended in [false, true]) {
      for (final part in ['gauge', 'icon', 'beside', 'corner']) {
        await mount(t);
        await open(t, 'voice');
        final id = tokens.last;
        await event(id, '今日は海へ', ready: true);
        await listen(t);
        final wave = find.byKey(const ValueKey('voice-wave'));
        final box = t.getRect(find.byKey(const ValueKey('voice-stop')));
        final icon = t.getRect(find.byIcon(Icons.mic_off_rounded));
        for (final at in [
          const Offset(200, 200),
          t.getCenter(find.byKey(const ValueKey('voice-comment'))),
          box.topCenter - const Offset(0, 4),
          box.bottomCenter + const Offset(0, 4),
          for (final tab in ['ホーム', 'カレンダー', 'キャラクター', '設定'])
            t.getCenter(find.text(tab).last),
        ]) {
          await t.tapAt(at);
          await t.pump(const Duration(milliseconds: 400));
          expect(wave.hitTestable(), findsOneWidget, reason: '$at');
        }
        // Also while the system is finishing by itself.
        if (ended) await event(id, '今日は海へ', ending: true);
        await t.pump();
        final press = await t.startGesture(switch (part) {
          'gauge' => t.getCenter(wave),
          'icon' => icon.center,
          'beside' => icon.centerLeft - const Offset(200, 0),
          _ => box.topLeft + const Offset(2, 2),
        });
        await t.pump(const Duration(milliseconds: 700));
        expect(wave, findsOneWidget);
        await press.up();
        await t.pump();
        await t.pump();
        expect(wave, findsNothing);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(find.text('保存'), findsOneWidget);
        await event(id, '今日は海へ行った', done: true);
        await t.pump(const Duration(seconds: 6));
        expect(field(t).controller!.text, '今日は海へ');
        await t.pumpWidget(const SizedBox());
      }
    }
  });

  testWidgets(
    'long voice draft follows the tail and allows a middle correction',
    (t) async {
      await verifiedMembership();
      final store = await mount(t);
      await open(t, 'voice');
      final draft = List.generate(25, (i) => '散歩の記録$i').join('\n');
      await event(tokens.single, draft, ready: true);
      await listen(t);
      expect(find.bySemanticsLabel(RegExp('聞き取り中.*停止')), findsOneWidget);
      final scroll = field(t).scrollController!;
      expect(scroll.position.maxScrollExtent, greaterThan(0));
      expect(scroll.offset, scroll.position.maxScrollExtent);
      await t.tap(find.byKey(const ValueKey('voice-wave')));
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel(RegExp('停止中.*続けて話す')), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('modal-input')));
      await t.pumpAndSettle();
      expect(field(t).focusNode!.hasFocus, isTrue);
      expect(find.byKey(const ValueKey('voice-edit-pen')), findsNothing);
      final edited = draft.replaceFirst('記録12', '記録を修正');
      await t.enterText(find.byKey(const ValueKey('modal-input')), edited);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('voice-edit-ok')), findsNothing);
      await t.tapAt(const Offset(25, 52));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('voice-continue')));
      await t.pumpAndSettle();
      await event(tokens.last, '帰宅', ready: true);
      await t.pumpAndSettle();
      expect(field(t).controller!.text, '$edited帰宅');
      expect(store.attempts, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final paid in [false, true]) {
    testWidgets(
      'silent voice prompt stays out of editor and saved diary paid=$paid',
      (t) async {
        await verifiedMembership(paid: paid);
        final store = await mount(t);
        await open(t, 'voice');
        final id = tokens.single;
        await event(id, '', ready: true);
        await listen(t);
        expect(find.text(voicePrompts['miria']!), findsOneWidget);
        expect(find.text(voiceTips['miria']!.first), findsOneWidget);
        expect(field(t).controller!.text, isEmpty);
        final hint = field(t).decoration!.hintStyle!.color!;
        expect(uiContrast(hint, Colors.white), inInclusiveRange(3, 3.5));
        final padding = field(t).decoration!.contentPadding;
        await t.tap(find.byKey(const ValueKey('voice-wave')));
        await t.pumpAndSettle();
        expect(field(t).decoration!.hint, isNull);
        expect(find.text(voiceTips['miria']!.first), findsNothing);
        expect(field(t).decoration!.contentPadding, padding);
        expect(field(t).controller!.text, isEmpty);
        expect(find.text('やり直す'), findsNothing);
        await t.tap(find.byKey(const ValueKey('voice-edit-pen')));
        await t.pumpAndSettle();
        expect(field(t).controller!.text, isEmpty);
        expect(find.text(voicePrompts['miria']!), findsNothing);
        await t.tap(find.byKey(const ValueKey('input-ok')));
        await t.pumpAndSettle();
        expect(store.attempts, isEmpty);
        expect(field(t).decoration!.hintText, isNull);
        await t.tap(find.byKey(const ValueKey('input-ok')));
        await t.pumpAndSettle();
        expect(store.attempts.single.content, isEmpty);
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'voice input can be stopped while the phone is still opening it',
    (t) async {
      final store = await mount(t);
      await open(t, 'voice');
      await t.tap(find.byKey(const ValueKey('voice-stop')));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('voice-wave')), findsNothing);
      await event(tokens.single, '遅れた文字', ready: true);
      await t.pumpAndSettle();
      expect(field(t).controller!.text, isEmpty);
      expect(tokens, hasLength(1));
      await t.tap(find.byKey(const ValueKey('voice-continue')));
      await t.pumpAndSettle();
      expect(tokens, hasLength(2));
      await t.tap(find.byKey(const ValueKey('voice-stop')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('input-close')));
      await t.pumpAndSettle();
      expect(find.byType(DiaryInputModal), findsNothing);
      expect(store.attempts, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('dots flow in from the right before any sound', (t) async {
    await mount(t);
    await open(t, 'voice');
    final id = tokens.single;
    final wave = find.byKey(const ValueKey('voice-wave'));
    VoiceMeterHistory meter() =>
        (t.widget<CustomPaint>(wave).painter as dynamic).history
            as VoiceMeterHistory;
    // The gauge is already there but stays empty until the phone listens.
    await t.pump(const Duration(seconds: 1));
    expect(meter().columns, 0);
    await event(id, '', ready: true);
    await t.pump();
    expect(meter().columns, 0);
    await capture(t, 'flow-0', settle: false);
    for (final (i, columns) in [10, 30, 80].indexed) {
      final wait = columns - meter().columns;
      await t.pump(Duration(milliseconds: 50 * wait));
      expect(meter().columns, columns);
      await capture(t, 'flow-${i + 1}', settle: false);
    }
    // A silent microphone keeps flowing for the whole take.
    await t.pump(const Duration(seconds: 20));
    final before = meter().fraction;
    await t.pump(const Duration(milliseconds: 20));
    expect(meter().fraction, isNot(before));
    expect(t.binding.transientCallbackCount, greaterThan(0));
    // Room noise reported by the phone is still a dot.
    for (final level in [.9, .3, .34, .29, .36, .31]) {
      await event(id, '', level: level);
      await t.pump(const Duration(milliseconds: 50));
      expect(meter().at(0), 0);
    }
    await capture(t, 'flow-noise', settle: false);
    await event(id, '', level: .8);
    await t.pump(const Duration(milliseconds: 50));
    final bar = meter().at(0);
    expect(bar, inInclusiveRange(.5, .8));
    await event(id, '', level: .3);
    await t.pump(const Duration(milliseconds: 500));
    expect(meter().at(10), bar);
    await capture(t, 'flow-voice', settle: false);
    await t.tap(find.byKey(const ValueKey('voice-wave')));
    await t.pumpAndSettle();
    expect(wave, findsNothing);
    // Another take starts from an empty gauge again.
    await t.tap(find.byKey(const ValueKey('voice-continue')));
    await t.pumpAndSettle();
    await event(tokens.last, '', ready: true);
    await t.pump();
    expect(meter().columns, 0);
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'empty stopped take returns without saving and can restart when free',
    (t) async {
      await verifiedMembership(paid: false);
      final store = await mount(t);
      await open(t, 'voice');
      await event(tokens.single, '', ready: true);
      await listen(t);
      expect(find.text('戻る'), findsNothing);
      expect(find.bySemanticsLabel('OK（保存）'), findsNothing);
      await t.tap(find.byKey(const ValueKey('voice-wave')));
      await t.pumpAndSettle();
      expect(find.text('戻る'), findsOneWidget);
      expect(find.text('やり直す'), findsNothing);
      await capture(t, 'empty');
      await t.tap(find.byKey(const ValueKey('voice-continue')));
      await t.pumpAndSettle();
      expect(tokens, hasLength(2));
      await event(tokens.last, '', done: true);
      await t.pumpAndSettle();
      expect(tokens, hasLength(2));
      await t.tap(find.text('戻る'));
      await t.pumpAndSettle();
      expect(find.byType(DiaryInputModal), findsNothing);
      expect(store.attempts, isEmpty);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'a finger held through OS stop cannot erase and accessibility can reset with a tap',
    (t) async {
      await verifiedMembership();
      final store = await mount(t);
      await open(t, 'voice');
      await event(tokens.single, '追記', ready: true);
      await listen(t);
      final mic = t.getRect(find.byKey(const ValueKey('voice-stop')));
      final finger = await t.startGesture(
        mic.bottomCenter + const Offset(-89, 46),
      );
      await event(tokens.single, '追記', done: true);
      await t.pumpAndSettle();
      await t.pump(const Duration(milliseconds: 550));
      await finger.up();
      expect(field(t).controller!.text, '追記');
      final node = t.getSemantics(find.byKey(const ValueKey('input-redo')));
      node.owner!.performAction(node.id, ui.SemanticsAction.tap);
      await t.pumpAndSettle();
      expect(field(t).controller!.text, isEmpty);
      expect(store.attempts, isEmpty);
      expect(tokens, hasLength(1));
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('record the shared voice control from idle to stop', (t) async {
    if (Platform.environment['VOICE_FRAMES'] == null) return;
    await verifiedMembership();
    await mount(t, size: const Size(393, 852), score: 92);
    t.view.padding = t.view.viewPadding = const FakeViewPadding(
      top: 118,
      bottom: 68,
    );
    await t.tap(find.byKey(const ValueKey('choose-voice')));
    await t.pumpAndSettle();
    await capture(t, 'movie-wait');
    final id = tokens.single;
    await event(id, '', ready: true);
    await t.pumpAndSettle();
    await capture(t, 'movie-ready');
    const lines = [
      '今日は',
      '今日は海まで',
      '今日は海まで散歩した',
      '今日は海まで散歩した。',
      '今日は海まで散歩した。\n風が',
      '今日は海まで散歩した。\n風が気持ち',
      '今日は海まで散歩した。\n風が気持ちよかった',
      '今日は海まで散歩した。\n風が気持ちよかった。',
    ];
    for (int part = 0; part < 2; part++) {
      for (int frame = 0; frame < 42; frame++) {
        const levels = [
          0.0,
          .12,
          .3,
          .68,
          .85,
          .37,
          .2,
          .1,
          .24,
          .55,
          1.0,
          .7,
          .33,
          .06,
          0.0,
          0.0,
          0.0,
          0.0,
        ];
        await event(
          id,
          lines[part * 4 + frame ~/ 11],
          level: levels[frame % levels.length],
        );
        if (frame % 11 == 0) {
          await event(id, lines[part * 4 + frame ~/ 11], ready: true);
        }
        await t.pump(const Duration(milliseconds: 40));
        await capture(t, 'movie-$part-$frame', settle: false);
      }
      await event(id, lines[part * 4 + 3], level: 0);
      await t.pump(const Duration(milliseconds: 50));
      await capture(t, 'movie-pause$part');
    }
    await t.tap(find.byKey(const ValueKey('voice-wave')));
    await t.pumpAndSettle();
    await capture(t, 'movie-stop');
    await t.pumpWidget(const SizedBox());
  });
}
