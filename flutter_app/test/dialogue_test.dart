import 'package:oshaberi_nikki/domain/monthly_scores.dart';
import 'package:oshaberi_nikki/domain/diary_speech.dart';
import 'package:oshaberi_nikki/domain/reminder_copy.dart';

import 'fixtures.dart' show entryFields;

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/domain/home_speech.dart';
import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/ui/fixed_pages.dart';
import 'package:oshaberi_nikki/ui/diary_scene.dart';
import 'package:oshaberi_nikki/services/character_access.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Map<String, dynamic> data;
  setUpAll(() async {
    data = jsonMap(
      jsonDecode(await rootBundle.loadString('assets/characters.json')),
    );
    if (Platform.isMacOS) {
      final font = Directory('/System/Library/Fonts').listSync().firstWhere(
        (f) => f.path.contains(' W3.ttc') && f.path.contains('角'),
      );
      await (FontLoader('Roboto')..addFont(
            Future.value(
              ByteData.sublistView(await File(font.path).readAsBytes()),
            ),
          ))
          .load();
    }
  });
  test('all active candidates preserve keys counts diversity meaning lines and exact Kaito choice', () {
    final curated = jsonMap(
      jsonDecode(File('../tool/flutter_speech.json').readAsStringSync()),
    );
    expect(data['characters'].length, 82);
    expect(curated.length, 20);
    for (final c in data['characters']) {
      final description = c['description'] as String;
      if (c['id'] == 'emi') expect(description, '姉御肌で優しい関西人');
      if (c['id'] == 'nagisa') expect(description, '太陽みたいに明るいギャル');
      expect(description.characters.length, lessThanOrEqualTo(12));
      expect(description.contains(RegExp('[、。！？!?\r\n]')), false);
      expect(description.endsWith('キャラクター'), false);
      expect(c['fallbackCharacterId'], characterFallbacks[c['id']]);
    }
    expect(
      data['characters'].firstWhere((c) => c['id'] == 'leon')['description'],
      '元気いっぱいで前向き',
    );
    expect(
      data['characters'].firstWhere((c) => c['id'] == 'miria')['description'],
      '優しくて温かい',
    );
    var total = 0;
    for (final c in data['characters']) {
      final id = c['id'];
      final speech = jsonMap(data['speech'][id]);
      if (curated.containsKey(id)) expect(speech, curated[id]);
      for (final line in [
        ...speech['morningGreetings'],
        ...speech['askTodayScore'],
      ]) {
        expect(line, isNot(matches(RegExp('昨日|きのう|昨夜|ゆうべ'))));
      }
      expect(speech.length, 13);
      for (final item in speech.entries) {
        final list = (item.value as List).cast<String>();
        final merged =
            !curated.containsKey(id) &&
            const {
              'askContent',
              'saveCompleteMessages',
              'idleComments',
              'alreadyWrittenComments',
              'askDiaryContentChoice',
            }.contains(item.key);
        final count = item.key == 'askDiaryContentChoice' ? 5 : 8;
        expect(list.length, merged ? count - 1 : count);
        expect(list.toSet().length, list.length, reason: '$id/${item.key}');
        for (final text in list) {
          total++;
          if (item.key == 'askDiaryContentChoice') {
            expect(text, contains('？'), reason: id);
          }
          final lines = text.split('\n');
          expect(lines.length, lessThanOrEqualTo(2));
          expect(text, isNot(matches(RegExp(r'[？?！!][^\n]'))));
          if (item.key.endsWith('Reactions')) {
            expect(lines.length, 2);
            expect(text, isNot(matches(RegExp('聞かせ|話して|教えて|残して|書いて|書こう'))));
          }
          if (item.key.endsWith('Reactions') ||
              item.key.startsWith('ask') && item.key != 'askTodayScore') {
            expect(text, isNot(matches(RegExp('今日|今夜|本日|今宵'))));
          }
          expect(text.contains(RegExp('[、。\r]')), false);
          for (final line in lines) {
            expect(line.isNotEmpty, true);
            expect(line.trim(), line);
            expect(line.characters.length, lessThanOrEqualTo(18));
          }
        }
      }
    }
    expect(total, 7972);
    expect(
      data['speech']['gou']['askDiaryContentChoice'],
      contains('点数で日記は完成だ！\n本文はどうする？'),
    );
    expect(
      data['speech']['maou']['askDiaryContentChoice'],
      contains('点数で日記は完成だぞ\n本文はどうするのだ？'),
    );
    final catalog = CharacterCatalog(data);
    for (final example in {
      100: '素敵な一日でしたね',
      65: 'いろいろなことがあった中で',
      30: '大変な一日でしたね',
      0: '無理に元気を出さなくても',
    }.entries) {
      final seen = <String>{};
      for (var i = 0; i < 3; i++) {
        final line = catalog.reaction('miria', example.key);
        expect(line.split('\n').length, 2);
        expect(seen.add(line), isTrue);
      }
      final kind = example.key >= 80
          ? 'high'
          : example.key > 40
          ? 'normal'
          : 'low';
      final lines = (data['speech']['miria']['${kind}ScoreReactions'] as List)
          .cast<String>();
      expect(
        lines.any((line) => line.startsWith('${example.value}\n')),
        isTrue,
      );
    }
    expect(
      data['speech']['kaito']['askDiaryContentChoice'].first,
      '日記の中身も書いていく？\nゆっくりでいいよ',
    );
    expect(data['speech'].containsKey('hana'), true);
  });
  test('82 speakers use date-safe prompts, optional body and complete score-only diaries', () {
    final catalog = CharacterCatalog(data);
    final unsafe = RegExp(
      '言葉が浮かぶまで|言葉がなくても|言葉が出るまで|一行だけでも|一行書|一筆したため|一筆残|一言だけでも|ひと言だけでも|続きをお待ち|朝の目標を宣言|灯りを落と|明かりを落と|照明を落と|窓を開けて風を入れ|音を消して|灯りをつけて|灯籠に火を入れ',
    );
    for (final character in catalog.characters) {
      final id = character['id'] as String;
      final pools = jsonMap(catalog.speech[id]);
      final month = MonthlyScores(DateTime(2026, 12), {
        '2026-12-16': DiaryEntry(entryFields()),
      }, DateTime(2026, 12, 23));
      final names = [
        character['name'],
        if (id == 'rinka') ...['凜花', 'リンカ', 'りんか'],
        if (id == 'chiyobaa') 'ばあちゃん',
        if (id == 'lulu') ...['こっちはルル', 'ルル'],
        if (id == 'leon') '僕',
      ];
      final introduction = RegExp(
        '^(${names.join('|')})(だよぉ?|です|じゃ|でござる|どす|ばい|だぞ|だピヨ|よ|だ|やで|やよ)?[！!]?\$',
      );
      for (final line in [
        ...pools.values.expand((v) => (v as List).cast<String>()),
        ...homeLines[id]!.values.expand((v) => v),
        reminderCopy[id]!,
        for (final page in [1, 3, 5, 7]) month.speech(page, id),
      ]) {
        expect(line, isNot(matches(unsafe)), reason: '$id $line');
        for (final part in line.split('\n')) {
          expect(part, isNot(matches(introduction)), reason: '$id $line');
        }
        expect(line.split('\n').length, lessThanOrEqualTo(2));
        for (final part in line.split('\n')) {
          expect(
            part.characters.length,
            lessThanOrEqualTo(18),
            reason: '$id $line',
          );
        }
      }
      for (final hour in [0, 5, 11, 17]) {
        final now = DateTime(2026, 12, 22, hour);
        final date = dateKey(now);
        final missing = DiarySpeech.forDay(id, now, null);
        expect(missing.record, DiaryRecord.missing);
        expect(missing.homeKind(DiaryMoment.greeting, {}), homeGreeting(now));
        expect(
          missing.homeKind(DiaryMoment.home, {}) == HomeLine.comfort,
          now.hour < 5,
        );
        for (final score in [0, 30, 40, 41, 69, 70, 79, 80, 90, 100]) {
          for (final content in ['', '本文あり']) {
            final entry = DiaryEntry(
              entryFields(date: date, score: score, text: content),
            );
            final context = DiarySpeech.forDay(id, now, entry);
            expect(
              context.record,
              content.isEmpty ? DiaryRecord.scoreOnly : DiaryRecord.withBody,
            );
            expect(
              context.homeKind(DiaryMoment.home, {date: entry}),
              isIn([null, HomeLine.comfort]),
            );
            expect(context.promptPool(DiaryMoment.score), 'askTodayScore');
            final past = DiarySpeech.forDay(
              id,
              now.add(const Duration(days: 1)),
              entry,
            );
            expect(past.promptPool(DiaryMoment.score), 'askYesterdayScore');
            for (final moment in [
              DiaryMoment.score,
              DiaryMoment.choice,
              DiaryMoment.input,
            ]) {
              expect(
                (pools[past.promptPool(moment)] as List).join(),
                isNot(matches(RegExp('今日|昨日|きのう|今夜|本日'))),
              );
            }
            final key = score >= 80
                ? 'highScoreReactions'
                : score > 40
                ? 'normalScoreReactions'
                : 'lowScoreReactions';
            final result = context.response(catalog, DiaryMoment.saved);
            expect(pools[key], contains(result));
            expect(
              pools[key],
              contains(past.response(catalog, DiaryMoment.reading)),
            );
            expect(
              context.response(
                catalog,
                DiaryMoment.returning,
                retained: result,
              ),
              result,
            );
            expect(
              past.response(
                catalog,
                DiaryMoment.returning,
                retained: result,
              ),
              result,
            );
          }
        }
      }
    }
    expect(
      homeLines['shizuru']![HomeLine.night],
      contains('お疲れさまです\n夜の静けさが好きです'),
    );
    expect(
      homeLines['yura']![HomeLine.night]!.join(),
      contains('夜はリボンをほどく時間だよ'),
    );
    expect(homeLines['yura']![HomeLine.comfort], contains('無理に結び直さなくていいよ'));
    expect(
      jsonMap(catalog.speech['shizuru'])['lowScoreReactions'],
      contains('ご自分をいたわってください\nそっと寄り添わせてください'),
    );
  });
  test('names stay in the header and ordinary references remain', () {
    expect(homeLines['rinka']![HomeLine.morningChat], contains('まず何から始めよっか？'));
    expect(homeLines['yui']![HomeLine.morning], contains('おはよう'));
    expect(homeLines['nyao']![HomeLine.noon], contains('こんにちは'));
    expect(data['speech']['himari']['idleComments'], contains('ここにいますよ！'));
    expect(
      homeLines['jiiyamaru']![HomeLine.morningChat]!.last,
      contains('じいや丸も張り切りますぞ'),
    );
    expect(
      data['characters'].firstWhere((c) => c['id'] == 'rinka')['name'],
      '凛花',
    );
  });
  test('all greeting transitions avoid repeating a self-introduction', () {
    final catalog = CharacterCatalog(data);
    for (final entry in homeLines.entries) {
      final lines = entry.value;
      for (final greeting in lines[HomeLine.morning]!) {
        final next = catalog.pick(
          entry.key,
          'morning',
          lines[HomeLine.morningChat]!,
          after: greeting,
        );
        expect(
          next.split('\n').first,
          isNot(greeting.split('\n').last),
          reason: entry.key,
        );
      }
      for (final score in [0, 30, 65, 100]) {
        final recent = <String>[];
        for (var i = 0; i < 12; i++) {
          final message = catalog.reaction(entry.key, score);
          expect(recent, isNot(contains(message)), reason: entry.key);
          recent.add(message);
          if (recent.length > 2) recent.removeAt(0);
        }
      }
    }
  });
  testWidgets(
    'approved questions and reactions render with the authored line break',
    (t) async {
      for (final message in [
        '点数で日記は完成だ！\n本文はどうする？',
        '点数で日記は完成だぞ\n本文はどうするのだ？',
        '素敵な一日でしたね\n私もうれしいです',
        'いろいろなことがあった中で\nよく頑張りましたね',
        '大変な一日でしたね\nゆっくり休んでくださいね',
        '無理に元気を出さなくても\n大丈夫ですよ',
      ]) {
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
                child: SizedBox(
                  width: 288,
                  height: 130,
                  child: SpeechBubble(name: '確認', text: message, compact: true),
                ),
              ),
            ),
          ),
        );
        expect(t.widget<Text>(find.text(message)).softWrap, false);
        expect(find.byType(PageButtons), findsNothing);
        expect(t.takeException(), isNull);
      }
    },
  );
  test(
    'all characters have distinct, short and context-specific home lines',
    () {
      var total = 0;
      expect(homeLines.keys.toSet(), {
        for (final c in data['characters']) c['id'],
      });
      for (final speech in homeLines.values) {
        // Short greetings may be shared across speakers after removing names.
        final seen = <String>{};
        expect(speech.keys.toSet(), HomeLine.values.toSet());
        for (final entry in speech.entries) {
          expect(entry.value.length, greaterThanOrEqualTo(2));
          for (final text in entry.value) {
            expect(text, isNot(matches(RegExp(r'[？?！!][^\n]'))));
            total++;
            expect(seen.add(text.replaceAll('\n', '')), isTrue, reason: text);
            expect(text, isNot(matches(RegExp('[、。]|昨日|きのう|保存|記録完了'))));
            if (entry.key != HomeLine.invitation) {
              expect(text, isNot(contains('日記')));
            }
            expect(text.split('\n').length, lessThanOrEqualTo(2));
            for (final row in text.split('\n')) {
              expect(row.characters.length, inInclusiveRange(1, 18));
              expect(row.trim(), row);
            }
          }
        }
      }
      expect(total, 1476);
    },
  );
  for (final config in [
    (const Size(390, 844), 1.0),
    (const Size(320, 568), 1.3),
  ]) {
    testWidgets(
      'all 7972 editor and 1476 home Japanese line metrics fit two body lines ${config.$1}',
      (t) async {
        t.view.physicalSize = config.$1;
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        t.platformDispatcher.textScaleFactorTestValue = config.$2;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => SizedBox(
                  height: 130,
                  width: config.$1.width - 48,
                  child: const SpeechBubble(
                    name: 'ミリア',
                    text: '今日の気持ちを\n少し整理してまいりましょう',
                    compact: false,
                  ),
                ),
              ),
            ),
          ),
        );
        final context = t.element(find.byType(SpeechBubble));
        final compact = config.$1.width == 320;
        final width =
            config.$1.width - (compact ? 32 : 48) - (compact ? 20 : 40);
        final style = sceneMessageStyle(
          context,
          compact,
        ).copyWith(fontFamily: 'Roboto');
        final painter = TextPainter(
          textDirection: TextDirection.ltr,
          textScaler: TextScaler.linear(config.$2),
          locale: const Locale('ja'),
        );
        for (final c in data['characters']) {
          painter.text = TextSpan(
            text: c['description'] as String,
            style: const TextStyle(fontFamily: 'Roboto', fontSize: 14),
          );
          painter.layout(maxWidth: config.$1.width - 56);
          expect(
            painter.computeLineMetrics().length,
            1,
            reason: 'description ${c['id']}',
          );
          for (final list in [
            ...(data['speech'][c['id']] as Map).values,
            ...homeLines[c['id']]!.values,
          ]) {
            for (final text in list) {
              painter.text = TextSpan(text: text as String, style: style);
              painter.layout(maxWidth: width);
              expect(
                painter.computeLineMetrics().length,
                lessThanOrEqualTo(2),
                reason: '${c['id']}: $text',
              );
              expect(painter.width, lessThanOrEqualTo(width));
            }
          }
        }
        painter.dispose();
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  test('all active expression aliases resolve to five approved assets and old three are absent', () {
    final catalog = CharacterCatalog(data);
    for (final pair in [
      ('normal', 'normal'),
      ('happy', 'joy'),
      ('worry', 'concern'),
      ('joy', 'joy'),
      ('anger', 'anger'),
      ('concern', 'concern'),
      ('content', 'content'),
    ]) {
      final asset = characterPortraitAsset(catalog, 'miria', pair.$1);
      expect(asset, 'assets/characters/miria-approved/miria_${pair.$2}.webp');
      expect(File(asset).existsSync(), true);
    }
    for (final expression in ['normal', 'happy', 'worry']) {
      expect(
        File('assets/characters/miria_$expression.png').existsSync(),
        false,
      );
    }
    final paths = <String>{};
    for (final c in catalog.characters) {
      final id = c['id'] as String;
      for (final pair in [
        ('normal', 'normal'),
        ('happy', 'joy'),
        ('worry', 'concern'),
        ('joy', 'joy'),
        ('anger', 'anger'),
        ('concern', 'concern'),
        ('content', 'content'),
        ('unknown', 'normal'),
      ]) {
        final asset = characterPortraitAsset(catalog, id, pair.$1);
        final directory = id == 'miria' ? 'miria-approved' : 'portraits';
        expect(asset, 'assets/characters/$directory/${id}_${pair.$2}.webp');
        paths.add(asset);
        expect(File(asset).existsSync(), true);
      }
      for (final old in ['normal', 'happy', 'worry']) {
        expect(File('assets/characters/${id}_$old.png').existsSync(), false);
      }
    }
    expect(paths.length, catalog.characters.length * 5);
    expect(
      characterPortraitAsset(catalog, 'unknown-legacy-id', 'happy'),
      'assets/characters/portraits/leon_joy.webp',
    );
  });
}
