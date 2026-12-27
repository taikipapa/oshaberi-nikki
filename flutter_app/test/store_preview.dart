// Renders the App Store screens from this source with made-up diaries.
// Run: STORE_QA=<dir> flutter test test/store_preview.dart
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/data/backup_data.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/domain/ui_theme.dart';
import 'package:oshaberi_nikki/domain/word_book.dart';
import 'package:oshaberi_nikki/services/backup_service.dart';
import 'package:oshaberi_nikki/services/diary_prompts.dart';
import 'package:oshaberi_nikki/ui/app.dart';

import 'billing_fixture.dart' show verifiedMembership;
import 'fixtures.dart';
import 'theme_test.dart' show PreviewAds, ThemeStore;

const voice = MethodChannel('com.daitaina.oshaberi/voice');
const scores = {
  1: 62, 2: 75, 3: 88, 4: 70, 5: 92, 6: 84, 7: 58, 8: 66, 9: 74, 10: 81, //
  11: 79, 12: 95, 13: 90, 15: 64, 16: 72, 17: 68, 18: 83, 19: 91, 20: 86,
  21: 60, 22: 73, 23: 78,
};

const favourites = [
  'leon', 'kaito', 'jun', 'asahi', 'haru', 'riku', 'yujin', 'seojin', //
  'minho', 'haneul', 'sora', 'souta', 'itsuki', 'masato', 'keisuke', 'aoi',
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  final out = Platform.environment['STORE_QA'];
  late CharacterCatalog catalog;
  String token = '';

  setUpAll(() async {
    catalog = CharacterCatalog(
      jsonMap(
        jsonDecode(await rootBundle.loadString('assets/characters.json')),
      ),
    );
    final fonts = Directory('/System/Library/Fonts')
        .listSync()
        .where((f) => f.path.contains('角') && RegExp(' W[36]').hasMatch(f.path))
        .toList();
    for (final family in [
      'Roboto',
      'Ahem',
      'CupertinoSystemText',
      'CupertinoSystemDisplay',
      '.SF UI Text',
      '.SF UI Display',
    ]) {
      final loader = FontLoader(family);
      for (final f in fonts) {
        loader.addFont(
          Future.value(ByteData.sublistView(await File(f.path).readAsBytes())),
        );
      }
      await loader.load();
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  setUp(() {
    messenger.setMockMethodCallHandler(
      promptChannel,
      (call) async => call.method != 'ready',
    );
    messenger.setMockMethodCallHandler(voice, (call) async {
      if (call.method == 'start') {
        token = (call.arguments as Map)['token'] as String;
        return true;
      }
      return null;
    });
    messenger.setMockMethodCallHandler(
      backupChannel,
      (call) async =>
          call.method == 'policy' ? {'protected': true, 'saved': true} : null,
    );
  });
  tearDown(() {
    messenger.setMockMethodCallHandler(backupChannel, null);
    messenger.setMockMethodCallHandler(promptChannel, null);
    messenger.setMockMethodCallHandler(voice, null);
  });

  Future<void> mount(
    WidgetTester t,
    String character, {
    int hour = 20,
    bool premium = false,
    UiThemeKind? kind,
    (int, String)? today,
    List<RegisteredWord> words = const [],
  }) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    t.view.physicalSize = const Size(1206, 2622);
    t.view.devicePixelRatio = 3;
    t.view.padding = t.view.viewPadding = const FakeViewPadding(
      top: 186,
      bottom: 102,
    );
    addTearDown(t.view.reset);
    await verifiedMembership(paid: premium);
    final store = ThemeStore();
    DiaryEntry entry(int day, int score, String text) {
      final date = '2026-12-${'$day'.padLeft(2, '0')}';
      return DiaryEntry({
        ...entryFields(date: date, score: score, text: text),
        'id': 'store-$day',
      });
    }

    final all = [
      for (final MapEntry(:key, :value) in scores.entries)
        if (hour >= 9 || key < 23) entry(key, value, ''),
      if (today != null) entry(24, today.$1, today.$2),
    ];
    store.current = store.current.copy(
      entries: {for (final e in all) e.fields['targetDate'] as String: e},
    );
    await store.updateSettings(
      (s) => {
        'selectedCharacterId': character,
        'unlockedCharacterIds': [character],
        backupKey: {'last': '2026-12-23T21:10:00', 'pendingDates': <String>[]},
        // The list puts the characters used on the most days first.
        'characterUsageV1': {
          for (final (i, id) in favourites.indexed)
            id: {'days': favourites.length - i, 'lastDay': '2026-12-01'},
        },
        if (words.isNotEmpty) wordsKey: storedWords(words),
        if (kind != null) 'uiTheme': uiThemeUpdate(null, kind),
      },
    );
    await t.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('store'),
        child: DiaryApp(
          store: store,
          catalog: catalog,
          ads: PreviewAds(store),
          clock: () => DateTime(2026, 12, 24, hour),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> shot(WidgetTester t, String name, {bool settle = true}) async {
    if (settle) await t.pumpAndSettle();
    // A second pass picks up portraits swapped in after the first.
    for (var pass = 0; pass < 2; pass++) {
      for (final image in find.byType(Image).evaluate().toList()) {
        await t.runAsync(
          () => precacheImage((image.widget as Image).image, image),
        );
      }
      settle ? await t.pumpAndSettle() : await t.pump();
    }
    // Buttons that name no font would use the blank test font.
    void fix(RenderObject node) {
      if (node is RenderParagraph) {
        final span = node.text;
        if (span is TextSpan && span.style?.fontFamily == null) {
          node.text = TextSpan(
            text: span.text,
            children: span.children,
            style: (span.style ?? const TextStyle()).copyWith(
              fontFamily: 'Roboto',
            ),
          );
        }
      }
      node.visitChildren(fix);
    }

    fix(t.renderObject(find.byKey(const ValueKey('store'))));
    await t.pump();
    expect(t.takeException(), isNull);
    final boundary = t.renderObject<RenderRepaintBoundary>(
      find.byKey(const ValueKey('store')),
    );
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$out/$name.png').writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  void screen(String name, Future<void> Function(WidgetTester t) body) =>
      testWidgets(name, (t) async {
        await body(t);
        await t.pumpWidget(const SizedBox());
        debugDefaultTargetPlatformOverride = null;
      }, skip: out == null);

  screen('home', (t) async {
    await mount(t, 'miria');
    await shot(t, 'home');
  });
  screen('morning', (t) async {
    await mount(t, 'haru', hour: 7);
    await shot(t, 'morning');
  });
  for (final (kind, character) in [
    (UiThemeKind.mint, 'haneul'),
    (UiThemeKind.pink, 'yura'),
    (UiThemeKind.navy, 'ren'),
  ]) {
    screen('theme ${kind.name}', (t) async {
      await mount(t, character, premium: true, kind: kind);
      await shot(t, 'theme-${kind.name}');
    });
  }
  screen('score', (t) async {
    await mount(t, 'asahi');
    await t.tap(find.byKey(const ValueKey('home-write')));
    await t.pumpAndSettle();
    t.widget<Slider>(find.byKey(const ValueKey('score-slider'))).onChanged!(80);
    await shot(t, 'score');
    await t.tap(find.text('この点数で次へ'));
    await shot(t, 'choice');
  });
  screen('voice', (t) async {
    await mount(t, 'rui');
    await t.tap(find.byKey(const ValueKey('home-write')));
    await t.pumpAndSettle();
    t.widget<Slider>(find.byKey(const ValueKey('score-slider'))).onChanged!(85);
    await t.pumpAndSettle();
    await t.tap(find.text('この点数で次へ'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('choose-voice')));
    await t.pumpAndSettle();
    for (var i = 0; i < 90; i++) {
      final level =
          (.18 + .8 * (math.sin(i * .31) * math.sin(i * .83)).abs()) *
          (i % 34 > 28 ? 0 : 1);
      await messenger.handlePlatformMessage(
        voice.name,
        voice.codec.encodeMethodCall(
          MethodCall('event', {
            'token': token,
            'text': '友だちと海まで散歩したよ\n夕焼けがとてもきれいで',
            'done': false,
            'ending': false,
            'final': false,
            'ready': true,
            'level': level,
          }),
        ),
        (_) {},
      );
      await t.pump(const Duration(milliseconds: 50));
    }
    await shot(t, 'voice', settle: false);
  });
  for (final (name, character, score, text) in [
    ('joy', 'hinata', 92, '友だちとひさしぶりに会えた\nケーキもおいしかった'),
    ('low', 'minho', 30, '仕事でちょっと失敗した\n今夜は早めに休もう'),
  ]) {
    screen(name, (t) async {
      await mount(t, character, today: (score, text));
      await t.tap(find.byKey(const ValueKey('home-write')));
      await shot(t, name);
    });
  }
  screen('characters', (t) async {
    await mount(t, 'leon');
    await t.tap(find.text('キャラクター').last);
    await shot(t, 'characters');
  });
  screen('calendar', (t) async {
    await mount(t, 'miria', premium: true);
    await t.tap(find.text('カレンダー').last);
    await shot(t, 'calendar');
    await t.tap(find.byKey(const ValueKey('calendar-analysis')));
    await t.pumpAndSettle();
    for (var page = 1; page <= 4; page++) {
      await shot(t, 'analysis-$page');
      await t.tapAt(const Offset(2, 60));
      await t.pumpAndSettle();
    }
  });
  screen('backup', (t) async {
    await mount(t, 'miria');
    await t.tap(find.text('設定').last);
    await t.pumpAndSettle();
    await t.tap(find.text('バックアップ').first);
    await shot(t, 'backup');
  });
  screen('words', (t) async {
    await mount(
      t,
      'miria',
      premium: true,
      words: const [
        RegisteredWord('優菜', 'ゆうな', ['優奈', '夕菜']),
        RegisteredWord('蒼真', 'そうま', ['相馬']),
        RegisteredWord('ひだまり珈琲', 'ひだまりこーひー', []),
      ],
    );
    await t.tap(find.text('設定').last);
    await t.pumpAndSettle();
    final row = find.byKey(const ValueKey('setting-words'));
    await t.ensureVisible(row);
    await t.pumpAndSettle();
    await t.tap(row);
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('word-ゆうな')));
    await shot(t, 'words');
  });
}
