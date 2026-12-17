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
  Future<void> returnHome({bool Function()? canPresent}) async {}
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
    final renderCatalog = capture
        ? CharacterCatalog({
            'characters': catalog.characters,
            'speech': jsonDecode(jsonEncode(catalog.speech)),
          })
        : catalog;
    if (capture) {
      final speech = jsonMap(renderCatalog.speech['miria']);
      final scoreCopy = (speech['askTodayScore'] as List)
          .cast<String>()
          .singleWhere((text) => text.contains(String.fromCharCode(10)));
      final resultCopy = (speech['normalScoreReactions'] as List)
          .cast<String>()
          .singleWhere((text) => text.contains(String.fromCharCode(10)));
      renderCatalog.speech['miria'] = {
        ...speech,
        'askTodayScore': [scoreCopy],
        'askYesterdayScore': [scoreCopy],
        'normalScoreReactions': [resultCopy],
      };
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
            home: DiaryShell(store: store, catalog: renderCatalog, ads: ads),
          )
        : DiaryApp(store: store, catalog: renderCatalog, ads: ads);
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

  for (final config in [
    (const Size(390, 844), 1.0),
    (const Size(320, 568), 1.3),
  ]) {
    testWidgets(
      'inline fixed scene ${config.$1} scale ${config.$2} and all controls visible',
      (t) async {
        for (final drafts in [0, 1, 40]) {
          await mount(t, size: config.$1, scale: config.$2, drafts: drafts);
          final portrait = rect(t, 'home-portrait'),
              bubble = rect(t, 'home-comment');
          final footer = t.getRect(find.byType(NavigationBar));
          if (config.$1.width == 390) {
            expect(portrait.height, 313);
            expect(portrait.top, 32);
          }
          expect(bubble.height, 130);
          expect(find.byKey(const ValueKey('home-title')), findsNothing);
          await openEditor(t);
          for (final action in ['この点数で次へ', '日記は書かない']) {
            same(portrait, rect(t, 'editor-portrait'));
            same(bubble, rect(t, 'editor-comment'));
            expect(find.byType(Scrollable), findsNothing);
            expect(t.getRect(find.byType(NavigationBar)), footer);
            expect(find.text(action).hitTestable(), findsOneWidget);
            await t.tap(find.text(action));
            await t.pumpAndSettle();
          }
          same(portrait, rect(t, 'editor-portrait'));
          same(bubble, rect(t, 'editor-comment'));
          expect(find.byKey(const ValueKey('result-home')), findsNothing);
          expect(find.byType(Scrollable), findsNothing);
          expect(t.takeException(), isNull);
          comparisons.add({
            'viewport': [config.$1.width, config.$1.height],
            'scale': config.$2,
            'drafts': drafts,
            'portrait': values(portrait),
            'bubble': values(bubble),
            'maximumRectDifference': 0,
          });
          await t.pumpWidget(const SizedBox());
        }
      },
    );
  }
  testWidgets(
    'voice partial stops and persists before tab switch, late final cannot change another date',
    (t) async {
      String? token;
      messenger.setMockMethodCallHandler(voice, (call) async {
        if (call.method == 'start') {
          token = (call.arguments as Map)['token'] as String;
          return true;
        }
        return null;
      });
      final store = await mount(t, manual: false);
      await openEditor(t);
      await t.tap(find.text('この点数で次へ'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('choose-voice')));
      await t.pumpAndSettle();
      Future<void> event(String text, {bool done = false}) async {
        final complete = Completer<void>();
        messenger.handlePlatformMessage(
          voice.name,
          voice.codec.encodeMethodCall(
            MethodCall('event', {
              'token': token,
              'text': text,
              'done': done,
              'final': done,
            }),
          ),
          (_) => complete.complete(),
        );
        await complete.future;
      }

      await event('途中の本文');
      await t.pump();
      await t.tap(find.text('カレンダー').last);
      await t.pump();
      await event('確定した本文', done: true);
      await t.pumpAndSettle();
      final date = targetDate(DateTime.now());
      expect(store.state.drafts[date]!['content'], '確定した本文');
      await event('古い遅延本文', done: true);
      await t.pump();
      expect(store.state.drafts[date]!['content'], '確定した本文');
      await t.tap(find.text('ホーム').last);
      await t.pumpAndSettle();
      expect(find.byType(DiaryEditor), findsNothing);
      await t.tap(find.byKey(const ValueKey('home-drafts')));
      await t.pumpAndSettle();
      expect(find.byType(DiaryEditor), findsOneWidget);
      expect(find.byType(Scrollable), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'draft failure keeps inline content and tab until retry succeeds',
    (t) async {
      final store = await mount(t);
      await openEditor(t);
      t.widget<Slider>(find.byType(Slider)).onChanged!(87);
      await t.pump();
      store.failDraft = true;
      await t.tap(find.text('カレンダー').last);
      await t.pumpAndSettle();
      expect(
        t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
      expect(t.widget<Slider>(find.byType(Slider)).value, 87);
      store.failDraft = false;
      await t.tap(find.text('カレンダー').last);
      await t.pumpAndSettle();
      expect(
        t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        1,
      );
      expect(store.state.drafts[targetDate(DateTime.now())]!['score'], '87');
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'small fixed navigation reaches all 20 characters and 30 themes with footer retained',
    (t) async {
      await mount(t, size: const Size(320, 568), scale: 1.3);
      final footer = t.getRect(find.byType(NavigationBar));
      await t.tap(find.text('キャラクター').last);
      await t.pumpAndSettle();
      final ids = <String>{};
      for (var i = 0; i < 20; i++) {
        ids.add(t.widget<CharacterPortrait>(find.byType(CharacterPortrait)).id);
        expect(find.byType(Scrollable), findsNothing);
        expect(t.getRect(find.byType(NavigationBar)), footer);
        expect(t.takeException(), isNull);
        if (i < 19) {
          await t.tap(find.byTooltip('次のページ').last);
          await t.pumpAndSettle();
        }
      }
      expect(ids.length, 20);
      await t.tap(find.text('設定').last);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('次のページ').last);
      await t.pumpAndSettle();
      await t.tap(find.text('カラーテーマ'));
      await t.pumpAndSettle();
      final themes = <String>{};
      for (var i = 0; i < 31; i++) {
        for (final e in find.byType(InkWell).evaluate()) {
          final key = e.widget.key;
          if (key is ValueKey<String> && key.value.startsWith('theme-')) {
            themes.add(key.value);
          }
        }
        expect(find.byType(Scrollable), findsNothing);
        expect(t.getRect(find.byType(NavigationBar)), footer);
        expect(t.takeException(), isNull);
        if (i < 30) {
          await t.tap(find.byTooltip('次のページ').last);
          await t.pumpAndSettle();
        }
      }
      expect(themes.length, 30);
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('render smartphone score choice and saved result for review', (
    t,
  ) async {
    final dir = Platform.environment['FIXED_LAYOUT_QA'];
    if (dir == null) return;
    await mount(t, capture: true, manual: false);
    Future<void> capture(String name, {String? directory}) async {
      final portrait = find.byType(CharacterPortrait);
      final image = t.widget<Image>(
        find.descendant(of: portrait, matching: find.byType(Image)),
      );
      await t.runAsync(() => precacheImage(image.image, t.element(portrait)));
      await t.pumpAndSettle();
      expect(
        t
            .widget<RawImage>(
              find.descendant(of: portrait, matching: find.byType(RawImage)),
            )
            .image,
        isNotNull,
      );
      final boundary = t.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('fixed-layout-screen')),
      );
      await t.runAsync(() async {
        final frame = await boundary.toImage(pixelRatio: 2);
        final bytes = await frame.toByteData(format: ui.ImageByteFormat.png);
        await File('${directory ?? dir}/$name.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        frame.dispose();
      });
    }

    await openEditor(t);
    await capture('score');
    await t.tap(find.text('この点数で次へ'));
    await t.pumpAndSettle();
    String? captureToken;
    messenger.setMockMethodCallHandler(voice, (call) async {
      if (call.method == 'start') {
        captureToken = (call.arguments as Map)['token'] as String;
        return true;
      }
      return null;
    });
    await capture('choice');
    await t.tap(find.byKey(const ValueKey('choose-voice')));
    await t.pumpAndSettle();
    final finalReceived = Completer<void>();
    messenger.handlePlatformMessage(
      voice.name,
      voice.codec.encodeMethodCall(
        MethodCall('event', {
          'token': captureToken,
          'text': '公園を散歩して、穏やかに過ごしました。',
          'done': true,
          'final': true,
        }),
      ),
      (_) => finalReceived.complete(),
    );
    await finalReceived.future;
    await t.pumpAndSettle();

    await t.tap(find.byKey(const ValueKey('finish-content')));
    await t.pumpAndSettle();
    await capture('result');
    await t.pumpWidget(const SizedBox());
    final expressionDir = Platform.environment['EXPRESSION_QA'];
    if (expressionDir != null) {
      for (final score in [0, 80]) {
        await mount(t, capture: true, manual: false);
        await openEditor(t);
        t.widget<Slider>(find.byType(Slider)).onChanged!(score.toDouble());
        await t.pump();
        await t.tap(find.text('この点数で次へ'));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('skip-content')));
        await t.pumpAndSettle();
        await capture('result-$score', directory: expressionDir);
        await t.pumpWidget(const SizedBox());
      }
    }
  });
}
