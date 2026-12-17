import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/services/ads.dart';
import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/ui/theme.dart';

import 'editor_test.dart' show MemoryStore;

class FixedLayoutAds extends DiaryAds {
  FixedLayoutAds(super.store);
  @override
  Future<bool> initialize() async => false;
  @override
  Future<void> preloadInterstitial() async {}
  @override
  Future<void> returnHome() async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CharacterCatalog catalog;
  final comparisons = <Map<String, dynamic>>[];
  const voice = MethodChannel('com.daitaina.oshaberi/voice');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUpAll(() async {
    catalog = CharacterCatalog(
      jsonMap(
        jsonDecode(await rootBundle.loadString('assets/characters.json')),
      ),
    );
    if (Platform.isMacOS) {
      final font = Directory('/System/Library/Fonts').listSync().firstWhere(
        (f) => f.path.contains(' W3.ttc') && f.path.contains('角'),
      );
      final bytes = await File(font.path).readAsBytes();
      await (FontLoader(
        'Roboto',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  tearDown(() => messenger.setMockMethodCallHandler(voice, null));
  tearDownAll(() async {
    final dir = Platform.environment['FIXED_LAYOUT_QA'];
    if (dir != null && comparisons.isNotEmpty) {
      await File(
        '$dir/rect-comparisons.json',
      ).writeAsString(const JsonEncoder.withIndent('  ').convert(comparisons));
    }
  });

  Future<MemoryStore> mount(
    WidgetTester tester, {
    int drafts = 0,
    bool manual = true,
    Size size = const Size(390, 844),
    double scale = 1,
    bool capture = false,
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    tester.view.padding = const FakeViewPadding(top: 48, bottom: 68);
    tester.view.viewPadding = const FakeViewPadding(top: 48, bottom: 68);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    addTearDown(tester.view.resetViewInsets);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final store = MemoryStore();
    store.current = store.current.copy(
      settings: DiarySettings({
        ...store.state.settings.stored,
        'selectedCharacterId': 'miria',
        'scoreInputMethod': manual ? 'manual' : 'voice',
        'contentInputMethod': manual ? 'manual' : 'voice',
      }),
      drafts: {
        for (var i = 0; i < drafts; i++)
          dateKey(DateTime(2026, 12, 1).subtract(Duration(days: i))): {
            'targetDate': dateKey(
              DateTime(2026, 12, 1).subtract(Duration(days: i)),
            ),
            'phase': 'content',
            'score': '80',
            'content': '書きかけ$i',
            'characterId': 'miria',
          },
      },
    );
    if (capture) {
      store.current = store.current.copy(
        entries: {
          for (final item in store.state.entries.entries)
            item.key: DiaryEntry({
              ...item.value.fields,
              'content': '公園を散歩し、楽しい一日を過ごしました。',
            }),
        },
      );
    }
    final ads = FixedLayoutAds(store);
    final theme = DiaryTheme.light;
    final app = capture
        ? MaterialApp(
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
            home: DiaryShell(store: store, catalog: catalog, ads: ads),
          )
        : DiaryApp(store: store, catalog: catalog, ads: ads);
    await tester.pumpWidget(
      RepaintBoundary(key: const ValueKey('fixed-layout-screen'), child: app),
    );
    await tester.pumpAndSettle();
    return store;
  }

  Rect rect(WidgetTester tester, String key) =>
      tester.getRect(find.byKey(ValueKey(key)));
  List<double> values(Rect rect) => [
    rect.left,
    rect.top,
    rect.width,
    rect.height,
  ];
  void same(Rect before, Rect after) {
    for (var i = 0; i < 4; i++) {
      expect(values(after)[i], closeTo(values(before)[i], .01));
    }
  }

  Future<void> openEditor(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('home-write')));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'standard Home stays at adopted 313 height and exact scene rectangles survive 0 1 40 drafts and score/content transition',
    (tester) async {
      Rect? baselinePortrait, baselineBubble;
      for (final count in [0, 1, 40]) {
        await mount(tester, drafts: count);
        final portrait = rect(tester, 'home-portrait'),
            bubble = rect(tester, 'home-comment');
        expect(portrait.height, 313);
        expect(portrait.top, 72);
        expect(bubble.height, 130);
        expect(bubble.top, 395);
        if (baselinePortrait != null) {
          same(baselinePortrait, portrait);
          same(baselineBubble!, bubble);
        }
        baselinePortrait = portrait;
        baselineBubble = bubble;
        expect(find.text('カレンダーを見る'), findsNothing);
        expect(
          rect(tester, 'home-write').height,
          greaterThanOrEqualTo(count == 0 ? 112 : 56),
        );
        await openEditor(tester);
        same(portrait, rect(tester, 'editor-portrait'));
        same(bubble, rect(tester, 'editor-comment'));
        expect(
          tester.getSize(find.byTooltip('戻る')).height,
          greaterThanOrEqualTo(48),
        );
        expect(find.byType(DiaryAdBanner), findsNothing);
        expect(find.byType(NavigationBar), findsNothing);
        expect(
          tester
              .widget<CharacterPortrait>(
                find.byKey(const ValueKey('editor-portrait')),
              )
              .assetPath,
          'assets/characters/miria-approved/miria_normal.png',
        );
        await tester.enterText(find.byType(TextField), '80');
        await tester.tap(find.text('この点数で次へ'));
        await tester.pumpAndSettle();
        same(portrait, rect(tester, 'editor-portrait'));
        same(bubble, rect(tester, 'editor-comment'));
        await tester.enterText(find.byType(TextField), '本文の入力を保持します');
        await tester.ensureVisible(find.text('日記を確認する'));
        await tester.pumpAndSettle();
        same(portrait, rect(tester, 'editor-portrait'));
        same(bubble, rect(tester, 'editor-comment'));
        comparisons.add({
          'viewport': [390, 844],
          'textScale': 1,
          'drafts': count,
          'homePortrait': values(portrait),
          'editorPortrait': values(rect(tester, 'editor-portrait')),
          'homeBubble': values(bubble),
          'editorBubble': values(rect(tester, 'editor-comment')),
          'maximumRectDifference': 0,
        });
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  testWidgets(
    'small enlarged initial scene matches Home while lower controls scroll independently',
    (tester) async {
      await mount(tester, size: const Size(320, 568), scale: 1.3, drafts: 40);
      final portrait = rect(tester, 'home-portrait'),
          bubble = rect(tester, 'home-comment');
      expect(portrait.height, greaterThan(24));
      await openEditor(tester);
      same(portrait, rect(tester, 'editor-portrait'));
      same(bubble, rect(tester, 'editor-comment'));
      await tester.enterText(find.byType(TextField), '82');
      await tester.ensureVisible(find.text('この点数で次へ'));
      await tester.tap(find.text('この点数で次へ'));
      await tester.pumpAndSettle();
      same(portrait, rect(tester, 'editor-portrait'));
      same(bubble, rect(tester, 'editor-comment'));
      await tester.ensureVisible(find.text('日記を確認する'));
      expect(find.text('日記を確認する').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      comparisons.add({
        'viewport': [320, 568],
        'textScale': 1.3,
        'drafts': 40,
        'homePortrait': values(portrait),
        'editorPortrait': values(rect(tester, 'editor-portrait')),
        'homeBubble': values(bubble),
        'editorBubble': values(rect(tester, 'editor-comment')),
        'maximumRectDifference': 0,
      });
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'keyboard scrolls the unchanged scene size for input access and restores exact rectangles on dismissal',
    (tester) async {
      final store = await mount(tester);
      final portrait = rect(tester, 'home-portrait'),
          bubble = rect(tester, 'home-comment');
      await openEditor(tester);
      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), '87');
      final fieldState = tester.state(find.byType(TextField));
      tester.view.viewInsets = const FakeViewPadding(bottom: 600);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('editor-keyboard-scroll')),
        findsOneWidget,
      );
      expect(identical(tester.state(find.byType(TextField)), fieldState), true);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '87',
      );
      expect(rect(tester, 'editor-portrait').height, portrait.height);
      expect(rect(tester, 'editor-comment').height, bubble.height);
      final keyboardPortrait = rect(tester, 'editor-portrait');
      final keyboardBubble = rect(tester, 'editor-comment');
      final fieldRect = tester.getRect(find.byType(TextField));
      expect(fieldRect.top, greaterThanOrEqualTo(64));
      expect(fieldRect.bottom, lessThanOrEqualTo(544));
      await tester.ensureVisible(find.text('この点数で次へ'));
      await tester.pumpAndSettle();
      expect(
        tester.getRect(find.text('この点数で次へ')).bottom,
        lessThanOrEqualTo(544),
      );
      FocusManager.instance.primaryFocus?.unfocus();
      tester.view.viewInsets = const FakeViewPadding();
      await tester.pumpAndSettle();
      same(portrait, rect(tester, 'editor-portrait'));
      same(bubble, rect(tester, 'editor-comment'));
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '87',
      );
      await tester.tap(find.byTooltip('戻る'));
      await tester.pumpAndSettle();
      expect(store.state.drafts[targetDate(DateTime.now())]!['score'], '87');
      comparisons.add({
        'condition': 'keyboard input priority',
        'viewport': [390, 844],
        'keyboardHeight': 300,
        'keyboardTop': 544,
        'portraitBefore': values(portrait),
        'portraitDuring': values(keyboardPortrait),
        'bubbleBefore': values(bubble),
        'bubbleDuring': values(keyboardBubble),
        'fieldWhileKeyboard': values(fieldRect),
        'globalPositionFixedWhileKeyboard': false,
        'intrinsicSizesPreserved': true,
        'exactRectanglesRestoredOnDismissal': true,
        'scorePreserved': '87',
      });
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'shared voice partial/final and manual switch keep token-bound text and scene',
    (tester) async {
      String? token;
      messenger.setMockMethodCallHandler(voice, (call) async {
        if (call.method == 'start') {
          token = (call.arguments as Map)['token'] as String;
        }
        return true;
      });
      Future<void> event(Map<String, dynamic> args) async {
        final done = Completer<void>();
        messenger.handlePlatformMessage(
          voice.name,
          voice.codec.encodeMethodCall(
            MethodCall('event', {'token': token, ...args}),
          ),
          (_) => done.complete(),
        );
        await done.future;
      }

      final store = await mount(tester, manual: false);
      final portrait = rect(tester, 'home-portrait'),
          bubble = rect(tester, 'home-comment');
      await openEditor(tester);
      await tester.tap(find.text('話して入力'));
      await tester.pumpAndSettle();
      expect(token, isNotNull);
      await event({'text': '八十', 'final': false});
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '八十',
      );
      await event({'text': '80', 'final': true, 'done': true});
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('文字で入力する'));
      await tester.tap(find.text('文字で入力する'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '80',
      );
      expect(store.state.settings.scoreInput, 'manual');
      same(portrait, rect(tester, 'editor-portrait'));
      same(bubble, rect(tester, 'editor-comment'));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'capture requested Home Calendar and first diary score screen at DPR2',
    (tester) async {
      final directory = Platform.environment['FIXED_LAYOUT_QA'];
      if (directory == null) return;
      Future<void> capture(String name) async {
        for (final element in find.byType(Image).evaluate()) {
          final image = element.widget as Image;
          await tester.runAsync(() => precacheImage(image.image, element));
        }
        await tester.pumpAndSettle();
        for (final element in find.byType(RawImage).evaluate()) {
          expect((element.widget as RawImage).image, isNotNull);
        }
        if (name != 'calendar') {
          expect(find.byType(RawImage), findsOneWidget);
          expect(
            tester.widget<RawImage>(find.byType(RawImage)).image,
            isNotNull,
          );
        }
        await tester.pump();
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('fixed-layout-screen')),
        );
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('$directory/$name.png')
              .writeAsBytes(data!.buffer.asUint8List());
          image.dispose();
        });
      }

      await mount(tester, capture: true, manual: false);
      final portrait = rect(tester, 'home-portrait'),
          bubble = rect(tester, 'home-comment');
      await capture('home');
      await tester.tap(find.text('カレンダー').last);
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      await capture('calendar');
      await tester.tap(find.text('ホーム').last);
      await tester.pumpAndSettle();
      await openEditor(tester);
      same(portrait, rect(tester, 'editor-portrait'));
      same(bubble, rect(tester, 'editor-comment'));
      await capture('editor-score');
      await tester.runAsync(
        () => File('$directory/screenshots.json').writeAsString(
          const JsonEncoder.withIndent('  ').convert({
            'logicalViewport': [390, 844],
            'devicePixelRatio': 2,
            'PNGSize': [780, 1688],
            'textScale': 1,
            'selectedCharacter': 'miria',
            'drafts': 0,
            'inputMode': 'voice, keyboard hidden, microphone idle',
            'homePortrait': values(portrait),
            'editorPortrait': values(rect(tester, 'editor-portrait')),
            'homeBubble': values(bubble),
            'editorBubble': values(rect(tester, 'editor-comment')),
            'maximumRectDifference': 0,
            'source': 'Flutter widget-test rendering of production widgets with owned memory fixture; not Simulator/physical device',
          }),
        ),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
