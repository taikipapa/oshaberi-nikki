import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/domain/home_speech.dart';
import 'package:oshaberi_nikki/ui/app.dart';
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
    expect(data['characters'].length, 52);
    expect(curated.length, 20);
    for (final c in data['characters']) {
      final description = c['description'] as String;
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
    final baseline = jsonMap(
      jsonDecode(
        File('../docs/qa/input-modal-20261217/dialogue-base-740.json')
            .readAsStringSync(),
      ),
    );
    var total = 0;
    for (final c in data['characters']) {
      final id = c['id'];
      final speech = jsonMap(data['speech'][id]);
      if (curated.containsKey(id)) expect(speech, curated[id]);
      for (final item in jsonMap(baseline[id] ?? {}).entries) {
        if (item.key == 'morningGreetings') {
          for (final line in [
            ...speech[item.key],
            ...speech['askTodayScore'],
          ]) {
            expect(line, isNot(matches(RegExp('昨日|きのう|昨夜|ゆうべ'))));
          }
          continue;
        }
        expect(
          (speech[item.key] as List).take((item.value as List).length).toList(),
          item.value,
        );
      }
      expect(speech.length, 13);
      for (final item in speech.entries) {
        final list = (item.value as List).cast<String>();
        expect(list.length, item.key == 'askDiaryContentChoice' ? 5 : 8);
        expect(list.toSet().length, list.length, reason: '$id/${item.key}');
        for (final text in list) {
          total++;
          final lines = text.split('\n');
          expect(lines.length, lessThanOrEqualTo(2));
          expect(text.contains(RegExp('[、。\r]')), false);
          for (final line in lines) {
            expect(line.isNotEmpty, true);
            expect(line.trim(), line);
            expect(line.characters.length, lessThanOrEqualTo(18));
          }
        }
      }
    }
    expect(total, 5252);
    expect(
      data['speech']['kaito']['askDiaryContentChoice'].first,
      '日記の中身も書いていく？\nゆっくりでいいよ',
    );
    expect(data['speech'].containsKey('hana'), true);
  });
  test(
    'all characters have distinct, short and context-specific home lines',
    () {
      final seen = <String>{};
      expect(homeLines.keys.toSet(), {
        for (final c in data['characters']) c['id'],
      });
      for (final speech in homeLines.values) {
        expect(speech.keys.toSet(), HomeLine.values.toSet());
        for (final entry in speech.entries) {
          expect(entry.value.length, greaterThanOrEqualTo(2));
          for (final text in entry.value) {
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
      expect(seen.length, 936);
    },
  );
  for (final config in [
    (const Size(390, 844), 1.0),
    (const Size(320, 568), 1.3),
  ]) {
    testWidgets(
      'all 5252 editor and 936 home Japanese line metrics fit two body lines ${config.$1}',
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
