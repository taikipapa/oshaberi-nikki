import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../domain/models.dart';
import '../domain/ui_theme.dart';
import '../domain/word_book.dart';

const backupKey = 'deviceBackupV1';
const backupLimit = 32 * 1024 * 1024;
const entryKeys = {
  'id',
  'targetDate',
  'content',
  'score',
  'createdAt',
  'updatedAt',
};
const draftKeys = {
  'targetDate',
  'content',
  'score',
  'baseUpdatedAt',
  'phase',
  'pendingInput',
};
const inputKeys = {'text', 'baseline', 'mode', 'accepted'};
const preferenceKeys = {
  'contentInputMethod',
  'scoreInputMethod',
  'uiTheme',
  'reminderMinute',
  'selectedCharacterId',
  wordsKey,
};
typedef Fields = Map<String, dynamic>;

Fields _only(Fields source, Set<String> keys) => {
  for (final k in keys)
    if (source.containsKey(k)) k: source[k],
};
void _require(bool ok) {
  if (!ok) throw const FormatException('Invalid backup');
}

Fields _strict(dynamic input, Set<String> keys) {
  final f = jsonMap(input);
  _require(f.keys.every(keys.contains));
  return f;
}

// Only the destination device tracks unbacked calendar dates. Old metadata
// lacks the set, so derive its initial value from existing update timestamps.
Set<String>? unbackedDates(DiaryState state) {
  final meta = localBackup(state);
  final last = DateTime.tryParse(meta['last']?.toString() ?? '');
  if (last == null) return null;
  final dates = meta['pendingDates'];
  if (dates is List) {
    return dates.whereType<String>().where(state.entries.containsKey).toSet();
  }
  return {
    for (final e in state.entries.values)
      if (DateTime.tryParse(e.updatedAt)?.isAfter(last) == true) e.date,
  };
}

String? backupNotice(DiaryState state) {
  final pending = unbackedDates(state);
  if (pending == null) return 'アプリを削除するとデータも消えます';
  return pending.length >= 7 ? 'バックアップをお勧めします' : null;
}

DiarySettings recordBackupChange(
  DiaryState state,
  DiarySettings settings,
  String date, {
  bool deleted = false,
}) {
  final dates = unbackedDates(state);
  if (dates == null) return settings;
  if (deleted) {
    dates.remove(date);
  } else {
    dates.add(date);
  }
  return DiarySettings({
    ...settings.fields,
    backupKey: {...localBackup(state), 'pendingDates': dates.toList()..sort()},
  });
}

Fields localBackup(DiaryState state) {
  final v = state.settings.fields[backupKey];
  return v is Map ? jsonMap(v) : {};
}

List<Fields> backupTransactions(DiaryState state) {
  final meta = localBackup(state);
  return [
    if (meta['deferred'] is List)
      for (final tx in meta['deferred']) jsonMap(tx),
    if (meta['transaction'] is Map) jsonMap(meta['transaction']),
  ];
}

Fields _preferences(DiarySettings s) {
  final result = _only(s.stored, preferenceKeys);
  final theme = result['uiTheme'];
  if (theme == null) {
    result['uiTheme'] = {'version': 1, 'kind': 'classic'};
  } else if (theme is Map && supportedUiTheme(theme)) {
    result['uiTheme'] = {'version': 1, 'kind': theme['kind']};
  } else {
    result.remove('uiTheme');
  }
  final minute = result['reminderMinute'];
  if (minute is! int || minute < 0 || minute >= 1440) {
    result.remove('reminderMinute');
  }
  // Older releases refuse unknown keys, so only files that need it have it.
  final words = registeredWords(s);
  if (words.isEmpty) {
    result.remove(wordsKey);
  } else {
    result[wordsKey] = storedWords(words);
  }
  return result;
}

