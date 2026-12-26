import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide Fake;
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/data/backup_data.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/domain/word_book.dart';
import 'package:oshaberi_nikki/services/subscription.dart';
import 'package:oshaberi_nikki/services/voice_input.dart';
import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/ui/theme_settings.dart';
import 'package:oshaberi_nikki/ui/word_settings.dart';

import 'billing_fixture.dart' show Fake, info, start;
import 'fixtures.dart';
import 'theme_test.dart' show ThemeStore, PreviewAds;

const _list = [
  RegisteredWord('優菜', 'ゆうな'),
  RegisteredWord('結翔', 'ゆいと'),
  RegisteredWord('咲来', 'さくら'),
  RegisteredWord('陽翔', 'はると'),
  RegisteredWord('莉子', 'りこ'),
  RegisteredWord('悠真', 'ゆうま'),
  RegisteredWord('大輝', 'たいき'),
  RegisteredWord('麺屋武蔵', 'めんやむさし'),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('mixed mistakes never change part of an everyday word', () {
    final book = WordBook(const [
      RegisteredWord('泰生', 'たいき', ['大き', 'たい樹', '大きい']),
    ]);
    for (final (said, shown) in [
      ('大きと遊んだ', '泰生と遊んだ'),
      ('大きくんと遊んだ', '泰生くんと遊んだ'),
      ('今日は大きが来た', '今日は泰生が来た'),
      ('大き', '泰生'),
      ('今日たい樹と遊んだ', '今日泰生と遊んだ'),
      ('大きいくんと遊んだ', '泰生くんと遊んだ'),
    ]) {
      expect(book.apply(said), shown);
    }
    for (final text in [
      ...['大きい犬がいた', '大きな犬', '大きくなった', '大きかった', '大きさ', '大きめの服'],
      ...['大き過ぎる', '大きいと思う', '見たい樹がある', '植えたい樹がある'],
    ]) {
      expect(book.apply(text), text);
    }
  });

  test('kana mistakes change only the word itself', () {
    final book = WordBook(const [
      RegisteredWord('泰生', 'たいき', ['だいき', 'タイチ', 'たい', '大き', 'たい樹']),
    ]);
    for (final (said, shown) in [
      ('だいきと遊んだ', '泰生と遊んだ'),
      ('ダイキくんが来た', '泰生くんが来た'),
      ('今日たいちと遊んだ', '今日泰生と遊んだ'),
      ('昨日はタイチの家に行った', '昨日は泰生の家に行った'),
      ('たいき', '泰生'),
      ('だいき君', '泰生君'),
      ('たいくんと遊んだ', '泰生くんと遊んだ'),
      // Everyday words that only contain it.
      for (final same in [
        ...['見たいと思う', '行きたいと思った', '食べたいな', '出たいのに', 'たいへんだった'],
        ...['タイチーム', '体育館にいた', 'だいきらい', 'ぜったいに行く', 'タイ料理', 'めでたいね'],
      ])
        (same, same),
    ]) {
      expect(book.apply(said), shown);
    }
    expect(validMistake('た'), isFalse);
    expect(validMistake('Taiki'), isTrue);
    expect(validMistake('M'), isFalse);
    expect(validMistake('12'), isFalse);
    // Both kinds of kana are one entry, and a reading always wins.
    final words = readWords([
      {
        'word': '泰生',
        'reading': 'たいき',
        'mistakes': ['たいち', 'タイチ', 'タイキ', 'ゆうな', '大樹'],
      },
      {'word': '優菜', 'reading': 'ゆうな'},
    ]);
    expect(words.first.mistakes, ['たいち', '大樹']);
  });

  test('letters and numbers change only as a whole word', () {
    final book = WordBook(const [
      RegisteredWord('M-1', 'えむわん', ['M1', 'エム1', 'm1']),
      RegisteredWord('YouTube', 'ゆーちゅーぶ', ['youtube', 'You Tube']),
      RegisteredWord('YouTube Music', 'ようつべ', ['YouTube']),
      RegisteredWord('LINE', 'らいん'),
    ]);
    for (final (said, shown) in [
      ('今日はM1を見た', '今日はM-1を見た'),
      ('M1グランプリ', 'M-1グランプリ'),
      ('エムワンを見た', 'M-1を見た'),
      ('エム1を見た', 'M-1を見た'),
      ('M-1を見た', 'M-1を見た'),
      ('youtubeを見た', 'YouTubeを見た'),
      ('ラインで話した', 'LINEで話した'),
      ('YouTube Musicを聞く', 'YouTube Musicを聞く'),
      for (final same in [
        ...['M10の車', 'AM1時に寝た', 'M12', 'HM1', 'M-10', 'オンラインで話した', 'ラインナップ'],
      ])
        (same, same),
    ]) {
      expect(book.apply(said), shown);
    }
  });

  test('words with letters or numbers need no reading', () {
    for (final listed in ['M1', 'M 1']) {
      final book = WordBook([
        RegisteredWord('M-1', '', [listed]),
      ]);
      for (final (said, shown) in [
        ('今日はM1を見た', '今日はM-1を見た'),
        ('今日はM 1を見た', '今日はM-1を見た'),
        ('M 1グランプリ', 'M-1グランプリ'),
        ('M-1を見た', 'M-1を見た'),
        ('M 10の車', 'M 10の車'),
        ('AM 1時', 'AM 1時'),
        ('えむわんを見た', 'えむわんを見た'),
      ]) {
        expect(book.apply(said), shown, reason: '$listed $said');
      }
    }
    final long = WordBook(const [
      RegisteredWord('M1グランプリ', '', ['M 1']),
    ]);
    expect(long.apply('M1グランプリ'), 'M1グランプリ');
    expect(WordBook(const [RegisteredWord('M-1', '')]).apply('M1'), 'M1');
    final stored = [
      {
        'word': 'M-1',
        'reading': '',
        'mistakes': ['M1'],
      },
      {'word': '泰生', 'reading': ''},
      {'word': 'LINE', 'reading': ''},
      {'word': 'LINE', 'reading': ''},
    ];
    expect(readWords(stored).map((w) => w.id), ['M-1', 'LINE']);
    // The same word on both devices stays one entry and gains the reading.
    const bare = RegisteredWord('M-1', '', ['M1']);
    const full = RegisteredWord('M-1', 'えむわん', ['エム1']);
    for (final pair in [
      ([bare], [full]),
      ([full], [bare]),
    ]) {
      final word = mergeWords(pair.$1, pair.$2).single;
      expect(word.reading, 'えむわん');
      expect(word.mistakes, unorderedEquals(['M1', 'エム1']));
    }
  });

  test('ordinary sentences stay as they are', () {
    final speech = jsonDecode(
      File('assets/characters.json').readAsStringSync(),
    )['speech'];
    final lines = <String>[];
    void collect(Object? value) {
      if (value is String) lines.add(value);
      if (value is List) value.forEach(collect);
      if (value is Map) value.values.forEach(collect);
    }

    collect(speech);
    expect(lines.length, greaterThan(7000));
    final book = WordBook(const [
      RegisteredWord('泰生', 'たいき', [
        ...['だいき', 'たいち', 'たい', 'タイ', '大き', '大きい', 'たい樹', '大樹'],
      ]),
      RegisteredWord('結菜', 'ゆいな', ['ゆいの', 'ゆな', '結い', '言いな']),
    ]);
    expect({
      for (final line in lines)
        if (book.apply(line) != line) line: book.apply(line),
    }, isEmpty);
  });

  test('words are written only where their reading was heard as kana', () {
    final book = WordBook(_list);
    for (final (heard, shown) in [
      ('ゆうなとカフェに行きました', '優菜とカフェに行きました'),
      ('今日はゆうなちゃんと電話しました', '今日は優菜ちゃんと電話しました'),
      ('ゆいとくんと映画を見ました', '結翔くんと映画を見ました'),
      ('さくらちゃんとお茶をしました', '咲来ちゃんとお茶をしました'),
      ('ハルトが初めて歩きました', '陽翔が初めて歩きました'),
      ('もうりこちゃんの誕生日でした', 'もう莉子ちゃんの誕生日でした'),
      ('昨日ゆうまが宿題をしました', '昨日悠真が宿題をしました'),
      ('めんやむさしでラーメンを食べました', '麺屋武蔵でラーメンを食べました'),
      ('ゆうなとゆいととりこ', '優菜と結翔と莉子'),
      ('ゆうな', '優菜'),
      // Not the registered word.
      ('大気が不安定でした', '大気が不安定でした'),
      ('大樹と遊びました', '大樹と遊びました'),
      ('おりこうさんでした', 'おりこうさんでした'),
      ('さくらんぼを食べました', 'さくらんぼを食べました'),
      ('ハルトマンの本を読みました', 'ハルトマンの本を読みました'),
      ('ゆうなぎがきれいでした', 'ゆうなぎがきれいでした'),
      ('行きたいきがする', '行きたいきがする'),
      ('😊ゆうな😊', '😊優菜😊'),
      ('', ''),
    ]) {
      expect(book.apply(heard), shown, reason: heard);
    }
    expect(WordBook().apply('ゆうな'), 'ゆうな');
    // The longest reading wins and a result is never converted again.
    expect(
      WordBook(const [RegisteredWord('春', 'はる'), RegisteredWord('はるの', 'はると')])
          .apply('はると'),
      'はるの',
    );
  });

  test('listed mistakes become the registered word', () {
    final book = WordBook(const [
      RegisteredWord('泰生', 'たいき', ['大樹', '待機', '大気']),
      RegisteredWord('巧海', 'たくみ', ['匠']),
    ]);
    for (final (heard, shown) in [
      ('大樹大樹大樹くん', '泰生泰生泰生くん'),
      ('今日大樹と遊びました', '今日泰生と遊びました'),
      ('山田大樹です', '山田泰生です'),
      ('大樹先生と大樹君', '泰生先生と泰生君'),
      ('たいきと大樹', '泰生と泰生'),
      ('大樹匠', '泰生匠'),
      ('匠が来た', '巧海が来た'),
      // Other words that only contain the same kanji.
      ('待機中でした', '待機中でした'),
      ('大気汚染のニュース', '大気汚染のニュース'),
      ('巨匠の映画', '巨匠の映画'),
      ('大輝と遊んだ', '大輝と遊んだ'),
    ]) {
      expect(book.apply(heard), shown, reason: heard);
    }
    final words = readWords([
      {
        'word': '泰生',
        'reading': 'たいき',
        'mistakes': ['大樹', '大樹', 'たいき', 3, '泰生', '優菜'],
      },
      {
        'word': '優菜',
        'reading': 'ゆうな',
        'mistakes': ['大樹', '優奈'],
      },
      {'word': '莉子', 'reading': 'りこ', 'mistakes': 'broken'},
    ]);
    expect(words.map((w) => w.mistakes), [
      ['大樹'],
      ['優奈'],
      isEmpty,
    ]);
    expect(
      mergeWords(
        const [
          RegisteredWord('泰生', 'たいき', ['大樹']),
          RegisteredWord('夕菜', 'ゆうな'),
        ],
        const [
          RegisteredWord('泰生', 'たいき', ['大樹', '大輝']),
          RegisteredWord('優菜', 'ゆうな', ['優奈']),
        ],
      ).map((w) => (w.word, w.mistakes.join())),
      [('泰生', '大樹大輝'), ('夕菜', '')],
    );
  });

  test('readings and stored lists are checked without losing the diary', () {
    expect(cleanReading(' ユウ　ナ '), 'ゆうな');
    expect(validReading('らーめん'), isTrue);
    for (final bad in ['', 'あ', 'ーあ', 'ゆう菜', 'yuna', 'あ' * 31]) {
      expect(validReading(bad), isFalse, reason: bad);
    }
    expect(readWords('broken'), isEmpty);
    final many = [
      {'word': 1, 'reading': 'ゆうな'},
      {'word': '優菜', 'reading': 'ゆうな'},
      {'word': '夕菜', 'reading': 'ゆうな'},
      for (var i = 0; i < 120; i++)
        {
          'word': '$i',
          'reading':
              'あ${String.fromCharCode(0x3042 + i % 60)}'
              '${String.fromCharCode(0x3042 + i ~/ 60)}',
        },
    ];
    final words = readWords(many);
    expect(words.length, 121); // No limit, only the repeated reading left out.
    expect(words.first.word, '優菜');
  });

  test('backup carries words, keeps old files readable and merges', () {
    DiaryState state(List<RegisteredWord> words) => DiaryState(
      revision: 1,
      entries: {'2026-12-16': diary()},
      settings: DiarySettings({
        if (words.isNotEmpty) wordsKey: storedWords(words),
      }),
    );
    // Files without words stay readable by earlier releases.
    final plain = state([]);
    expect(utf8.decode(backupBytes(plain)), isNot(contains(wordsKey)));
    final source = BackupData.decode(
      backupBytes(
        state(const [
          RegisteredWord('優菜', 'ゆうな'),
          RegisteredWord('莉子', 'りこ', ['理子']),
          RegisteredWord('M-1', '', ['M 1']),
        ]),
      ),
    );
    final own = state(const [RegisteredWord('夕菜', 'ゆうな')]);
    final merged = RestorePlan(own, source).apply(own, preferences: true);
    expect(registeredWords(merged.settings).map((w) => w.word), [
      '夕菜',
      '莉子',
      'M-1',
    ]);
    expect(registeredWords(merged.settings)[1].mistakes, ['理子']);
    expect(registeredWords(merged.settings).last.mistakes, ['M 1']);
    final kept = RestorePlan(own, source).apply(own, preferences: false);
    expect(registeredWords(kept.settings).single.word, '夕菜');
    final old = BackupData.decode(backupBytes(plain));
    final after = RestorePlan(own, old).apply(own, preferences: true);
    expect(registeredWords(after.settings).single.word, '夕菜');
    for (final bad in [
      <Object>[],
      'x',
      [
        {'word': '優菜', 'reading': 'YUNA'},
      ],
      [
        {'word': '優菜', 'reading': ''},
      ],
      [
        {'word': '優菜', 'reading': 'ゆうな', 'extra': 1},
      ],
      [
        {
          'word': '優菜',
          'reading': 'ゆうな',
          'mistakes': ['ゆ'],
        },
      ],
      [
        {'word': '優菜', 'reading': 'ゆうな', 'mistakes': <Object>[]},
      ],
    ]) {
      final raw = portableData(plain);
      (raw['preferences'] as Map)[wordsKey] = bad;
      expect(
        () => BackupData.decode(utf8.encode(canonicalJson(raw))),
        throwsFormatException,
      );
    }
  });

  test(
    'voice shows words for both recognizers and leaves typed text',
    () async {
      const channel = MethodChannel('com.daitaina.oshaberi/voice');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var token = '';
      messenger.setMockMethodCallHandler(channel, (call) async {
        token = (call.arguments as Map)['token'] as String;
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      Future<void> event(Map<String, dynamic> args) =>
          messenger.handlePlatformMessage(
            channel.name,
            const StandardMethodCodec().encodeMethodCall(
              MethodCall('event', {'token': token, ...args}),
            ),
            (_) {},
          );
      final voice = VoiceInput();
      addTearDown(voice.dispose);
      await voice.start('ゆうなと', words: _list);
      // A growing word is judged again from what was really heard.
      await event({'piece': 'りこ', 'round': 1});
      expect(voice.text, 'ゆうなと莉子');
      await event({'piece': 'りこう', 'round': 1});
      expect(voice.text, 'ゆうなとりこう');
      await event({'piece': 'りこちゃん', 'round': 1, 'final': true});
      await event({'piece': 'ゆうまも', 'round': 2});
      expect(voice.text, 'ゆうなと莉子ちゃん悠真も');
      await voice.stop();
      expect(voice.text, 'ゆうなと莉子ちゃん悠真も');
      await voice.start('', words: _list);
      await event({'text': 'ゆうなと'});
      expect(voice.text, '優菜と');
      await voice.stop();
      await voice.start('');
      await event({'text': 'ゆうなと'});
      expect(voice.text, 'ゆうなと');
      await voice.stop();
    },
  );

  group('settings', () {
    late CharacterCatalog catalog;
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
        final bytes = ByteData.sublistView(await File(font.path).readAsBytes());
        for (final family in [
          'Roboto',
          'Ahem',
          'CupertinoSystemText',
          'CupertinoSystemDisplay',
          '.SF UI Text',
          '.SF UI Display',
        ]) {
          await (FontLoader(family)..addFont(Future.value(bytes))).load();
        }
      }
      await (FontLoader(
        'MaterialIcons',
      )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
    });
    Future<void> shot(WidgetTester t, String name) async {
      final dir = Platform.environment['WORDS_QA'];
      if (dir == null) return;
      final boundary = t.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('capture')),
      );
      await t.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$dir/$name.png').writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    Future<void> mount(
      WidgetTester t,
      ThemeStore store,
      bool member,
      Size size,
      double scale,
    ) async {
      final old = subscription;
      final api = Fake(true);
      if (member) api.current = info(apple: true);
      final c = Subscription(api, sales: true, clock: () => start);
      useSubscriptionForTest(c);
      addTearDown(() {
        c.dispose();
        useSubscriptionForTest(old);
      });
      await c.refresh();
      t.view.physicalSize = size;
      t.view.devicePixelRatio = 1;
      if (scale == 1) {
        t.view.padding = t.view.viewPadding = const FakeViewPadding(
          top: 59,
          bottom: 34,
        );
      }
      t.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      await t.pumpWidget(
        RepaintBoundary(
          key: const ValueKey('capture'),
          child: DiaryApp(
            store: store,
            catalog: catalog,
            ads: PreviewAds(store),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.text('設定').last);
      await t.pumpAndSettle();
    }

    Future<void> tap(WidgetTester t, String key) async {
      final target = find.byKey(ValueKey(key));
      await t.ensureVisible(target);
      await t.pumpAndSettle();
      await t.tap(target);
      await t.pumpAndSettle();
    }

    for (final (size, scale) in [
      (const Size(393, 852), 1.0),
      (const Size(320, 568), 1.6),
    ]) {
      final large = scale == 1;
      testWidgets('members add, change and delete words $size', (t) async {
        final store = ThemeStore();
        await mount(t, store, true, size, scale);
        if (large) await shot(t, 'settings');
        await tap(t, 'setting-premium');
        expect(find.byType(PremiumPlanPage), findsOneWidget);
        expect(t.takeException(), isNull);
        await shot(t, 'plan-member-${size.width.toInt()}');
        // The benefit opens the page, and back returns to the plan.
        await tap(t, 'premium-words');
        expect(find.byKey(const ValueKey('word-add')), findsOneWidget);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(find.byType(WordSettings), findsNothing);
        expect(find.byType(PremiumPlanPage), findsOneWidget);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        await tap(t, 'setting-words');
        final sample = find.byKey(const ValueKey('word-sample'));
        expect(sample, findsOneWidget);
        expect(
          find.descendant(of: sample, matching: find.text('間違って出る言葉')),
          findsOneWidget,
        );
        await shot(t, 'sample-${size.width.toInt()}');
        await tap(t, 'word-add');
        if (large) {
          t.view.viewInsets = const FakeViewPadding(bottom: 336);
          await t.pumpAndSettle();
          await shot(t, 'add');
        }
        final cancel = t.getRect(find.byKey(const ValueKey('word-cancel')));
        final save = t.getRect(find.byKey(const ValueKey('word-save')));
        expect(cancel.size, save.size);
        expect((cancel.left + save.right) / 2, closeTo(size.width / 2, .01));
        expect(find.textContaining('例'), findsNWidgets(1)); // Page only.
        await tap(t, 'word-save');
        expect(find.text('言葉を入力してください'), findsOneWidget);
        final word = find.byKey(const ValueKey('word-text'));
        final reading = find.byKey(const ValueKey('word-reading'));
        await t.enterText(word, '優菜');
        await tap(t, 'word-save');
        expect(find.text('ふりがなを入力してください'), findsOneWidget);
        await t.enterText(reading, '優菜');
        await tap(t, 'word-save');
        expect(find.text('ひらがな2文字以上で\n入力してください'), findsOneWidget);
        await t.enterText(reading, 'ユウナ');
        store.fail = true;
        await tap(t, 'word-save');
        expect(find.text('保存できませんでした\nもう一度お試しください'), findsOneWidget);
        store.fail = false;
        await tap(t, 'word-save');
        expect(find.byType(AlertDialog), findsNothing);
        expect(find.text('ゆうな'), findsOneWidget);
        expect(sample, findsNothing);
        expect(find.textContaining('例'), findsNothing);
        expect(find.textContaining('個'), findsNothing);
        await tap(t, 'word-add');
        await t.enterText(word, '夕菜');
        await t.enterText(reading, 'ゆうな');
        await tap(t, 'word-save');
        expect(find.text('同じふりがなの言葉があります'), findsOneWidget);
        await t.enterText(reading, 'ゆな');
        await tap(t, 'word-save');
        t.view.viewInsets = FakeViewPadding.zero;
        await t.pumpAndSettle();
        await shot(t, 'words-${size.width.toInt()}');
        await tap(t, 'word-edit-ゆな');
        await shot(t, 'edit-${size.width.toInt()}');
        await t.enterText(word, '由奈');
        await tap(t, 'word-save');
        expect(registeredWords(store.state.settings).map((w) => w.word), [
          '優菜',
          '由奈',
        ]);
        // Mistakes stay closed until the word is opened, then join one by one.
        expect(find.text('間違って出る言葉'), findsNothing);
        await tap(t, 'word-ゆな');
        expect(find.text('間違って出る言葉を追加'), findsOneWidget);
        expect(find.text('間違って出る言葉'), findsNothing);
        List<String> mistakes() =>
            registeredWords(store.state.settings).last.mistakes;
        final text = find.byKey(const ValueKey('mistake-text'));
        await tap(t, 'mistake-add-ゆな');
        final popup = find.byType(AlertDialog);
        expect(
          find.descendant(of: popup, matching: find.text('間違って出る言葉')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: popup, matching: find.textContaining('追加')),
          findsNothing,
        );
        final heading = find.descendant(
          of: popup,
          matching: find.text('間違って出る言葉'),
        );
        expect(
          t.getCenter(heading).dx,
          closeTo(t.getCenter(find.byKey(const Key('mistake-text'))).dx, .5),
        );
        await shot(t, 'mistake-add-${size.width.toInt()}');
        for (final (bad, message) in [
          ('', '言葉を入力してください'),
          ('ゆ', '漢字のほかは\n2文字以上で入力してください'),
          ('123', '数字や記号だけでは\n登録できません'),
          ('ユナ', '登録したふりがなと同じです'),
          ('優菜', '登録した言葉と同じです'),
        ]) {
          await t.enterText(text, bad);
          await tap(t, 'mistake-save');
          expect(find.text(message), findsOneWidget);
        }
        await t.enterText(text, '由奈子');
        store.fail = true;
        await tap(t, 'mistake-save');
        expect(find.text('保存できませんでした\nもう一度お試しください'), findsOneWidget);
        store.fail = false;
        await tap(t, 'mistake-save');
        await tap(t, 'mistake-add-ゆな');
        await t.enterText(text, '由奈子');
        await tap(t, 'mistake-save');
        expect(find.text('すでに登録されています'), findsOneWidget);
        await t.enterText(text, '結奈');
        await tap(t, 'mistake-save');
        expect(mistakes(), ['由奈子', '結奈']);
        expect(find.text('間違って出る言葉'), findsOneWidget);
        await shot(t, 'open-${size.width.toInt()}');
        // Correcting the word keeps its list, and one item can be removed.
        await tap(t, 'word-edit-ゆな');
        await t.enterText(reading, 'ゆいな');
        await tap(t, 'word-save');
        expect(mistakes(), ['由奈子', '結奈']);
        await tap(t, 'mistake-delete-由奈子');
        expect(mistakes(), ['結奈']);
        await tap(t, 'word-ゆいな');
        expect(find.textContaining('間違って出る言葉'), findsNothing);
        await tap(t, 'word-edit-ゆいな');
        expect(find.text('削除'), findsNothing);
        await tap(t, 'word-cancel');
        await tap(t, 'word-delete-ゆいな');
        expect(registeredWords(store.state.settings).single.word, '優菜');
        expect(find.byType(SnackBar), findsNothing);
        await shot(t, 'deleted-${size.width.toInt()}');
        // Two deletions come back one by one, with their lists.
        await tap(t, 'word-undo');
        expect(mistakes(), ['結奈']);
        await tap(t, 'word-undo');
        expect(mistakes(), ['由奈子', '結奈']);
        // Before that came a corrected reading and two added mistakes.
        await tap(t, 'word-undo');
        await tap(t, 'word-undo');
        expect(mistakes(), ['由奈子']);
        await tap(t, 'word-undo');
        expect(mistakes(), isEmpty);
        for (var i = 0; i < 3; i++) {
          await tap(t, 'word-redo');
        }
        expect(mistakes(), ['由奈子', '結奈']);
        // Leaving the page forgets nothing.
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        await tap(t, 'setting-words');
        await tap(t, 'word-redo');
        expect(mistakes(), ['結奈']);
        store.fail = true;
        await tap(t, 'word-redo');
        expect(mistakes(), ['結奈']);
        store.fail = false;
        await tap(t, 'word-redo');
        expect(registeredWords(store.state.settings).single.word, '優菜');
        IconButton button(String key) =>
            t.widget<IconButton>(find.byKey(ValueKey(key)));
        expect(button('word-redo').onPressed, isNull);
        // Words changed elsewhere, such as by a backup, are never undone.
        await store.updateSettings(
          (_) => {wordsKey: storedWords(_list.take(2))},
        );
        await tap(t, 'word-ask');
        expect(asksFixedWords(store.state.settings), isFalse);
        expect(button('word-undo').onPressed, isNull);
        await tap(t, 'word-ask');
        expect(asksFixedWords(store.state.settings), isTrue);
        expect(store.state.settings.fields['futureSetting'], 'keep');
        expect(t.takeException(), isNull);
      });

      testWidgets('free plan is offered membership $size', (t) async {
        final store = ThemeStore();
        await mount(t, store, false, size, scale);
        await tap(t, 'setting-words');
        expect(find.byType(WordSettings), findsNothing);
        expect(find.text('プレミアムプランの特典です'), findsOneWidget);
        await t.tap(find.text('プレミアムプランに加入する'));
        await t.pumpAndSettle();
        expect(find.byType(PremiumPlanPage), findsOneWidget);
        expect(t.takeException(), isNull);
        await shot(t, 'plan-free-${size.width.toInt()}');
      });

      testWidgets('words stay but are closed after membership $size', (
        t,
      ) async {
        final store = ThemeStore();
        await store.updateSettings(
          (_) => {wordsKey: storedWords(_list.take(2))},
        );
        await mount(t, store, false, size, scale);
        await tap(t, 'setting-words');
        expect(find.byType(WordSettings), findsNothing);
        expect(find.text('プレミアムプランの特典です'), findsOneWidget);
        expect(registeredWords(store.state.settings), hasLength(2));
      });
    }

    for (final (size, scale) in [
      (const Size(320, 568), 1.0),
      (const Size(393, 852), 1.6),
      (const Size(320, 568), 2.4),
    ]) {
      testWidgets('labels never wrap $size $scale', (t) async {
        void check(String page) {
          for (final e in find.byType(RichText).evaluate()) {
            final p = e.renderObject! as RenderParagraph;
            final text = p.text.toPlainText();
            // The arrow uses another font, so its box sits differently.
            if (text.trim().isEmpty || text.contains('→')) continue;
            final lines = p
                .getBoxesForSelection(
                  TextSelection(baseOffset: 0, extentOffset: text.length),
                )
                .map((b) => (b.bottom / 2).round())
                .toSet();
            expect(
              lines.length,
              lessThanOrEqualTo(text.split('\n').length),
              reason: '$page: $text',
            );
          }
          expect(t.takeException(), isNull, reason: page);
        }

        final store = ThemeStore();
        await store.updateSettings(
          (_) => {
            wordsKey: storedWords(const [
              RegisteredWord('泰生', 'たいき', ['大樹']),
            ]),
          },
        );
        await mount(t, store, true, size, scale);
        check('settings');
        for (final id in [
          'premium',
          'theme',
          'words',
          'backup',
          'guide',
          'faq',
          'contact',
          'about',
        ]) {
          await tap(t, 'setting-$id');
          check(id);
          if (id == 'words') {
            await tap(t, 'word-たいき');
            check('mistakes');
            await tap(t, 'mistake-add-たいき');
            await t.binding.handlePopRoute();
            await t.pumpAndSettle();
          }
          await t.binding.handlePopRoute();
          await t.pumpAndSettle();
        }
        for (final i in [1, 2, 0]) {
          await tap(t, 'nav-action-$i');
          check('tab $i');
        }
        await t.pumpWidget(const SizedBox());
        await t.pump(const Duration(seconds: 5));
      });
    }

    testWidgets('a word with numbers is registered without a reading', (
      t,
    ) async {
      final store = ThemeStore();
      await mount(t, store, true, const Size(393, 852), 1);
      await tap(t, 'setting-words');
      final word = find.byKey(const ValueKey('word-text'));
      await tap(t, 'word-add');
      await t.enterText(word, 'M-1');
      await tap(t, 'word-save');
      expect(find.byType(AlertDialog), findsNothing);
      // It opens by itself, because the mistakes do the work.
      await tap(t, 'mistake-add-M-1');
      await t.enterText(find.byKey(const ValueKey('mistake-text')), 'M1');
      await tap(t, 'mistake-save');
      await shot(t, 'no-reading');
      await tap(t, 'word-add');
      await t.enterText(word, 'M-1');
      await tap(t, 'word-save');
      expect(find.text('すでに登録されています'), findsOneWidget);
      await tap(t, 'word-cancel');
      // A reading can still be added later.
      await tap(t, 'word-edit-M-1');
      await t.enterText(find.byKey(const ValueKey('word-reading')), 'えむわん');
      await tap(t, 'word-save');
      final saved = registeredWords(store.state.settings).single;
      expect((saved.word, saved.reading), ('M-1', 'えむわん'));
      expect(saved.mistakes, ['M1']);
      await tap(t, 'word-delete-えむわん');
      expect(registeredWords(store.state.settings), isEmpty);
    });

    testWidgets('more than one hundred words can be registered', (t) async {
      final store = ThemeStore();
      await store.updateSettings(
        (_) => {
          wordsKey: [
            for (var i = 0; i < 100; i++)
              {
                'word': '言葉$i',
                'reading':
                    'あ${String.fromCharCode(0x3042 + i % 50)}'
                    '${String.fromCharCode(0x3042 + i ~/ 50)}',
              },
          ],
        },
      );
      await mount(t, store, true, const Size(393, 852), 1);
      await tap(t, 'setting-words');
      await tap(t, 'word-add');
      await t.enterText(find.byKey(const ValueKey('word-text')), '優菜');
      await t.enterText(find.byKey(const ValueKey('word-reading')), 'ゆうな');
      await tap(t, 'word-save');
      expect(find.byType(AlertDialog), findsNothing);
      expect(registeredWords(store.state.settings), hasLength(101));
    });
  });
}
