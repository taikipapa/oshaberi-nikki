import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/ui/app.dart';

import 'editor_test.dart' show MemoryStore, NoAds;
import 'fixtures.dart' show eveningClock;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CharacterCatalog catalog;
  const voice = MethodChannel('com.daitaina.oshaberi/voice');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  setUpAll(() async {
    catalog = CharacterCatalog(
      jsonMap(
        jsonDecode(await rootBundle.loadString('assets/characters.json')),
      ),
    );
  });
  tearDown(() => messenger.setMockMethodCallHandler(voice, null));
  Future<MemoryStore> mount(
    WidgetTester t, {
    MemoryStore? store,
    NoAds? ads,
    int score = 50,
    String id = 'miria',
    String content = '',
    String phase = 'score',
    VoidCallback? home,
    bool shell = false,
  }) async {
    store ??= MemoryStore();
    store.current = store.current.copy(
      settings: DiarySettings({
        ...store.state.settings.stored,
        'selectedCharacterId': id,
        'unlockedCharacterIds': [id],
      }),
    );
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        home: shell
            ? DiaryShell(
                clock: eveningClock,
                store: store,
                catalog: catalog,
                ads: ads ?? NoAds(),
              )
            : DiaryEditor(
                store: store,
                catalog: catalog,
                ads: ads ?? NoAds(),
                date: '2026-12-14',
                onReturnHome: home,
                entry: content.isEmpty
                    ? null
                    : DiaryEntry({
                        'targetDate': '2026-12-14',
                        'score': score,
                        'content': content,
                        'id': 'existing',
                        'createdAt': '2026-12-14T00:00:00Z',
                        'updatedAt': '2026-12-14T00:00:00Z',
                      }),
              ),
      ),
    );
    await t.pumpAndSettle();
    if (!shell) {
      t.widget<Slider>(find.byType(Slider)).onChanged!(score.toDouble());
      await t.pump();
      if (phase != 'score') {
        await t.tap(find.text('この点数で次へ'));
        await t.pumpAndSettle();
      }
    }
    return store;
  }

  Future<void> result(WidgetTester t) async {
    await t.tap(find.text('この点数で次へ'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('skip-content')));
    await t.pump();
    await t.pump();
  }

  Future<void> event(String token, String text, {bool done = false}) async {
    final c = Completer<void>();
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
      (_) => c.complete(),
    );
    await c.future;
  }

  testWidgets(
    'all character choices use character questions, equal two buttons and no transcript',
    (t) async {
      for (final c in catalog.characters) {
        await mount(t, id: c['id'] as String, content: '既存の本文');
        await t.tap(find.text('この点数で次へ'));
        await t.pumpAndSettle();
        final prompt = t.widget<SpeechBubble>(find.byType(SpeechBubble)).text;
        expect(
          jsonMap(catalog.speech[c['id']])['askDiaryContentChoice'] as List,
          contains(prompt),
        );
        expect(find.text('既存の本文'), findsNothing);
        final left = t.getRect(find.byKey(const ValueKey('choose-voice'))),
            right = t.getRect(find.byKey(const ValueKey('choose-manual')));
        expect(left.width, right.width);
        expect(left.top, right.top);
        expect(
          t.getRect(find.byKey(const ValueKey('skip-content'))).width,
          left.width + right.width + 8,
        );
        expect(find.byType(Scrollable), findsNothing);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      }
    },
  );
  for (final score in [0, 40, 41, 69, 70, 79, 80, 89, 90, 100]) {
    testWidgets(
      'skip autosaves $score with matched result band and centered score',
      (t) async {
        final store = await mount(t, score: score);
        await t.tap(find.text('この点数で次へ'));
        await t.pumpAndSettle();
        await t.tap(find.byKey(const ValueKey('skip-content')));
        await t.tap(
          find.byKey(const ValueKey('skip-content')),
          warnIfMissed: false,
        );
        await t.pumpAndSettle();
        expect(store.attempts.length, 1);
        final saved = store.state.entries['2026-12-14']!;
        expect(saved.score, score);
        expect(saved.content, '');
        final frame = find.byKey(const ValueKey('result-content-frame'));
        expect(t.getSize(frame).height, greaterThan(0));
        expect(
          t
              .widget<Text>(
                find.descendant(of: frame, matching: find.byType(Text)),
              )
              .data,
          '',
        );
        expect(saved.fields.keys, isNot(contains('characterId')));
        expect(saved.fields.keys, isNot(contains('characterComment')));
        final kind = score >= 80
            ? 'highScoreReactions'
            : score > 40
            ? 'normalScoreReactions'
            : 'lowScoreReactions';
        expect(
          (jsonMap(catalog.speech['miria'])[kind] as List).contains(
            t.widget<DiarySceneFrame>(find.byType(DiarySceneFrame)).message,
          ),
          true,
        );
        final provider = t
            .widget<Image>(
              find.descendant(
                of: find.byKey(const ValueKey('editor-portrait')),
                matching: find.byType(Image),
              ),
            )
            .image;
        final asset = provider is ResizeImage
            ? provider.imageProvider
            : provider;
        expect(
          (asset as AssetImage).assetName,
          'assets/characters/miria-approved/miria_${score >= 90
              ? 'joy'
              : score >= 70
              ? 'content'
              : score > 40
              ? 'normal'
              : 'concern'}.webp',
        );
        expect(t.getCenter(find.byKey(const ValueKey('result-score'))).dx, 195);
        expect(find.byKey(const ValueKey('editor-back')), findsNothing);
        expect(find.text('この内容で保存する'), findsNothing);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('all characters share the four result expressions', (t) async {
    for (final score in [40, 41, 70, 89, 90]) {
      await mount(t, score: score, id: 'leon');
      await result(t);
      final portrait = t.widget<CharacterPortrait>(
        find.byKey(const ValueKey('editor-portrait')),
      );
      expect(
        portrait.expression,
        score >= 90
            ? 'happy'
            : score >= 70
            ? 'content'
            : score > 40
            ? 'normal'
            : 'worry',
      );
      expect(portrait.assetPath, isNull);
      await t.pumpWidget(const SizedBox());
    }
  });
  testWidgets(
    'idle starts after result, scroll resets it, home and ad entry run once',
    (t) async {
      final ads = NoAds();
      var homes = 0;
      await mount(
        t,
        ads: ads,
        content: List.filled(80, '本文を全文残します。').join(),
        home: () => homes++,
      );
      await result(t);
      expect(homes, 0);
      await t.pump(const Duration(milliseconds: 2900));
      final frame = find.byKey(const ValueKey('result-content-frame'));
      final drag = await t.startGesture(t.getCenter(frame));
      await drag.moveBy(const Offset(0, -40));
      await t.pump(const Duration(seconds: 4));
      expect(homes, 0);
      await drag.up();
      await t.pump();
      expect(homes, 0);
      await t.pump(const Duration(milliseconds: 2900));
      expect(homes, 0);
      await t.pump(const Duration(milliseconds: 110));
      await t.pump();
      expect(homes, 1);
      expect(ads.returns, 1);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'saved entry waits for ad before painting the result and starting three seconds',
    (t) async {
      final ads = NoAds()..returning = Completer<void>();
      var homes = 0;
      final store = await mount(t, ads: ads, home: () => homes++);
      await result(t);
      expect(store.attempts, hasLength(1));
      expect(ads.returns, 1);
      expect(find.byKey(const ValueKey('result-score')), findsNothing);
      await t.pump(const Duration(seconds: 8));
      expect(homes, 0);
      ads.returning!.complete();
      await t.pump();
      await t.pump();
      expect(find.byKey(const ValueKey('result-score')), findsOneWidget);
      await t.pump(const Duration(milliseconds: 2999));
      expect(homes, 0);
      await t.pump(const Duration(milliseconds: 1));
      await t.pump();
      expect(homes, 1);
      expect(ads.returns, 1);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final early in [false, true]) {
    testWidgets(
      'ad cover stages the final scene and dismissal only unlocks it early=$early',
      (t) async {
        final ads = NoAds()..returning = Completer<void>();
        var homes = 0;
        await mount(
          t,
          score: 96,
          ads: ads,
          content: early ? '' : '一行目\n二行目',
          home: () => homes++,
        );
        await result(t);
        final score = find.byKey(const ValueKey('result-score'));
        final portrait = find.byKey(const ValueKey('editor-portrait'));
        final comment = find.byKey(const ValueKey('editor-comment'));
        expect(score, findsNothing);
        expect(
          find.byKey(const ValueKey('result-score'), skipOffstage: false),
          findsOneWidget,
        );
        expect(find.text('日記は書かない'), findsOneWidget);
        ads.cover!();
        if (!early) {
          await t.pump();
          expect(score, findsOneWidget);
          expect(find.text('保存しています…'), findsNothing);
          expect(find.bySemanticsLabel('96点'), findsNothing);
          expect(t.widget<CharacterPortrait>(portrait).expression, 'happy');
          await t.pump(const Duration(seconds: 9));
          expect(homes, 0);
        }
        final prepared = t.element(
          find.byKey(const ValueKey('result-score'), skipOffstage: false),
        );
        ads.returning!.complete();
        await t.pump();
        await t.pump();
        expect(t.element(score), same(prepared));
        expect(find.text('保存しています…'), findsNothing);
        expect(t.widget<CharacterPortrait>(portrait).expression, 'happy');
        final line = t.widget<SpeechBubble>(comment).text;
        expect(line.split('\n'), hasLength(2));
        expect(
          t.widget<Text>(find.byKey(const ValueKey('diary-body-text'))).data,
          early ? '' : '一行目\n二行目',
        );
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 16));
          expect(t.widget<SpeechBubble>(comment).text, line);
          expect(t.widget<CharacterPortrait>(portrait).expression, 'happy');
        }
        await t.pump(const Duration(milliseconds: 2903));
        expect(homes, 0);
        await t.pump(const Duration(milliseconds: 1));
        expect(homes, 1);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('a tap on a visible result returns once', (t) async {
    var homes = 0;
    await mount(t, home: () => homes++);
    await result(t);
    await t.tap(find.byKey(const ValueKey('result-score')));
    await t.pump(const Duration(seconds: 4));
    expect(homes, 1);
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'disposed editor ignores late ad completion and never returns home',
    (t) async {
      final ads = NoAds()..returning = Completer<void>();
      var homes = 0;
      final store = await mount(t, ads: ads, home: () => homes++);
      await result(t);
      expect(ads.returns, 1);
      await t.pumpWidget(const SizedBox());
      ads.returning!.complete();
      await t.pump(const Duration(seconds: 5));
      expect(t.takeException(), isNull);
      expect(store.attempts, hasLength(1));
      expect(homes, 0);
    },
  );
  testWidgets('bottom Home races idle safely and waits for ad completion', (
    t,
  ) async {
    final ads = NoAds()..returning = Completer<void>();
    await mount(t, ads: ads, shell: true);
    await t.tap(find.byKey(const ValueKey('home-write')));
    await t.pumpAndSettle();
    await result(t);
    await t.pump(const Duration(milliseconds: 2900));
    await t.tap(find.byKey(const ValueKey('nav-action-0')));
    await t.pump();
    await t.pump(const Duration(seconds: 5));
    expect(ads.returns, 1);
    expect(find.byType(DiaryEditor), findsOneWidget);
    ads.returning!.complete();
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('nav-action-0')));
    await t.pumpAndSettle();
    expect(find.byType(DiaryEditor), findsNothing);
    expect(ads.returns, 1);
    expect(
      t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    await t.pumpWidget(const SizedBox());
  });
  testWidgets('background and tab hide cancel old result callbacks', (t) async {
    final ads = NoAds();
    var homes = 0;
    await mount(t, ads: ads, home: () => homes++);
    await result(t);
    await t.pump(const Duration(milliseconds: 2900));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await t.pump(const Duration(seconds: 5));
    expect(ads.returns, 1);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pump();
    await t.pump(const Duration(milliseconds: 2990));
    expect(homes, 0);
    await t.pump(const Duration(milliseconds: 20));
    await t.pump();
    expect(homes, 1);
    await t.pumpWidget(const SizedBox());
    await mount(t, ads: NoAds(), shell: true);
    await t.tap(find.byKey(const ValueKey('home-write')));
    await t.pumpAndSettle();
    await result(t);
    await t.pump(const Duration(milliseconds: 2900));
    await t.tap(find.text('カレンダー').last);
    await t.pumpAndSettle();
    await t.pump(const Duration(seconds: 5));
    expect(
      t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'saving in background never starts timer or advertising until visible result',
    (t) async {
      final store = MemoryStore()..saving = Completer<void>();
      final ads = NoAds();
      var homes = 0;
      await mount(t, store: store, ads: ads, home: () => homes++);
      await t.tap(find.text('この点数で次へ'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('skip-content')));
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump(const Duration(seconds: 5));
      expect(homes, 0);
      expect(ads.returns, 0);
      store.saving!.complete();
      await t.pump();
      await t.pump(const Duration(seconds: 5));
      expect(homes, 0);
      expect(ads.returns, 0);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      await t.pump(const Duration(seconds: 3));
      await t.pump();
      expect(homes, 1);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'manual OK keeps choice hidden during reverse frames, save, failed ad and cold image',
    (t) async {
      final ready = Completer<void>(), saving = Completer<void>();
      final store = MemoryStore()..saving = saving;
      final ads = NoAds()..returning = Completer<void>();
      await t.pumpWidget(
        PortraitPreparation(
          load: (_, _) => ready.future,
          child: MaterialApp(
            home: DiaryEditor(
              store: store,
              catalog: catalog,
              ads: ads,
              date: '2026-12-14',
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      t.widget<Slider>(find.byType(Slider)).onChanged!(96);
      await t.pump();
      await t.tap(find.text('この点数で次へ'));
      await t.pumpAndSettle();
      final manual = find.byKey(const ValueKey('choose-manual'));
      await t.tap(manual);
      await t.pumpAndSettle();
      await t.enterText(find.byKey(const ValueKey('modal-input')), '確定した手入力');
      final ok = find.byKey(const ValueKey('input-ok'));
      final repeatedTap = t.getCenter(ok);
      await t.tap(ok);
      await t.tapAt(repeatedTap);
      final score = find.byKey(const ValueKey('result-score'));
      for (var i = 0; i < 32; i++) {
        await t.pump(const Duration(milliseconds: 16));
        expect(manual.hitTestable(), findsNothing);
        expect(find.byKey(const ValueKey('modal-input')), findsOneWidget);
        expect(score, findsNothing);
      }
      expect(store.attempts, hasLength(1));
      expect(ads.returns, 0);
      saving.complete();
      await t.pump();
      expect(store.state.entries['2026-12-14']!.content, '確定した手入力');
      expect(ads.returns, 1);
      ads.returning!.completeError(StateError('show failed'));
      await t.pump(const Duration(seconds: 4));
      expect(score, findsNothing);
      ready.complete();
      await t.pump();
      await t.pump();
      expect(score, findsOneWidget);
      expect(
        t
            .widget<CharacterPortrait>(
              find.byKey(const ValueKey('editor-portrait')),
            )
            .expression,
        'happy',
      );
      expect(store.attempts, hasLength(1));
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final slow in [false, true]) {
    testWidgets(
      'voice keeps the portrait until the next face is ready slow=$slow',
      (t) async {
        final ready = Completer<void>();
        await t.pumpWidget(
          PortraitPreparation(
            load: (_, _) => ready.future,
            child: MaterialApp(
              home: DiaryEditor(
                store: MemoryStore(),
                catalog: catalog,
                ads: NoAds(),
                date: '2026-12-14',
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        t.widget<Slider>(find.byType(Slider)).onChanged!(96);
        await t.pump();
        await t.tap(find.text('この点数で次へ'));
        await t.pump();
        await t.pump(const Duration(milliseconds: 300));
        final choice = find.byKey(const ValueKey('choose-voice'));
        final scene = find.byKey(const ValueKey('voice-portrait'));
        await t.tap(choice);
        await t.tap(choice);
        await t.pump(const Duration(milliseconds: 200));
        expect(scene, findsNothing);
        expect(
          find.byKey(const ValueKey('editor-portrait')).hitTestable(),
          findsOneWidget,
        );
        if (slow) {
          await t.pump(const Duration(milliseconds: 400));
        } else {
          ready.complete();
        }
        await t.pump();
        await t.pumpAndSettle();
        expect(scene, findsOneWidget);
        if (slow) ready.complete();
        await t.pumpAndSettle();
        expect(scene, findsOneWidget);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('input finish stops voice and saves the late final once', (
    t,
  ) async {
    String? token;
    messenger.setMockMethodCallHandler(voice, (call) async {
      if (call.method == 'start') {
        token = (call.arguments as Map)['token'] as String;
        return true;
      }
      return null;
    });
    final ads = NoAds()..returning = Completer<void>();
    final store = await mount(t, phase: 'content', ads: ads);
    await t.tap(find.byKey(const ValueKey('choose-voice')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('voice-start')));
    await t.pumpAndSettle();
    await event(token!, '途中の文字');
    await t.pump();
    expect(find.byKey(const ValueKey('input-ok')), findsNothing);
    await t.tap(find.byKey(const ValueKey('voice-stop')));
    await t.pump();
    await event(token!, '最後まで確定した本文', done: true);
    await t.pumpAndSettle();
    expect(store.attempts, isEmpty);
    await t.tap(find.byKey(const ValueKey('input-ok')));
    for (var i = 0; i < 30; i++) {
      await t.pump(const Duration(milliseconds: 16));
      expect(
        find.byKey(const ValueKey('choose-voice')).hitTestable(),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('voice-comment')), findsOneWidget);
      expect(find.byKey(const ValueKey('result-score')), findsNothing);
      expect(
        find.byWidgetPredicate((w) => w is Text && w.data == '最後まで確定した本文'),
        findsNothing,
      );
    }
    expect(ads.returns, 1);
    ads.returning!.complete();
    await t.pumpAndSettle();
    expect(store.state.entries['2026-12-14']!.content, '最後まで確定した本文');
    expect(store.attempts.length, 1);
    await event(token!, '古い通知', done: true);
    await t.pump();
    expect(store.state.entries['2026-12-14']!.content, '最後まで確定した本文');
    await t.pumpWidget(const SizedBox());
  });
}