// Deliberately never serialize extensions, legacyRaw, receipts or the local
// destination. Unknown fields are not portable by default.
Fields portableData(DiaryState s) => {
  'format': 'oshaberi',
  'version': 1,
  'entries': [
    for (final date in s.entries.keys.toList()..sort())
      _only(s.entries[date]!.fields, entryKeys),
  ],
  // Keep the v1 container readable by older releases. The field is always
  // empty and contains no text or metadata from unfinished entries.
  'drafts': const [],
  'preferences': _preferences(s.settings),
};
Uint8List backupBytes(DiaryState s) =>
    utf8.encode(canonicalJson(portableData(s)));
String fingerprint(List<int> bytes) => sha256.convert(bytes).toString();

// Persist a cheap comparison and estimate at write time. Opening an unchanged
// store never serializes the backup or traverses its entries for scheduling.
DiaryState trackBackup(DiaryState s, {DiaryState? previous}) {
  final local = localBackup(s);
  if (local['folder'] is! String) return s;
  final data = portableData(s);
  final bytes = utf8.encode(canonicalJson(data));
  final digest = fingerprint(bytes);
  // Older clean generations already prove which character was saved. Never
  // infer a baseline from an older dirty generation (it may contain edits).
  final old = previous == null ? null : localBackup(previous);
  final selection =
      local['autoSelection'] ??
      (old != null &&
              old['saved'] != null &&
              old['saved'] == old['current'] &&
              old['saved'] == local['saved'] &&
              old['folder'] == local['folder']
          ? previous!.settings.stored['selectedCharacterId']
          : null);
  final prefs = data['preferences'] as Fields;
  final changedCharacter =
      selection is String && selection != prefs['selectedCharacterId'];
  if (changedCharacter) prefs['selectedCharacterId'] = selection;
  // Normalize a proven clean pre-upgrade checkpoint exactly once. Never
  // bless changes to the diary or overwrite a new destination's checkpoint.
  final normalize =
      previous != null &&
      previous.drafts.isNotEmpty &&
      old != null &&
      old['entriesOnly'] != true &&
      old['saved'] != null &&
      (old['autoCurrent'] ?? old['current']) == old['saved'] &&
      old['saved'] == local['saved'] &&
      old['folder'] == local['folder'];
  return s.copy(
    settings: DiarySettings({
      ...s.settings.fields,
      backupKey: {
        ...local,
        'entriesOnly': true,
        if (normalize)
          'saved': fingerprint(
            backupBytes(
              previous.copy(
                settings: DiarySettings({
                  ...previous.settings.stored,
                  if (selection is String) 'selectedCharacterId': selection,
                }),
              ),
            ),
          ),
        'current': digest,
        if (selection is String) 'autoSelection': selection,
        'autoCurrent': changedCharacter
            ? fingerprint(utf8.encode(canonicalJson(data)))
            : digest,
        'bytes': bytes.length + 52,
      },
    }),
  );
}

bool backupDue(DiaryState s) {
  final local = localBackup(s);
  if (local['folder'] is! String) return false;
  if (local['autoPolicyPending'] == true) return true;
  if ((local['autoCurrent'] ?? local['current']) == local['saved']) {
    return false;
  }
  // The previous release may have tracked a new draft since its last
  // successful backup. Recheck the portable entries before prompting.
  if (local['entriesOnly'] != true && s.drafts.isNotEmpty) {
    final data = portableData(s);
    final selection = local['autoSelection'];
    if (selection is String) {
      (data['preferences'] as Fields)['selectedCharacterId'] = selection;
    }
    return fingerprint(utf8.encode(canonicalJson(data))) != local['saved'];
  }
  return true;
}

