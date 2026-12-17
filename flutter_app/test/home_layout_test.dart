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
import 'package:oshaberi_nikki/services/ads.dart';
import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/ui/theme.dart';

import 'banner_test.dart' show LayoutStore;
import 'fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Map<String, dynamic> data;
  final metrics = <Map<String, dynamic>>[];
  setUpAll(() async {
    data = jsonMap(
      jsonDecode(await rootBundle.loadString('assets/characters.json')),
    );
    // Use real Japanese glyph metrics for the local layout check, rather than
    // the test engine's square Ahem glyphs. No font is added to the app.
    if (Platform.isMacOS) {
      final font = Directory('/System/Library/Fonts').listSync().firstWhere(
        (f) => f.path.contains(' W3.ttc') && f.path.contains('角'),
      );
      final bytes = await File(font.path).readAsBytes();
      await (FontLoader(
        'Roboto',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      await (FontLoader(
        'Ahem',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  setUp(() {
    messenger.setMockMethodCallHandler(instanceManager.channel, (call) async {
      if (call.method == 'MobileAds#initialize') {
        return InitializationStatus({});
      }
      return null;
    });
  });
  tearDown(
    () => messenger.setMockMethodCallHandler(instanceManager.channel, null),
  );
  tearDownAll(() async {
    final directory = Platform.environment['HOME_LAYOUT_QA'];
    if (directory != null && metrics.isNotEmpty) {
      await File('$directory/layout-metrics.json')
          .writeAsString(const JsonEncoder.withIndent('  ').convert(metrics));
    }
  });

  Map<String, Map<String, dynamic>> drafts(int count) => {
    for (var i = 0; i < count; i++)
      dateKey(DateTime(2026, 12, 1).subtract(Duration(days: i))): {
        'targetDate': dateKey(
          DateTime(2026, 12, 1).subtract(Duration(days: i)),
        ),
        'phase': 'content',
        'score': '80',
        'content': '書きかけ本文 $i',
        'characterId': 'miria',
      },
  };

  Future<LayoutStore> mount(
    WidgetTester tester,
    Size size,
    double scale,
    String id,
    int draftCount, {
    bool written = false,
    bool capture = false,
    double dpr = 1,
  }) async {
    tester.view.physicalSize = size * dpr;
    tester.view.devicePixelRatio = dpr;
    tester.view.padding = FakeViewPadding(top: 24 * dpr, bottom: 34 * dpr);
    tester.view.viewPadding = FakeViewPadding(top: 24 * dpr, bottom: 34 * dpr);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    final catalogData = jsonMap(jsonDecode(jsonEncode(data)));
    final speeches = jsonMap(catalogData['speech']);
    final speech = jsonMap(speeches[id]);
    const kinds = [
      'morningGreetings',
      'afternoonComments',
      'nightGreetings',
      'alreadyWrittenComments',
    ];
    final greetings = [
      for (final kind in kinds) ...(speech[kind] as List).cast<String>(),
    ]..sort((a, b) => b.length.compareTo(a.length));
    for (final kind in kinds) {
      speech[kind] = [greetings.first];
    }
    speeches[id] = speech;
    catalogData['speech'] = speeches;
    final store = LayoutStore();
    final date = targetDate(DateTime.now());
    store.current = store.current.copy(
      settings: DiarySettings({
        ...store.state.settings.stored,
        'selectedCharacterId': id,
        'unlockedCharacterIds': [id],
      }),
      drafts: drafts(draftCount),
      entries: written ? {date: DiaryEntry(entryFields(date: date))} : {},
    );
    final catalog = CharacterCatalog(catalogData);
    // The engine uses Ahem for a TextStyle with no explicit font family.
    // Resolve that family for the capture only; production geometry and all
    // behavioral/layout checks still use DiaryApp and its unmodified theme.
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
            home: DiaryShell(
              store: store,
              catalog: catalog,
              ads: DiaryAds(store),
            ),
          )
        : DiaryApp(store: store, catalog: catalog, ads: DiaryAds(store));
    await tester.pumpWidget(
      RepaintBoundary(key: const ValueKey('home-test-screen'), child: app),
    );
    await tester.pumpAndSettle();
    return store;
  }

  void reset(WidgetTester tester) {
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  void checkVisible(WidgetTester tester, Finder finder, Rect bounds) {
    final rect = tester.getRect(finder);
    expect(rect.left, greaterThanOrEqualTo(bounds.left - .1));
    expect(rect.right, lessThanOrEqualTo(bounds.right + .1));
    expect(rect.top, greaterThanOrEqualTo(bounds.top - .1));
    expect(rect.bottom, lessThanOrEqualTo(bounds.bottom + .1));
    expect(finder.hitTestable(), findsOneWidget);
  }

  for (final configuration in [
    (const Size(320, 568), 1.0),
    (const Size(320, 568), 1.3),
    (const Size(375, 667), 1.3),
    (const Size(390, 844), 1.8),
    (const Size(430, 932), 2.0),
  ]) {
    testWidgets(
      'home fits ${configuration.$1} text ${configuration.$2} with all characters and 40 drafts',
      (tester) async {
        reset(tester);
        for (final c in data['characters'] as List) {
          final id = c['id'] as String;
          await mount(tester, configuration.$1, configuration.$2, id, 40);
          final home = find.byKey(const ValueKey('diary-home'));
          final bounds = tester.getRect(home);
          expect(
            find.descendant(of: home, matching: find.byType(Scrollable)),
            findsNothing,
          );
          expect(find.textContaining(RegExp(r'\d+月\d+日の日記')), findsNothing);
          for (final f in [
            find.text('日記を書く'),
            find.text('カレンダーを見る'),
            find.byKey(const ValueKey('home-drafts')),
            find.byType(SpeechBubble),
          ]) {
            checkVisible(tester, f, bounds);
          }
          final portrait = tester.getRect(
            find.byKey(const ValueKey('home-portrait')),
          );
          expect(portrait.height, greaterThan(24), reason: id);
          final calendar = tester.getRect(
            find.byKey(const ValueKey('home-calendar')),
          );
          final write = tester.getRect(
            find.byKey(const ValueKey('home-write')),
          );
          final lastRow = tester.getRect(
            find.byKey(const ValueKey('home-drafts')),
          );
          expect((bounds.bottom - lastRow.bottom), lessThanOrEqualTo(8.1));
          expect(calendar.top - write.bottom, greaterThanOrEqualTo(8));
          final image = tester.widget<Image>(
            find.descendant(
              of: find.byKey(const ValueKey('home-portrait')),
              matching: find.byType(Image),
            ),
          );
          expect(image.fit, BoxFit.contain);
          expect(
            tester.getRect(find.byKey(const ValueKey('home-title'))).top,
            greaterThanOrEqualTo(24),
          );
          final banner = tester.getRect(
            find.byKey(const ValueKey('diary-banner-slot')),
          );
          final nav = tester.getRect(find.byType(NavigationBar));
          expect(bounds.bottom, lessThanOrEqualTo(nav.top));
          expect(banner.top - nav.bottom, 25);
          expect(banner.height, 50);
          expect(banner.bottom, configuration.$1.height - 34);
          expect(tester.takeException(), isNull, reason: id);
          metrics.add({
            'width': configuration.$1.width,
            'height': configuration.$1.height,
            'textScale': configuration.$2,
            'character': id,
            'draftCount': 40,
            'portraitHeight': portrait.height,
            'homeHeight': bounds.height,
            'speechHeight': tester.getSize(find.byType(SpeechBubble)).height,
          });
          await tester.pumpWidget(const SizedBox());
        }
      },
    );
  }

  testWidgets(
    'home never scrolls and every draft remains reachable, including the oldest',
    (tester) async {
      reset(tester);
      final store = await mount(tester, const Size(390, 844), 1, 'miria', 40);
      final before = jsonEncode(store.state.drafts);
      final button = find.text('日記を書く');
      final rect = tester.getRect(button);
      await tester.drag(
        find.byKey(const ValueKey('diary-home')),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      expect(tester.getRect(button), rect);
      await tester.tap(find.byKey(const ValueKey('home-drafts')));
      await tester.pumpAndSettle();
      expect(find.byType(SimpleDialog), findsOneWidget);
      expect(jsonEncode(store.state.drafts), before);
      final oldest = store.state.drafts.keys.toList()..sort();
      await tester.scrollUntilVisible(
        find.text(oldest.first),
        300,
        scrollable: find.descendant(
          of: find.byType(SimpleDialog),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(find.text(oldest.first));
      await tester.pumpAndSettle();
      expect(
        tester.widget<DiaryEditor>(find.byType(DiaryEditor)).date,
        oldest.first,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '書きかけ本文 39',
      );
      expect(store.state.drafts.length, 40);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'zero or one draft and written entry keep the start/calendar/resume actions',
    (tester) async {
      reset(tester);
      await mount(tester, const Size(320, 568), 1, 'miria', 0, written: true);
      expect(find.text('書いた日記を見る').hitTestable(), findsOneWidget);
      expect(find.byKey(const ValueKey('home-drafts')), findsNothing);
      await tester.tap(find.text('カレンダーを見る'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      await tester.pumpWidget(const SizedBox());
      await mount(tester, const Size(320, 568), 1, 'miria', 1);
      await tester.tap(find.byKey(const ValueKey('home-drafts')));
      await tester.pumpAndSettle();
      expect(find.byType(SimpleDialog), findsNothing);
      expect(
        tester.widget<DiaryEditor>(find.byType(DiaryEditor)).date,
        '2026-12-01',
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '書きかけ本文 0',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('render normal and small enlarged home for visual review', (
    tester,
  ) async {
    reset(tester);
    final directory = Platform.environment['HOME_LAYOUT_QA'];
    if (directory == null) return;
    for (final c in [
      (const Size(390, 844), 1.0, 'miria-home'),
      (const Size(320, 568), 1.3, 'miria-home-small-enlarged'),
    ]) {
      await mount(
        tester,
        c.$1,
        c.$2,
        'miria',
        c.$3 == 'miria-home' ? 0 : 40,
        capture: true,
        dpr: 2,
      );
      expect(
        tester
            .widget<CharacterPortrait>(
              find.byKey(const ValueKey('home-portrait')),
            )
            .assetPath,
        'assets/characters/miria-approved/miria_normal.png',
      );
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('home-test-screen')),
      );
      final portrait = tester.getRect(
        find.byKey(const ValueKey('home-portrait')),
      );
      final paintedHeight = portrait.height < portrait.width * 4 / 3
          ? portrait.height
          : portrait.width * 4 / 3;
      if (c.$3 == 'miria-home') {
        expect(paintedHeight, greaterThan(230));
      }
      final image = tester.widget<Image>(
        find.descendant(
          of: find.byKey(const ValueKey('home-portrait')),
          matching: find.byType(Image),
        ),
      );
      expect(image.fit, BoxFit.contain);
      await tester.runAsync(
        () => precacheImage(
          image.image,
          tester.element(find.byKey(const ValueKey('home-portrait'))),
        ),
      );
      await tester.pumpAndSettle();
      final decoded = tester
          .widget<RawImage>(
            find.descendant(
              of: find.byKey(const ValueKey('home-portrait')),
              matching: find.byType(RawImage),
            ),
          )
          .image;
      expect(decoded, isNotNull);
      final decodedSize = [decoded!.width, decoded.height];
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$directory/${c.$3}.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
        await File('$directory/${c.$3}-metrics.json').writeAsString(
          const JsonEncoder.withIndent('  ').convert({
            'logicalViewport': [c.$1.width, c.$1.height],
            'textScale': c.$2,
            'devicePixelRatio': 2,
            'decodedAssetPixels': decodedSize,
            'PNGSize': [c.$1.width * 2, c.$1.height * 2],
            'portraitBox': [
              portrait.left,
              portrait.top,
              portrait.width,
              portrait.height,
            ],
            'paintedCanvasHeight': paintedHeight,
            'paintedCanvasWidth': paintedHeight * 3 / 4,
            'alphaVisibleHeight': paintedHeight * (1448 - 11) / 1448,
            'previousPortraitMax': 230,
            'fit': 'contain',
          }),
        );
      });
      await tester.pumpWidget(const SizedBox());
    }
  });
}
