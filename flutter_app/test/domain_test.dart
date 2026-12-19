import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/domain/speech_draft.dart';
import 'package:oshaberi_nikki/data/migration.dart';

import 'fixtures.dart';

void main() {
  test('time boundaries preserve local date, month/year/leap changes', () {
    for (final pair in [
      (DateTime(2027, 1, 1, 4, 59), '2027-01-01'),
      (DateTime(2027, 1, 1, 5), '2027-01-01'),
      (DateTime(2027, 1, 1, 10, 59), '2027-01-01'),
      (DateTime(2027, 1, 1, 11), '2027-01-01'),
      (DateTime(2028, 2, 29, 8), '2028-02-29'),
      (DateTime(2028, 3, 1, 8), '2028-03-01'),
      (DateTime(2026, 3, 1, 8), '2026-03-01'),
    ]) {
      expect(targetDate(pair.$1), pair.$2);
    }
  });
  for (final pair in [
    ('七十五点', 75),
    ('７５点', 75),
    ('にじゅういち', 21),
    ('百', 100),
    ('0', 0),
    ('100点', 100),
    ('四十', 40),
  ]) {
    test(
      'Japanese score ${pair.$1}',
      () => expect(parseJapaneseScore(pair.$1), pair.$2),
    );
  }
  for (final invalid in [
    '101',
    '-1',
    '75.5',
    '7.5',
    '0.5',
    '７．５',
    '0x4B',
    '+75',
    '75abc',
    '75点か80点',
    '',
    '1000',
    '八十十一',
  ]) {
    test(
      'reject whole invalid score $invalid',
      () => expect(parseJapaneseScore(invalid), isNull),
    );
  }
  test(
    'partial correction replaces and final adoption is once per session',
    () {
      final draft = SpeechDraft('今日は');
      final token = draft.begin();
      draft.result(token, '公園');
      expect(draft.text, '今日は');
      expect(draft.visible, '今日は公園');
      draft.result(token, '公園に行った');
      expect(draft.visible, '今日は公園に行った');
      draft.finish(token);
      expect(draft.text, '今日は公園に行った');
      expect(draft.result(token, '遅延結果'), isFalse);
      expect(draft.finish(token), isFalse);
      final next = draft.begin();
      draft.result(next, '公園に行った');
      draft.finish(next);
      expect(draft.text, '今日は公園に行った公園に行った');
    },
  );
  test('manual selection and no-result stop preserve source', () {
    final draft = SpeechDraft('朝は公園へ');
    var token = draft.begin(selectionStart: 2, selectionEnd: 4);
    expect(draft.visible, '朝は公園へ');
    draft.result(token, '');
    expect(draft.visible, '朝は公園へ');
    draft.finish(token);
    expect(draft.text, '朝は公園へ');
    token = draft.begin(selectionStart: 2, selectionEnd: 4);
    draft.result(token, '海');
    draft.finish(token);
    expect(draft.text, '朝は海へ');
    draft.replace('手入力');
    token = draft.begin();
    expect(() => draft.replace('競合'), throwsStateError);
    draft.finish(token);
    expect(draft.text, '手入力');
  });
  test(
    'legacy values preserve identity, exact timestamps and unknown fields',
    () {
      final raw = oldFixture();
      final state = LegacyMigration.convert(raw);
      expect(
        state.entries['2026-12-16']!.fields,
        entryFields()
          ..remove('characterId')
          ..remove('characterComment'),
      );
      expect(raw, oldFixture());
      expect(
        jsonDecode(state.legacyRaw['diary_2026-12-16']!),
        state.entries.values.single.fields,
      );
      expect(state.settings.selected, 'serina');
      expect(
        state.settings.unlocked,
        containsAll([...baseCharacterIds, 'serina', 'future-character']),
      );
      expect(state.settings.stored['futureSetting'], '保持');
      expect(state.lastInterstitialDate, '2026-12-16');
      expect(state.migration!['entryCount'], 1);
    },
  );
  test('orphan valid diary is recovered without merging matching IDs', () {
    final raw = oldFixture()
      ..['diary_2026-12-15'] = jsonEncode(entryFields(date: '2026-12-15'));
    final state = LegacyMigration.convert(raw);
    expect(state.entries.length, 2);
    expect(state.migration!['recoveredUnindexedCount'], 1);
  });
  test('absent index permits all valid diary keys', () {
    final state = LegacyMigration.convert(
      oldFixture()..remove('diary_all_ids'),
    );
    expect(state.entries.length, 1);
    expect(state.migration!['recoveredUnindexedCount'], 1);
  });
  test('unknown or locked stored selection remains intact', () {
    final settings = DiarySettings({
      'selectedCharacterId': 'future-hidden',
      'unlockedCharacterIds': ['unknown'],
    });
    expect(settings.selected, 'leon');
    expect(settings.stored['selectedCharacterId'], 'future-hidden');
    expect(settings.unlocked, contains('unknown'));
  });
  for (final pair in [
    ('diary_all_ids', '["2026-12-17"]'),
    ('diary_all_ids', 'broken'),
    ('app_settings', '[]'),
    ('interstitial_last_date', '2026-02-30'),
    ('diary_2026-02-30', '{}'),
    ('diary_2026-12-16', jsonEncode({...entryFields(), 'score': 101})),
    ('diary_2026-12-16', jsonEncode({...entryFields(), 'score': 75.5})),
    (
      'diary_2026-12-16',
      jsonEncode({...entryFields(), 'targetDate': '2026-12-17'}),
    ),
    (
      'diary_2026-12-16',
      jsonEncode({...entryFields(), 'createdAt': 'invalid'}),
    ),
  ]) {
    test(
      'legacy invalid ${pair.$1} ${pair.$2.substring(0, pair.$2.length.clamp(0, 20))}',
      () {
        final raw = oldFixture()..[pair.$1] = pair.$2;
        expect(() => LegacyMigration.convert(raw), throwsFormatException);
        expect(raw[pair.$1], pair.$2);
      },
    );
  }
  test(
    'impossible or incomplete legacy timestamps fail without normalization',
    () {
      for (final timestamp in [
        '2026-02-30T12:00:00Z',
        '2026-12-17',
        '2026-12-17T25:00:00Z',
        '2026-12-17T12:65:00Z',
      ]) {
        expect(
          () => DiaryEntry({...entryFields(), 'updatedAt': timestamp}),
          throwsFormatException,
        );
      }
      expect(
        DiaryEntry({...entryFields(), 'updatedAt': '2026-12-17T12:00:00+09:00'})
            .updatedAt,
        '2026-12-17T12:00:00+09:00',
      );
    },
  );

  test('schema 1 single draft upgrades without changing diary data', () {
    final old = {
      'schema': 1,
      'revision': 11,
      'entries': {'2026-12-16': entryFields()},
      'settings': <String, dynamic>{},
      'legacyRaw': <String, String>{},
      'migration': null,
      'lastInterstitialDate': null,
      'draft': {'targetDate': '2026-12-15', 'content': '以前の書きかけ'},
    };
    final state = DiaryState.fromJson(old);
    expect(
      state.entries.values.single.fields,
      entryFields()
        ..remove('characterId')
        ..remove('characterComment'),
    );
    expect(state.drafts['2026-12-15']!['content'], '以前の書きかけ');
    expect(state.toJson()['schema'], 3);
  });
}
