import 'grid_order.dart';
import 'billing_fixture.dart' as billing;

import 'package:oshaberi_nikki/services/subscription.dart';

import 'package:oshaberi_nikki/services/character_access.dart';
import 'package:oshaberi_nikki/ui/theme_settings.dart';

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
  Future<void> beforeResult({
    bool Function()? canPresent,
    void Function()? onCovered,
  }) async {}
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
    double safeTop = 24,
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    tester.view.padding = FakeViewPadding(top: safeTop * 2, bottom: 68);
    tester.view.viewPadding = FakeViewPadding(top: safeTop * 2, bottom: 68);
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
          .firstWhere((text) => text.contains(String.fromCharCode(10)));
      final resultCopy = (speech['normalScoreReactions'] as List)
          .cast<String>()
          .firstWhere((text) => text.contains(String.fromCharCode(10)));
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

  testWidgets('short and empty diary bodies stay still without a hint', (
    t,
  ) async {
    for (final value in ['', '朝の散歩\n気持ちよかった']) {
      await t.pumpWidget(
        MaterialApp(
          theme: DiaryTheme.light,
          home: Scaffold(
            body: SizedBox(
              width: 345,
              height: 162,
              child: DiaryResultPanel(score: 50, content: value),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final scroll = find.byKey(const ValueKey('diary-body-scroll'));
      if (value.isEmpty) {
        expect(scroll, findsNothing);
        expect(find.byKey(const ValueKey('diary-body-hint')), findsNothing);
        expect(
          t.widget<Text>(find.byKey(const ValueKey('diary-body-text'))).data,
          '',
        );
        continue;
      }
      await t.drag(scroll, const Offset(0, -50));
      await t.pumpAndSettle();
      final position = t
          .state<ScrollableState>(
            find.descendant(of: scroll, matching: find.byType(Scrollable)),
          )
          .position;
      expect(position.maxScrollExtent, 0);
      expect(position.pixels, 0);
      expect(find.byType(Scrollbar), findsNothing);
      final painter =
          t
                  .widget<CustomPaint>(
                    find.byKey(const ValueKey('diary-body-hint')),
                  )
                  .painter
              as dynamic;
      expect(painter.visible, false);
      expect(
        t.widget<Text>(find.byKey(const ValueKey('diary-body-text'))).data,
        value,
      );
    }
  });
  for (final paid in [false, true]) {
    for (final small in [false, true]) {
      testWidgets('continuous diary body paid=$paid small=$small', (t) async {
        await billing.verifiedMembership(paid: paid);
        await mount(
          t,
          capture: true,
          size: small ? const Size(320, 568) : const Size(393, 852),
          safeTop: 59,
          scale: small ? 1.6 : 1,
        );
        final lines = [
          '朝は少し早く目が覚めた',
          '窓からやわらかな光が差していた',
          '久しぶりに近くの公園まで歩いた',
          '池のそばで白い鳥を見かけた',
          '帰りに小さなパン屋に寄った',
          '焼きたての香りがうれしかった',
          '午後は読みかけの本を開いた',
          '気づけばもう夕方だった',
          '夕食のあと家族と電話した',
          '週末にまた会う約束をした',
          '明日は少しゆっくりしたい',
          '最後に温かいお茶を飲んだ',
        ];
        final text = lines.join('\n');
        await openEditor(t);
        await t.tap(find.text('この点数で次へ'));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('choose-manual')));
        await t.pumpAndSettle();
        await t.enterText(find.byKey(const ValueKey('modal-input')), text);
        await t.tap(find.byKey(const ValueKey('input-ok')));
        await t.pumpAndSettle();
        final frame = find.byKey(const ValueKey('result-content-frame'));
        final viewport = find.byKey(const ValueKey('diary-body-scroll'));
        final body = find.byKey(const ValueKey('diary-body-text'));
        final hint = find.byKey(const ValueKey('diary-body-hint'));
        bool visible() =>
            (t.widget<CustomPaint>(hint).painter as dynamic).visible as bool;
        final box = t.getRect(frame);
        final view = t.getRect(viewport);
        final menu = t.getRect(find.byType(NavigationBar));
        final score = t.getRect(find.byKey(const ValueKey('result-score')));
        expect(t.widget<Text>(body).data, text);
        expect(view.right, lessThan(t.getRect(hint).left));
        expect(find.byType(Scrollbar), findsNothing);
        expect(find.byTooltip('次のページ'), findsNothing);
        final rich = find.descendant(of: body, matching: find.byType(RichText));
        final paragraph = t.renderObject<RenderParagraph>(rich);
        final top = t.getTopLeft(body).dy;
        final offsets = [
          0,
          for (final m in RegExp('\n').allMatches(text)) m.end,
        ];
        int full = 0;
        for (final start in offsets) {
          final line = paragraph
              .getBoxesForSelection(
                TextSelection(baseOffset: start, extentOffset: start + 1),
                boxHeightStyle: ui.BoxHeightStyle.max,
              )
              .first;
          if (top + line.bottom <= view.bottom + .01) full++;
        }
        final out = Platform.environment['BODY_QA'];
        final label = '${paid ? "premium" : "free"}${small ? "-small" : ""}';
        Future<void> capture(String name) async {
          if (out == null) return;
          final face = find.byType(CharacterPortrait);
          final image = t.widget<Image>(
            find.descendant(of: face, matching: find.byType(Image)),
          );
          await t.runAsync(() => precacheImage(image.image, t.element(face)));
          await t.pumpAndSettle();
          final boundary = t.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('fixed-layout-screen')),
          );
          await t.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 3);
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            await File('$out/$label-$name.png')
                .writeAsBytes(data!.buffer.asUint8List());
            image.dispose();
          });
        }

        final scroll = t
            .state<ScrollableState>(
              find.descendant(of: viewport, matching: find.byType(Scrollable)),
            )
            .position;
        debugPrint(
          'BODY $label frame=$box view=$view full=$full textHeight=${paragraph.size.height} max=${scroll.maxScrollExtent}',
        );
        if (!small) {
          expect(full, 4);
          expect(box.size, const Size(345, 114));
          expect(view.size, const Size(313, 96));
          expect(paragraph.size.height, 264);
        }
        expect(visible(), isTrue);
        await capture('start');
        await t.drag(viewport, const Offset(0, -60));
        await t.pumpAndSettle();
        expect(scroll.pixels, greaterThan(0));
        scroll.jumpTo(scroll.maxScrollExtent);
        await t.pump();
        expect(visible(), isFalse);
        expect(t.getBottomLeft(body).dy, closeTo(view.bottom, .1));
        await capture('end');
        expect(t.getRect(frame), box);
        expect(t.getRect(viewport), view);
        expect(t.getRect(find.byType(NavigationBar)), menu);
        expect(t.getRect(find.byKey(const ValueKey('result-score'))), score);
        await t.drag(viewport, const Offset(0, 65));
        await t.pumpAndSettle();
        expect(visible(), isTrue);
        await t.tap(find.byKey(const ValueKey('result-score')));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('home-write')));
        await t.pumpAndSettle();
        expect(find.byType(SavedDiaryView), findsOneWidget);
        expect(find.byTooltip('戻る'), findsNothing);
        expect(t.getRect(frame), box);
        await t.tapAt(const Offset(24, 82));
        await t.pumpAndSettle();
        expect(find.byType(SavedDiaryView), findsOneWidget);
        await capture('read');
        await t.tap(find.byKey(const ValueKey('nav-action-0')));
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('diary-home')), findsOneWidget);
        await t.pumpWidget(const SizedBox());
      });
    }
  }
  for (final apple in [true, false]) {
    testWidgets('only active access removes the entire ad slot apple=$apple', (
      t,
    ) async {
      final original = subscription;
      final api = billing.Fake(apple);
      final session = Subscription(
        api,
        sales: true,
        clock: () => billing.start,
      );
      useSubscriptionForTest(session);
      addTearDown(() {
        session.dispose();
        useSubscriptionForTest(original);
      });
      await mount(t, size: const Size(393, 852), safeTop: 59);
      Rect nav() => t.getRect(find.byType(NavigationBar));
      final free = nav();
      final portrait = rect(t, 'home-portrait');
      final button = rect(t, 'home-write');
      final comment = rect(t, 'home-comment');
      expect(find.byType(DiaryAdBanner), findsOneWidget);
      expect(portrait.height, 286);
      api.offline = true;
      await session.refresh();
      await t.pumpAndSettle();
      expect(nav(), free);
      api.offline = false;
      api.current = billing.info(apple: apple);
      await session.refresh();
      await t.pumpAndSettle();
      expect(session.active, isTrue);
      expect(find.byType(DiaryAdBanner), findsNothing);
      const shift = Offset(0, 75);
      expect(nav(), free.shift(shift));
      expect(nav().bottom, 852 - 34);
      expect(rect(t, 'home-write'), button.shift(shift));
      expect(rect(t, 'home-comment'), comment.shift(shift));
      final paid = rect(t, 'home-portrait');
      expect(paid.topLeft, portrait.topLeft);
      expect(paid.height, 361);
      api.readGate = Completer<void>();
      final pending = session.refresh();
      await t.pump();
      expect(nav(), free.shift(shift));
      api.readGate!.complete();
      await pending;
      await t.pumpAndSettle();
      await openEditor(t);
      same(paid, rect(t, 'editor-portrait'));
      same(comment.shift(shift), rect(t, 'editor-comment'));
      api.current = billing.info(apple: apple, paid: false);
      await session.refresh();
      await t.pumpAndSettle();
      expect(session.active, isFalse);
      expect(nav(), free);
      same(portrait, rect(t, 'editor-portrait'));
      expect(find.byType(DiaryAdBanner), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    });
  }

  for (final size in [const Size(320, 568), const Size(430, 932)]) {
    testWidgets('premium scene and tabs stay above safe area $size', (t) async {
      await billing.verifiedMembership();
      await mount(t, size: size, scale: size.width == 320 ? 1.3 : 1);
      final nav = t.getRect(find.byType(NavigationBar));
      expect(nav.bottom, size.height - 34);
      expect(rect(t, 'home-write').bottom, lessThanOrEqualTo(nav.top));
      expect(rect(t, 'home-portrait').bottom, rect(t, 'home-comment').top);
      for (final index in [1, 2, 3, 0]) {
        t
            .widget<NavigationBar>(find.byType(NavigationBar))
            .onDestinationSelected!(index);
        await t.pumpAndSettle();
        expect(t.getRect(find.byType(NavigationBar)), nav);
        expect(find.byType(DiaryAdBanner), findsNothing);
        expect(t.takeException(), isNull);
      }
      await t.pumpWidget(const SizedBox());
    });
  }

  for (final config in [
    (const Size(390, 844), 1.0),
    (const Size(320, 568), 1.3),
  ]) {
    testWidgets(
      'inline fixed scene ${config.$1} scale ${config.$2} and all controls visible',
      (t) async {
        Rect? originalPortrait, originalBubble, originalAction;
        for (final drafts in [0, 1, 40]) {
          final store = await mount(
            t,
            size: config.$1,
            scale: config.$2,
            drafts: drafts,
          );
          final originalDrafts = jsonEncode(store.state.drafts);
          expect(find.byKey(const ValueKey('home-drafts')), findsNothing);
          expect(
            find.textContaining('\u7d9a\u304d\u3092\u66f8\u304f'),
            findsNothing,
          );
          expect(find.textContaining('\u66f8\u304d\u304b\u3051'), findsNothing);
          expect(
            t
                .widget<CharacterPortrait>(
                  find.byKey(const ValueKey('home-portrait')),
                )
                .aboveComment,
            isTrue,
          );
          final portrait = rect(t, 'home-portrait'),
              bubble = rect(t, 'home-comment');
          final footer = t.getRect(find.byType(NavigationBar));
          if (config.$1.width == 390) {
            expect(portrait.height, 313);
            expect(portrait.top, 32);
          }
          expect(bubble.height, 130);
          expect(bubble.top, portrait.bottom);
          final gap = config.$1.width == 390 ? 10.0 : 5.0;
          final action = rect(t, 'home-write');
          expect(action.top, bubble.bottom + 2 * gap);
          expect(action.height, config.$2 == 1.0 ? 152 : 154);
          if (originalPortrait != null) {
            same(originalPortrait, portrait);
            same(originalBubble!, bubble);
            same(originalAction!, action);
          }
          originalPortrait = portrait;
          originalBubble = bubble;
          originalAction = action;
          expect(jsonEncode(store.state.drafts), originalDrafts);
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
          expect(
            t
                .widget<CharacterPortrait>(
                  find.byKey(const ValueKey('editor-portrait')),
                )
                .aboveComment,
            isTrue,
          );
          same(portrait, rect(t, 'editor-portrait'));
          same(bubble, rect(t, 'editor-comment'));
          final frame = rect(t, 'result-content-frame');
          expect(frame.top, action.top - gap + 48);
          expect(frame.bottom, action.bottom);
          expect(frame.height, action.height - 48 + gap);
          expect(rect(t, 'result-score').center.dy, action.top - gap + 24);
          expect(t.getRect(find.byType(NavigationBar)), footer);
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
      await t.tap(find.byKey(const ValueKey('voice-start')));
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
      await t.binding.handlePopRoute();
      await t.pump();
      await event('確定した本文', done: true);
      await t.pumpAndSettle();
      await t.tap(find.text('カレンダー').last);
      await t.pumpAndSettle();
      final date = targetDate(DateTime.now());
      expect(
        jsonMap(store.state.drafts[date]!['pendingInput'])['text'],
        '確定した本文',
      );
      await event('古い遅延本文', done: true);
      await t.pump();
      expect(
        jsonMap(store.state.drafts[date]!['pendingInput'])['text'],
        '確定した本文',
      );
      await t.tap(find.text('ホーム').last);
      await t.pumpAndSettle();
      expect(find.byType(DiaryEditor), findsNothing);
      expect(find.byKey(const ValueKey('home-drafts')), findsNothing);
      await t.tap(find.byKey(const ValueKey('home-write')));
      await t.pumpAndSettle();
      expect(find.byType(DiaryEditor), findsOneWidget);
      await t.tap(find.byKey(const ValueKey('choose-voice')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('voice-start')));
      await t.pumpAndSettle();
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        '\u78ba\u5b9a\u3057\u305f\u672c\u6587',
      );
      await t.binding.handlePopRoute();
      await event('確定した本文', done: true);
      await t.pumpAndSettle();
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
  for (final small in [false, true]) {
    testWidgets(
      'Nagisa and Emi show the approved introductions in one line small=$small',
      (t) async {
        await mount(
          t,
          size: small ? const Size(320, 568) : const Size(393, 852),
          scale: small ? 1.3 : 1,
        );
        await t.tap(find.text('キャラクター').last);
        await t.pumpAndSettle();
        const copy = {'nagisa': '太陽みたいに明るいギャル', 'emi': '姉御肌で優しい関西人'};
        for (final id in gridOrder(t).where(copy.containsKey)) {
          final card = find.byKey(ValueKey('character-info-$id'));
          await t.scrollUntilVisible(
            card,
            180,
            scrollable: find.descendant(
              of: find.byKey(const ValueKey('character-list')),
              matching: find.byType(Scrollable),
            ),
          );
          await t.pumpAndSettle();
          await t.longPress(card);
          await t.pumpAndSettle();
          final text = find.text(copy[id]!);
          final paragraph = t.renderObject<RenderParagraph>(
            find.descendant(of: text, matching: find.byType(RichText)),
          );
          expect(paragraph.didExceedMaxLines, isFalse);
          final boxes = paragraph.getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: copy[id]!.length),
          );
          expect(boxes.map((b) => b.top).toSet(), hasLength(1), reason: id);
          expect(
            t
                .getRect(find.byKey(const ValueKey('character-details')))
                .contains(t.getCenter(text)),
            isTrue,
          );
          await t.binding.handlePopRoute();
          await t.pumpAndSettle();
        }
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'scrolling character selection reaches all characters and fixed settings reach 30 themes',
    (t) async {
      await mount(t, size: const Size(320, 568), scale: 1.3);
      final footer = t.getRect(find.byType(NavigationBar));
      await t.tap(find.text('キャラクター').last);
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('character-list')), findsOneWidget);
      for (final id in gridOrder(t)) {
        await t.scrollUntilVisible(
          find.byKey(ValueKey('character-card-$id')),
          250,
          scrollable: find.descendant(
            of: find.byKey(const ValueKey('character-list')),
            matching: find.byType(Scrollable),
          ),
        );
        expect(t.getRect(find.byType(NavigationBar)), footer);
        expect(t.takeException(), isNull);
      }
      await t.tap(find.text('設定').last);
      await t.pumpAndSettle();
      for (var i = 0; i < 10 && find.text('カラーテーマ').evaluate().isEmpty; i++) {
        await t.tap(find.byTooltip('次のページ').last);
        await t.pumpAndSettle();
      }
      await t.tap(find.text('カラーテーマ'));
      await t.pumpAndSettle();
      expect(find.byType(ThemeSwatch), findsNWidgets(30));
      await t.ensureVisible(find.byKey(const ValueKey('theme-oliveBrown')));
      await t.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('theme-oliveBrown')).hitTestable(),
        findsOneWidget,
      );
      expect(t.getRect(find.byType(NavigationBar)), footer);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    },
  );

  for (final config in [
    (const Size(320, 568), 1.3, 'small'),
    (const Size(390, 844), 1.0, 'regular'),
  ]) {
    testWidgets(
      'four column grid defers pinning and genre promotion until reentry ${config.$3}',
      (t) async {
        final store = await mount(
          t,
          size: config.$1,
          scale: config.$2,
          capture: true,
        );
        final now = DateTime.now().toUtc();
        for (final id in ['kotaro', 'lilith']) {
          await store.updateSettings(
            (s) => earnedCharacterUpdate(
              s,
              id,
              now,
              grantId: 'test-$id',
              now: now,
            ),
          );
        }
        Finder card(String id) => find.byKey(ValueKey('character-card-$id'));
        Finder button(String id) =>
            find.byKey(ValueKey('character-select-$id'));
        final list = find.byKey(const ValueKey('character-list'));
        final scroll = find.descendant(
          of: list,
          matching: find.byType(Scrollable),
        );
        double offset() => t.state<ScrollableState>(scroll).position.pixels;
        final footer = t.getRect(find.byType(NavigationBar));
        final banner = t.getRect(find.byType(DiaryAdBanner));
        Future<void> open() async {
          await t.tap(find.text('キャラクター').last);
          await t.pumpAndSettle();
          expect(offset(), 0);
        }

        await open();
        final origin = t.getTopLeft(card('lilith'));
        final initial = gridOrder(t);
        final rest = initial.skip(1).toList();
        expect(rest.take(4), ['pontarou', 'lulu', 'shion', 'koharu']);
        for (var i = 0; i < 3; i++) {
          expect(t.getTopLeft(card(rest[i])).dy, origin.dy);
          expect(
            t.getTopLeft(card(rest[i])).dx,
            greaterThan(
              i == 0 ? origin.dx : t.getTopLeft(card(rest[i - 1])).dx,
            ),
          );
        }
        expect(t.getTopLeft(card(rest[3])).dx, origin.dx);
        expect(t.getTopLeft(card(rest[3])).dy, greaterThan(origin.dy));
        expect(find.text('あと7日'), findsOneWidget);
        await t.longPress(find.text('あと7日'));
        await t.pumpAndSettle();
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('character-details')),
            matching: find.text('あと7日'),
          ),
          findsOneWidget,
        );
        await t.tap(find.text('閉じる'));
        await t.pumpAndSettle();
        expect(gridOrder(t), initial);
        await t.longPress(card('lilith'));
        await t.pumpAndSettle();
        expect(find.text('いたずら好きな小悪魔'), findsOneWidget);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('character-details')),
            matching: find.text('あと7日'),
          ),
          findsOneWidget,
        );
        await t.tap(find.text('閉じる'));
        await t.pumpAndSettle();
        expect(offset(), 0);
        await t.scrollUntilVisible(button('kotaro'), 180, scrollable: scroll);
        await t.ensureVisible(card('kotaro'));
        await t.pumpAndSettle();
        final before = offset();
        expect(before, greaterThan(0));

        final cardBefore = t.getRect(card('kotaro'));
        await t.tap(button('kotaro'));
        await t.pumpAndSettle();
        expect(store.state.settings.fields['selectedCharacterId'], 'kotaro');
        expect(t.getRect(card('kotaro')), cardBefore);
        expect(gridOrder(t), initial);
        expect(offset(), before);
        await t.tap(find.text('ホーム').last);
        await t.pumpAndSettle();
        await t.tap(find.text('キャラクター').last);
        await t.pump();
        expect(t.getTopLeft(card('kotaro')), origin);
        expect(gridOrder(t).skip(12).take(3), ['pontarou', 'lulu', 'lilith']);
        expect(offset(), 0);
        expect(t.widget<FilledButton>(button('kotaro')).onPressed, isNull);
        expect(t.getRect(find.byType(NavigationBar)), footer);
        expect(t.getRect(find.byType(DiaryAdBanner)), banner);
        final groups = {
          '女性': 'miria himari chiyobaa serina sakura tsubaki yui emi reina nagisa',
          '男性': 'leon kaito haru genjii aoi takeru jiiyamaru ryu sora ren gou takumi musashi okanemochi masato keisuke itsuki souta minho yujin seojin haneul asahi jun riku',
          '動物': 'pochi nyao pandamaru pyoko mochikichi penta nonta kurumi fukuro pukari hiyoko',
          'ファンタジー': 'pontarou lulu lilith shion koharu alice marine eve crow noah maou shiromaru dorabou miirakun yumebaku sennin',
        };
        final sort = find.byKey(const ValueKey('character-sort'));
        for (var i = 0; i < 10; i++) {
          await t.tap(sort);
          await t.pumpAndSettle();
          final label = groups.keys.elementAt((i + 3) % 4);
          expect(
            find.descendant(of: sort, matching: find.text(label)),
            findsOneWidget,
          );
          expect(offset(), 0);
          final ids = gridOrder(t);
          expect(ids, hasLength(82));
          expect(ids.toSet(), catalog.characters.map((c) => c['id']).toSet());
          expect(ids.first, 'kotaro');
          expect(ids[1], groups[label]!.split(' ').first);
          expect(t.widget<FilledButton>(button('kotaro')).onPressed, isNull);
          final dir = Platform.environment['GRID_QA'];
          // Show all three button states in the first row on small screens.
          final previewIndex = config.$3 == 'small' ? 2 : 1;
          if (i == previewIndex && dir != null) {
            final images = find.descendant(
              of: list,
              matching: find.byType(Image),
            );
            await t.runAsync(() async {
              for (final element in images.evaluate()) {
                await precacheImage((element.widget as Image).image, element);
              }
            });
            await t.pumpAndSettle();
            for (final raw in t.widgetList<RawImage>(
              find.descendant(of: list, matching: find.byType(RawImage)),
            )) {
              expect(raw.image, isNotNull);
            }
            final boundary = t.renderObject<RenderRepaintBoundary>(
              find.byKey(const ValueKey('fixed-layout-screen')),
            );
            await t.runAsync(() async {
              final frame = await boundary.toImage(pixelRatio: 2);
              final bytes = await frame.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File('$dir/grid-${config.$3}.png')
                  .writeAsBytes(bytes!.buffer.asUint8List());
              frame.dispose();
            });
          }

          expect(t.getTopLeft(card(ids.first)), origin);
          for (final group in groups.values) {
            final members = group.split(' ');
            final start = ids.indexOf(members.first);
            expect(ids.skip(start).take(members.length), members);
          }
          t.element(find.byType(CharacterPicker)).markNeedsBuild();
          await t.pumpAndSettle();
          expect(gridOrder(t), ids);
          expect(store.state.settings.fields['selectedCharacterId'], 'kotaro');
          expect(t.takeException(), isNull);
        }
        // Manual women-first sorting must not replace the previous animal genre.
        final beforeReselect = gridOrder(t);
        expect(beforeReselect.take(2), ['kotaro', 'miria']);
        await t.tap(button('miria'));
        await t.pumpAndSettle();
        expect(gridOrder(t), beforeReselect);
        expect(t.getTopLeft(card('kotaro')), origin);
        expect(t.widget<FilledButton>(button('miria')).onPressed, isNull);
        await t.tap(sort);
        await t.pumpAndSettle();
        final reordered = gridOrder(t);
        expect(reordered.take(3), ['miria', 'leon', 'kaito']);
        expect(reordered, hasLength(82));
        expect(reordered.toSet(), initial.toSet());
        expect(t.getTopLeft(card('miria')), origin);
        await t.tap(button('leon'));
        await t.pumpAndSettle();
        expect(gridOrder(t), reordered);
        expect(t.getTopLeft(card('miria')), origin);
        await t.tap(find.text('設定').last);
        await t.pumpAndSettle();
        await t.tap(find.text('キャラクター').last);
        await t.pump();
        expect(offset(), 0);
        expect(gridOrder(t).skip(groups['男性']!.split(' ').length).take(3), [
          'miria',
          'himari',
          'chiyobaa',
        ]);
        expect(t.getTopLeft(card('leon')), origin);
        expect(gridOrder(t).take(3), ['leon', 'kaito', 'haru']);
        expect(
          find.descendant(of: sort, matching: find.text('男性')),
          findsOneWidget,
        );
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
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
    await t.tap(find.byKey(const ValueKey('voice-start')));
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

    await t.tap(find.byKey(const ValueKey('input-ok')));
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
