import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/ui/theme.dart';

import 'editor_test.dart' show MemoryStore, NoAds;
import 'fixtures.dart' show eveningClock;

const scoreCopy = 'その日をゆっくり振り返ると\n何点とお考えでしょう？';
const choiceCopy = '出来事も言葉にしますか？\n声でも文字でも大丈夫です';
const inputCopy = 'その日感じたことを\n一緒に振り返りましょう';
const resultCopy = 'いろいろなことがあった中で\nよく頑張りましたね';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CharacterCatalog catalog;
  setUpAll(() async {
    final data = jsonMap(
      jsonDecode(await rootBundle.loadString('assets/characters.json')),
    );
    final speech = jsonMap(data['speech']['miria']);
    data['speech']['miria'] = {
      ...speech,
      'askTodayScore': [scoreCopy],
      'askYesterdayScore': [scoreCopy],
      'askDiaryContentChoice': [choiceCopy],
      'askContent': [inputCopy],
      'normalScoreReactions': [resultCopy],
    };
    catalog = CharacterCatalog(data);
    if (Platform.isMacOS) {
      final font = Directory('/System/Library/Fonts').listSync().firstWhere(
        (f) => f.path.contains(' W3.ttc') && f.path.contains('角'),
      );
      final bytes = ByteData.sublistView(await File(font.path).readAsBytes());
      for (final family in ['Roboto', 'Ahem']) {
        await (FontLoader(family)..addFont(Future.value(bytes))).load();
      }
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  Future<MemoryStore> mount(WidgetTester t, Size size, double scale) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final store = MemoryStore()..saving = Completer<void>();
    store.current = store.current.copy(
      entries: {},
      drafts: {},
      settings: DiarySettings({
        ...store.state.settings.stored,
        'selectedCharacterId': 'miria',
      }),
    );
    await t.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('capture'),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: DiaryTheme.light,
          locale: const Locale('ja'),
          supportedLocales: const [Locale('ja')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: DiaryShell(
            clock: eveningClock,
            store: store,
            catalog: catalog,
            ads: NoAds(),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('home-write')));
    await t.pumpAndSettle();
    return store;
  }

  SpeechBubble bubble(WidgetTester t) =>
      t.widget<SpeechBubble>(find.byKey(const ValueKey('editor-comment')));
  Rect bubbleRect(WidgetTester t) =>
      t.getRect(find.byKey(const ValueKey('editor-comment')));
  Finder name() => find.descendant(
    of: find.byKey(const ValueKey('editor-comment')),
    matching: find.text('ミリア'),
  );

  Future<List<String>> pixels(
    WidgetTester t,
    List<Rect> regions, {
    String? capture,
  }) async {
    final boundary = t.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('capture')),
    );
    return (await t.runAsync(() async {
      final image = await boundary.toImage();
      try {
        final directory = Platform.environment['COMMENT_TRANSITION_QA'];
        if (directory != null && capture != null) {
          final png = (await image.toByteData(format: ui.ImageByteFormat.png))!;
          await File('$directory/$capture.png')
              .writeAsBytes(png.buffer.asUint8List());
        }
        final data = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        final bytes = data.buffer.asUint8List();
        return [
          for (final rect in regions)
            sha256.convert([
              for (var y = rect.top.ceil(); y < rect.bottom.floor(); y++)
                ...bytes.sublist(
                  (y * image.width + rect.left.ceil()) * 4,
                  (y * image.width + rect.right.floor()) * 4,
                ),
            ]).toString(),
        ];
      } finally {
        image.dispose();
      }
    }))!;
  }

  for (final config in [
    (const Size(390, 844), 1.0),
    (const Size(320, 568), 1.0),
    (const Size(390, 844), 1.6),
  ]) {
    testWidgets('atomic comments across frames ${config.$1} x${config.$2}', (
      t,
    ) async {
      final store = await mount(t, config.$1, config.$2);
      expect(bubble(t).text, scoreCopy);
      final originalRect = bubbleRect(t);
      final footer = t.getRect(find.byType(NavigationBar));
      final regions = [originalRect, t.getRect(name()), footer];
      final label = '${config.$1.width.toInt()}-${(config.$2 * 100).round()}';
      final score = await pixels(t, regions, capture: '$label-score');
      await t.tap(find.text('この点数で次へ'));
      await t.pump();
      expect(bubble(t).text, choiceCopy);
      expect(bubbleRect(t), originalRect);
      final firstChoice = await pixels(t, regions);
      expect(firstChoice[0], isNot(score[0]));
      expect(firstChoice[1], score[1]);
      expect(firstChoice[2], score[2]);
      // Let the pressed button ink settle before comparing raster regions.
      await t.pumpAndSettle();
      final before = await pixels(t, regions, capture: '$label-choice');
      await t.tap(find.byKey(const ValueKey('skip-content')));
      for (var frame = 0; frame < 30; frame++) {
        await t.pump(const Duration(microseconds: 16667));
        expect(bubble(t).text, choiceCopy, reason: 'pending save frame $frame');
        expect(bubble(t).name, 'ミリア');
        expect(bubbleRect(t), originalRect);
        expect(t.getRect(find.byType(NavigationBar)), footer);
        expect(find.text(inputCopy), findsNothing);
        if (frame == 0 || frame == 14 || frame == 29) {
          final painted = await pixels(
            t,
            regions,
            capture: '$label-saving-$frame',
          );
          for (var region = 0; region < regions.length; region++) {
            expect(painted[region], before[region]);
          }
        }
      }
      expect(store.attempts.length, 1);
      store.saving!.complete();
      await t.pump();
      await t.pump();
      expect(bubble(t).text, resultCopy);
      expect(bubbleRect(t), originalRect);
      expect(
        store.state.entries.values.single.fields.containsKey(
          'characterComment',
        ),
        isFalse,
      );
      final after = await pixels(t, regions, capture: '$label-result');
      expect(after[1], before[1]); // unchanged name glyphs
      expect(after[2], before[2]); // unchanged navigation
      expect(after[0], isNot(before[0]));
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox());
    });
  }

  testWidgets('save retry retains the visible error until the outcome', (
    t,
  ) async {
    final store = await mount(t, const Size(390, 844), 1);
    store.fail = true;
    await t.tap(find.text('この点数で次へ'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('skip-content')));
    await t.pump();
    store.saving!.complete();
    await t.pumpAndSettle();
    final error = bubble(t).text;
    expect(error, contains('保存できませんでした'));
    store.fail = false;
    store.saving = Completer<void>();
    await t.tap(find.text('もう一度保存する'));
    await t.pump();
    expect(bubble(t).text, error);
    await t.pump(const Duration(milliseconds: 100));
    expect(bubble(t).text, error);
    store.saving!.complete();
    await t.pump();
    await t.pump();
    expect(bubble(t).text, resultCopy);
    expect(store.attempts[0].id, store.attempts[1].id);
    await t.pumpWidget(const SizedBox());
  });
}
