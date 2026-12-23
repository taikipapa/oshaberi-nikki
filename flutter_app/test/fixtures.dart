import 'dart:convert';

import 'package:oshaberi_nikki/data/migration.dart';
import 'package:oshaberi_nikki/domain/models.dart';

Map<String, dynamic> entryFields({
  String date = '2026-12-16',
  String text = '公園を散歩した。楽しかった😊',
  int score = 75,
}) => {
  'id': 'legacy-fixed-id',
  'targetDate': date,
  'score': score,
  'content': text,
  'characterId': 'serina',
  'characterComment': '保存されていたコメント',
  'createdAt': '2026-12-16T11:12:13.456Z',
  'updatedAt': '2026-12-16T11:13:14.567Z',
  'futureField': {'keep': true},
};
Map<String, String> oldFixture() => {
  'diary_2026-12-16': jsonEncode(entryFields()),
  'diary_all_ids': '["2026-12-16"]',
  'app_settings': jsonEncode({
    'scoreInputMethod': 'manual',
    'contentInputMethod': 'manual',
    'selectedCharacterId': 'serina',
    'unlockedCharacterIds': ['serina', 'future-character'],
    'futureSetting': '保持',
  }),
  'interstitial_last_date': '2026-12-16',
  'unrelated_future_key': 'raw value preserved',
};

class FakeLegacy implements LegacyReader {
  FakeLegacy(this.values);
  Map<String, String> values;
  int reads = 0;
  bool fail = false;
  @override
  Future<Map<String, String>> read() async {
    reads++;
    if (fail) throw StateError('Read failed');
    return Map.from(values);
  }
}

DiaryEntry diary([String date = '2026-12-16']) =>
    DiaryEntry(entryFields(date: date));

/// Today's evening, when the home button always means today. Screens that do
/// not test the day rule use it so results do not depend on when they run.
DateTime eveningClock() {
  final now = DateTime.now();
  return DateTime(now.year, now.month, now.day, 18);
}
