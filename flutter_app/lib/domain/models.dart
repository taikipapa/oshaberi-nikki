import 'dart:convert';
import 'dart:math';

import 'ui_theme.dart';

const baseCharacterIds = ['leon', 'miria', 'himari', 'chiyobaa'];
String dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
String targetDate(DateTime now) => dateKey(now.toLocal());
bool validDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return false;
  final parsed = DateTime.tryParse(value);
  return parsed != null && dateKey(parsed) == value;
}

bool validTimestamp(String value) {
  final match = RegExp(
    r'^(\d{4}-\d{2}-\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d+)?(Z|[+-]\d{2}:\d{2})$',
  ).firstMatch(value);
  if (match == null ||
      !validDate(match[1]!) ||
      int.parse(match[2]!) > 23 ||
      int.parse(match[3]!) > 59 ||
      int.parse(match[4]!) > 59) {
    return false;
  }
  final zone = match[5]!;
  if (zone != 'Z' &&
      (int.parse(zone.substring(1, 3)) > 23 ||
          int.parse(zone.substring(4, 6)) > 59)) {
    return false;
  }
  return DateTime.tryParse(value) != null;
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

// Only remove fields produced by earlier diary/editor versions. User text,
// settings and opaque extensions (including nested keys) are independent.
Map<String, dynamic> diaryData(Map<String, dynamic> fields) => {...fields}
  ..remove('characterId')
  ..remove('characterComment')
  ..remove('reactionScore');

Map<String, String> cleanLegacyDiaries(Map<String, String> raw) => {
  for (final item in raw.entries)
    item.key: item.key.startsWith('diary_') && validDate(item.key.substring(6))
        ? jsonEncode(diaryData(jsonMap(jsonDecode(item.value))))
        : item.value,
};

class DiaryEntry {
  DiaryEntry(Map<String, dynamic> fields)
    : fields = Map.unmodifiable(diaryData(fields)) {
    for (final key in [
      'id',
      'targetDate',
      'content',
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
  UiThemeKind? get uiTheme => readUiTheme(fields['uiTheme']);
  bool get hasSupportedUiTheme => supportedUiTheme(fields['uiTheme']);
  String get contentInput => fields['contentInputMethod'] as String? ?? 'voice';
  Set<String> get unlocked => {
    ...baseCharacterIds,
    ...List<String>.from(fields['unlockedCharacterIds'] as List? ?? []),
  };
  // Keep the stored selection intact even when it cannot currently be displayed.
  String get selected => unlocked.contains(fields['selectedCharacterId'])
      ? fields['selectedCharacterId'] as String
      : 'leon';
  // Independent of entries and drafts. Never reconstruct usage from legacy IDs.
  static const _usageKey = 'characterUsageV1';

  int usageDays(String id) {
    final usage = fields[_usageKey];
    if (usage is! Map) return 0;
    final item = usage[id];
    if (item is! Map) return 0;
    final days = item['days'], last = item['lastDay'];
    return days is int && days > 0 && last is String && validDate(last)
        ? days
        : 0;
  }

  DiarySettings recordUsage(String id, DateTime instant) {
    final usage = fields[_usageKey] ?? const <String, dynamic>{};
    if (usage is! Map) return this;
    final days = usageDays(id);
    final day = targetDate(instant);
    // Preserve unrecognized records and never credit a clock rollback twice.
    if (usage.containsKey(id) &&
        (days == 0 || day.compareTo(usage[id]['lastDay'] as String) <= 0)) {
      return this;
    }
    return DiarySettings({
      ...fields,
      _usageKey: {
        ...usage,
        id: {
          if (usage[id] is Map) ...(usage[id] as Map),
          'days': days + 1,
          'lastDay': day,
        },
      },
    });
  }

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
    this.sourceSchema = schema,
    this.extensions = const {},
    Map<String, DiaryEntry> entries = const {},
    DiarySettings? settings,
    this.migration,
    Map<String, String> legacyRaw = const {},
    this.lastInterstitialDate,
    Map<String, dynamic>? draft,
    Map<String, Map<String, dynamic>> drafts = const {},
  }) : entries = Map.unmodifiable(entries),
       settings = settings ?? DiarySettings(),
       legacyRaw = Map.unmodifiable(legacyRaw),
       drafts = _mergeDrafts(drafts, draft);
  static const schema = 3;
  final int sourceSchema;
  final Map<String, dynamic> extensions;
  final int revision;
  final Map<String, DiaryEntry> entries;
  final DiarySettings settings;
  final Map<String, dynamic>? migration;
  final Map<String, String> legacyRaw;
  final String? lastInterstitialDate;
  final Map<String, Map<String, dynamic>> drafts;
  Map<String, dynamic>? get draft => drafts.isEmpty ? null : drafts.values.last;
  static Map<String, Map<String, dynamic>> _mergeDrafts(
    Map<String, Map<String, dynamic>> drafts,
    Map<String, dynamic>? draft,
  ) {
    final result = <String, Map<String, dynamic>>{...drafts};
    if (draft != null) {
      final date = draft['targetDate'];
      if (date is! String || !validDate(date)) {
        throw const FormatException('Invalid draft date');
      }
      result[date] = draft;
    }
    for (final item in result.entries) {
      if (!validDate(item.key) || item.value['targetDate'] != item.key) {
        throw const FormatException('Invalid draft index');
      }
    }
    return Map.unmodifiable({
      for (final item in result.entries)
        item.key: Map<String, dynamic>.unmodifiable(diaryData(item.value)),
    });
  }

  Map<String, dynamic> toJson() => {
    ...extensions,
    'schema': schema,
    'revision': revision,
    'entries': {
      for (final item in entries.entries) item.key: item.value.fields,
    },
    'settings': settings.stored,
    'migration': migration,
    'legacyRaw': legacyRaw,
    'lastInterstitialDate': lastInterstitialDate,
    'drafts': drafts,
  };
  factory DiaryState.fromJson(Map<String, dynamic> json) {
    if (![1, 2, schema].contains(json['schema']) ||
        json['revision'] is! int ||
        (json['revision'] as int) < 1) {
      throw const FormatException('Unknown storage schema');
    }
    final entries = {
      for (final item in jsonMap(json['entries']).entries)
        item.key: DiaryEntry(jsonMap(item.value)),
    };
    if (entries.entries.any((item) => item.key != item.value.date)) {
      throw const FormatException('Diary index mismatch');
    }
    final raw = Map<String, String>.from(jsonMap(json['legacyRaw']));
    final legacyDraft = json['schema'] == 1 && json['draft'] != null
        ? jsonMap(json['draft'])
        : null;
    return DiaryState(
      sourceSchema: json['schema'] as int,
      extensions: Map.unmodifiable(
        {...json}..removeWhere(
          (key, _) => const {
            'schema',
            'revision',
            'entries',
            'settings',
            'migration',
            'legacyRaw',
            'lastInterstitialDate',
            'draft',
            'drafts',
          }.contains(key),
        ),
      ),
      revision: json['revision'] as int,
      entries: entries,
      settings: DiarySettings(jsonMap(json['settings'])),
      migration: json['migration'] == null ? null : jsonMap(json['migration']),
      // Schema 3 already contains a sanitized copy. Avoid reparsing the
      // full Expo history on every draft save and generation check.
      legacyRaw: json['schema'] == schema ? raw : cleanLegacyDiaries(raw),
      lastInterstitialDate: json['lastInterstitialDate'] as String?,
      draft: legacyDraft,
      drafts: json['drafts'] == null
          ? {}
          : {
              for (final item in jsonMap(json['drafts']).entries)
                item.key: jsonMap(item.value),
            },
    );
  }
  DiaryState copy({
    Map<String, dynamic>? extensions,
    int? revision,
    Map<String, DiaryEntry>? entries,
    DiarySettings? settings,
    String? lastInterstitialDate,
    Map<String, dynamic>? draft,
    Map<String, Map<String, dynamic>>? drafts,
    bool clearDraft = false,
  }) => DiaryState(
    extensions: extensions ?? this.extensions,
    revision: revision ?? this.revision,
    entries: entries ?? this.entries,
    settings: settings ?? this.settings,
    migration: migration,
    legacyRaw: legacyRaw,
    lastInterstitialDate: lastInterstitialDate ?? this.lastInterstitialDate,
    drafts: clearDraft ? {} : drafts ?? this.drafts,
    draft: clearDraft ? null : draft,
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
  final Random _random = Random();
  // Session-only history. Never write a narrator or reaction into a diary.
  final _recent = <(String, String), List<String>>{};
  String pick(
    String id,
    String kind,
    List<String> candidates, {
    String? after,
  }) {
    // The greeting and its follow-up are different pools but share one bubble.
    if (after != null) {
      final lastLine = after.split('\n').last;
      final alternatives = candidates
          .where((t) => t.split('\n').first != lastLine)
          .toList();
      if (alternatives.isNotEmpty) candidates = alternatives;
    }
    final recent = _recent.putIfAbsent((id, kind), () => []);
    while (recent.length >= candidates.length || recent.length > 2) {
      recent.removeAt(0);
    }
    final choices = candidates.where((line) => !recent.contains(line)).toList();
    // Reversing the same two thoughts still sounds like a repetition.
    final previous = recent.isEmpty ? <String>[] : recent.last.split('\n');
    final fresh = choices
        .where((t) => !t.split('\n').any(previous.contains))
        .toList();
    final pool = fresh.isEmpty ? choices : fresh;
    final line = pool[_random.nextInt(pool.length)];
    recent.add(line);
    return line;
  }

  String displayId(String id) =>
      characters.any((e) => e['id'] == id) ? id : 'leon';
  String name(String id) =>
      characters.firstWhere((e) => e['id'] == displayId(id))['name'] as String;
  String phrase(String id, String kind) {
    final set = jsonMap(speech[id] ?? speech['leon']);
    final candidates = set[kind] as List;
    return pick(id, kind, candidates.cast<String>());
  }

  String reaction(String id, int score) {
    if (id == 'miria' && score <= 40) {
      final lines = (jsonMap(speech[id])['lowScoreReactions'] as List)
          .cast<String>();
      // Reserve the gentlest phrases for zero without equating it to no entry.
      return score == 0
          ? pick(id, 'zero', lines.sublist(4))
          : pick(id, 'low', lines.sublist(0, 4));
    }
    return phrase(
      id,
      score >= 80
          ? 'highScoreReactions'
          : score > 40
          ? 'normalScoreReactions'
          : 'lowScoreReactions',
    );
  }
}

int? parseJapaneseScore(String raw) {
  var value = raw
      .replaceAllMapped(
        RegExp(r'[０-９]'),
        (m) => String.fromCharCode(m[0]!.codeUnitAt(0) - 0xfee0),
      )
      .replaceAll(RegExp(r'[\s　。!！]'), '')
      .replaceAll(RegExp(r'(点|てん)$'), '');
  final direct = RegExp(r'^[0-9]+$').hasMatch(value)
      ? int.tryParse(value)
      : null;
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