class BackupData {
  BackupData._(this.entries, this.preferences);
  final Map<String, DiaryEntry> entries;
  final Fields preferences;
  factory BackupData.decode(Uint8List bytes) {
    _require(bytes.isNotEmpty && bytes.length <= backupLimit - 52);
    final text = utf8.decode(bytes);
    final root = _strict(jsonDecode(text), {
      'format',
      'version',
      'entries',
      'drafts',
      'preferences',
    });
    _require(
      root['format'] == 'oshaberi' &&
          root['version'] is int &&
          root['version'] == 1 &&
          root['entries'] is List &&
          root['drafts'] is List,
    );
    // Reject duplicate JSON keys and noncanonical representations.
    _require(canonicalJson(root) == text);
    final entries = <String, DiaryEntry>{};
    final ids = <String>{};
    for (final raw in root['entries']) {
      final e = DiaryEntry(_strict(raw, entryKeys));
      _require(!entries.containsKey(e.date) && ids.add(e.id));
      entries[e.date] = e;
    }
    // Validate the old v1 envelope, but discard draft data before preview.
    final drafts = <String>{};
    for (final raw in root['drafts']) {
      final d = _strict(raw, draftKeys);
      final date = d['targetDate'],
          score = d['score'],
          base = d['baseUpdatedAt'];
      _require(date is String && validDate(date) && !drafts.contains(date));
      _require(d['content'] == null || d['content'] is String);
      _require(
        score == null ||
            score is String ||
            score is int && score >= 0 && score <= 100,
      );
      _require(base == null || base is String && validTimestamp(base));
      _require(
        [
          null,
          'score',
          'choice',
          'content',
          'confirm',
          'saving',
          'error',
        ].contains(d['phase']),
      );
      if (d['pendingInput'] != null) {
        final input = _strict(d['pendingInput'], inputKeys);
        _require(
          input['text'] is String &&
              (input['baseline'] == null || input['baseline'] is String) &&
              [null, 'voice', 'manual'].contains(input['mode']) &&
              (input['accepted'] == null || input['accepted'] is bool),
        );
      }
      drafts.add(date as String);
    }
    final prefs = _strict(root['preferences'], preferenceKeys);
    DiarySettings(prefs);
    final minute = prefs['reminderMinute'];
    _require(minute == null || minute is int && minute >= 0 && minute < 1440);
    if (prefs['uiTheme'] != null) {
      _strict(prefs['uiTheme'], {'version', 'kind'});
      _require(supportedUiTheme(prefs['uiTheme']));
    }
    if (prefs.containsKey(wordsKey)) {
      final raw = prefs[wordsKey];
      _require(raw is List && raw.isNotEmpty);
      for (final item in raw) {
        _strict(item, {
          'word',
          'reading',
          if (item is Map && item.containsKey('mistakes')) 'mistakes',
        });
      }
      // Nothing may be dropped or changed silently while restoring.
      _require(
        canonicalJson(storedWords(readWords(raw))) == canonicalJson(raw),
      );
    }
    return BackupData._(entries, prefs);
  }
}

class RestorePlan {
  RestorePlan(this.base, this.source) {
    final ownIds = {for (final e in base.entries.values) e.id: e.date};
    for (final incoming in source.entries.values) {
      final date = incoming.date;
      final local = base.entries[date];
      if (ownIds.containsKey(incoming.id) && ownIds[incoming.id] != date) {
        conflicts.add(date);
      } else if (local == null) {
        additions[date] = incoming;
      } else if (canonicalJson(incoming.fields) ==
          canonicalJson(_only(local.fields, entryKeys))) {
        duplicates++;
      } else {
        conflicts.add(date);
      }
    }
  }
  final DiaryState base;
  final BackupData source;
  final additions = <String, DiaryEntry>{};
  final conflicts = <String>{};
  int duplicates = 0;

  /// Set after the preview says that differing days keep this device's diary.
  bool keepCurrent = false;
  DiaryState apply(DiaryState current, {required bool preferences}) {
    if (current.revision != base.revision) {
      throw StateError('Changed since preview');
    }
    if (conflicts.isNotEmpty && !keepCurrent) {
      throw StateError('Conflicting dates');
    }
    if (!preferences && additions.isEmpty) return current;
    return current.copy(
      entries: {...current.entries, ...additions},
      settings: preferences
          ? DiarySettings({
              ...current.settings.fields,
              ...source.preferences,
              // Words on this device stay and win over the same reading.
              if (source.preferences[wordsKey] != null)
                wordsKey: storedWords(
                  mergeWords(
                    registeredWords(current.settings),
                    readWords(source.preferences[wordsKey]),
                  ),
                ),
            })
          : null,
    );
  }
}
