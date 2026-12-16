import 'dart:convert';

const baseCharacterIds = ['leon', 'miria', 'himari', 'chiyobaa'];
String dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
String targetDate(DateTime now) => dateKey(
  now.hour >= 5 && now.hour <= 10
      ? DateTime(now.year, now.month, now.day - 1)
      : now,
);
bool validDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
  final parsed = DateTime.tryParse(value);
  return parsed != null && dateKey(parsed) == value;
}

bool validTimestamp(String value) {
  final match=RegExp(r'^(\d{4}-\d{2}-\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d+)?(Z|[+-]\d{2}:\d{2})$').firstMatch(value);
  if (match==null || !validDate(match[1]!) || int.parse(match[2]!)>23 || int.parse(match[3]!)>59 || int.parse(match[4]!)>59) { return false; }
  final zone=match[5]!;
  if (zone!='Z' && (int.parse(zone.substring(1,3))>23 || int.parse(zone.substring(4,6))>59)) { return false; }
  return DateTime.tryParse(value)!=null;
}
Map<String, dynamic> jsonMap(Object? value) {
  if (value is! Map || value.keys.any((key) => key is! String)) {
    throw const FormatException('Invalid object');
  }
  return Map<String, dynamic>.from(value);
}

String canonicalJson(Object? value) {
  Object? sort(Object? input) {
    if (input is Map) {
      return {
        for (final key in input.keys.map((e) => e as String).toList()..sort())
          key: sort(input[key]),
      };
    }
    if (input is List) return input.map(sort).toList();
    return input;
  }

  return jsonEncode(sort(value));
}

class DiaryEntry {
  DiaryEntry(Map<String, dynamic> fields) : fields = Map.unmodifiable(fields) {
    for (final key in [
      'id',
      'targetDate',
      'content',
      'characterId',
      'characterComment',
      'createdAt',
      'updatedAt',
    ]) {
      if (fields[key] is! String) throw FormatException('Invalid diary $key');
    }
    if ((fields['id'] as String).isEmpty ||
        !validDate(date) ||
        fields['score'] is! int ||
        score < 0 ||
        score > 100 ||
        !validTimestamp(createdAt) ||
        !validTimestamp(updatedAt)) {
      throw const FormatException('Invalid diary values');
    }
  }
  final Map<String, dynamic> fields;
  String get id => fields['id'] as String;
  String get date => fields['targetDate'] as String;
  int get score => fields['score'] as int;
  String get content => fields['content'] as String;
  String get characterId => fields['characterId'] as String;
  String get comment => fields['characterComment'] as String;
  String get createdAt => fields['createdAt'] as String;
  String get updatedAt => fields['updatedAt'] as String;
}

class DiarySettings {
  DiarySettings([Map<String, dynamic> fields = const {}])
    : fields = Map.unmodifiable(fields) {
    for (final key in ['scoreInputMethod', 'contentInputMethod']) {
      if (fields.containsKey(key) &&
          !['voice', 'manual'].contains(fields[key])) {
        throw FormatException('Invalid $key');
      }
    }
    if (fields.containsKey('unlockedCharacterIds') &&
        (fields['unlockedCharacterIds'] is! List ||
            (fields['unlockedCharacterIds'] as List).any(
              (e) => e is! String,
            ))) {
      throw const FormatException('Invalid unlocks');
    }
    if (fields.containsKey('selectedCharacterId') &&
        fields['selectedCharacterId'] is! String) {
      throw const FormatException('Invalid selection');
    }
  }
  final Map<String, dynamic> fields;
  String get scoreInput => fields['scoreInputMethod'] as String? ?? 'voice';
  String get contentInput => fields['contentInputMethod'] as String? ?? 'voice';
  Set<String> get unlocked => {
    ...baseCharacterIds,
    ...List<String>.from(fields['unlockedCharacterIds'] as List? ?? []),
  };
  // Keep the stored selection intact even when it cannot currently be displayed.
  String get selected => unlocked.contains(fields['selectedCharacterId'])
      ? fields['selectedCharacterId'] as String
      : 'leon';
  Map<String, dynamic> get stored => {
    ...fields,
    'scoreInputMethod': scoreInput,
    'contentInputMethod': contentInput,
    'unlockedCharacterIds': unlocked.toList(),
    'selectedCharacterId': fields['selectedCharacterId'] ?? 'leon',
  };
}

class DiaryState {
  DiaryState({
    this.revision = 0,
    Map<String, DiaryEntry> entries = const {},
    DiarySettings? settings,
    this.migration,
    Map<String, String> legacyRaw = const {},
    this.lastInterstitialDate,
    this.draft,
  }) : entries = Map.unmodifiable(entries),
       settings = settings ?? DiarySettings(),
       legacyRaw = Map.unmodifiable(legacyRaw);
  final int revision;
  final Map<String, DiaryEntry> entries;
  final DiarySettings settings;
  final Map<String, dynamic>? migration;
  final Map<String, String> legacyRaw;
  final String? lastInterstitialDate;
  final Map<String, dynamic>? draft;
  Map<String, dynamic> toJson() => {
    'schema': 1,
    'revision': revision,
    'entries': {
      for (final item in entries.entries) item.key: item.value.fields,
    },
    'settings': settings.stored,
    'migration': migration,
    'legacyRaw': legacyRaw,
    'lastInterstitialDate': lastInterstitialDate,
    'draft': draft,
  };
  factory DiaryState.fromJson(Map<String, dynamic> json) {
    if (json['schema'] != 1 ||
        json['revision'] is! int ||
        (json['revision'] as int) < 1) {
      throw const FormatException('Unknown storage schema');
    }
    final entries = {
      for (final e in jsonMap(json['entries']).entries)
        e.key: DiaryEntry(jsonMap(e.value)),
    };
    if (entries.entries.any((e) => e.key != e.value.date)) {
      throw const FormatException('Diary index mismatch');
    }
    return DiaryState(
      revision: json['revision'] as int,
      entries: entries,
      settings: DiarySettings(jsonMap(json['settings'])),
      migration: json['migration'] == null ? null : jsonMap(json['migration']),
      legacyRaw: Map<String, String>.from(jsonMap(json['legacyRaw'])),
      lastInterstitialDate: json['lastInterstitialDate'] as String?,
      draft: json['draft'] == null ? null : jsonMap(json['draft']),
    );
  }
  DiaryState copy({
    int? revision,
    Map<String, DiaryEntry>? entries,
    DiarySettings? settings,
    String? lastInterstitialDate,
    Map<String, dynamic>? draft,
    bool clearDraft = false,
  }) => DiaryState(
    revision: revision ?? this.revision,
    entries: entries ?? this.entries,
    settings: settings ?? this.settings,
    migration: migration,
    legacyRaw: legacyRaw,
    lastInterstitialDate: lastInterstitialDate ?? this.lastInterstitialDate,
    draft: clearDraft ? null : draft ?? this.draft,
  );
}

class CharacterCatalog {
  CharacterCatalog(Map<String, dynamic> data)
    : characters = List<Map<String, dynamic>>.unmodifiable(
        (data['characters'] as List).map(jsonMap).toList()..sort(
          (a, b) => (a['sortOrder'] as int).compareTo(b['sortOrder'] as int),
        ),
      ),
      speech = jsonMap(data['speech']);
  final List<Map<String, dynamic>> characters;
  final Map<String, dynamic> speech;
  String displayId(String id) =>
      characters.any((e) => e['id'] == id) ? id : 'leon';
  String name(String id) =>
      characters.firstWhere((e) => e['id'] == displayId(id))['name'] as String;
  String phrase(String id, String kind) {
    final set = jsonMap(speech[id] ?? speech['leon']);
    return (set[kind] as List).first as String;
  }

  String reaction(String id, int score) => phrase(
    id,
    score >= 80
        ? 'highScoreReactions'
        : score > 40
        ? 'normalScoreReactions'
        : 'lowScoreReactions',
  );
}

int? parseJapaneseScore(String raw) {
  var value = raw
      .replaceAllMapped(
        RegExp(r'[０-９]'),
        (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xfee0),
      )
      .replaceAll(RegExp(r'[\s　。!！]'), '')
      .replaceAll(RegExp(r'(点|てん)$'), '');
  final direct = int.tryParse(value);
  if (direct != null) return direct >= 0 && direct <= 100 ? direct : null;
  if (['百', 'ひゃく', 'いっぴゃく'].contains(value)) return 100;
  const ones = {
    'きゅう': 9,
    'く': 9,
    '九': 9,
    'はち': 8,
    '八': 8,
    'なな': 7,
    'しち': 7,
    '七': 7,
    'ろく': 6,
    '六': 6,
    'ご': 5,
    '五': 5,
    'よん': 4,
    'よ': 4,
    'し': 4,
    '四': 4,
    'さん': 3,
    '三': 3,
    'に': 2,
    '二': 2,
    'いち': 1,
    '一': 1,
    'ゼロ': 0,
    '零': 0,
    '〇': 0,
    'れい': 0,
    'まる': 0,
  };
  const tens = {
    'きゅうじゅう': 90,
    '九十': 90,
    'はちじゅう': 80,
    '八十': 80,
    'ななじゅう': 70,
    'しちじゅう': 70,
    '七十': 70,
    'ろくじゅう': 60,
    '六十': 60,
    'ごじゅう': 50,
    '五十': 50,
    'よんじゅう': 40,
    'しじゅう': 40,
    '四十': 40,
    'さんじゅう': 30,
    '三十': 30,
    'にじゅう': 20,
    '二十': 20,
    'じゅう': 10,
    '十': 10,
  };
  for (final item in tens.entries) {
    if (value.startsWith(item.key)) {
      value = value.substring(item.key.length);
      return value.isEmpty
          ? item.value
          : ones.containsKey(value)
          ? item.value + ones[value]!
          : null;
    }
  }
  return ones[value];
}
