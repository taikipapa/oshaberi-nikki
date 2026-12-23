import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import '../domain/models.dart';
import '../domain/ui_theme.dart';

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

Fields _draft(Fields d) {
  final clean = _only(d, draftKeys);
  if (d['pendingInput'] is Map) {
    clean['pendingInput'] = _only(jsonMap(d['pendingInput']), inputKeys);
  }
  return clean;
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
  'drafts': [
    for (final date in s.drafts.keys.toList()..sort()) _draft(s.drafts[date]!),
  ],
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
  return s.copy(
    settings: DiarySettings({
      ...s.settings.fields,
      backupKey: {
        ...local,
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
  return local['folder'] is String &&
      (local['autoPolicyPending'] == true ||
          (local['autoCurrent'] ?? local['current']) != local['saved']);
}

class BackupData {
  BackupData._(this.entries, this.drafts, this.preferences);
  final Map<String, DiaryEntry> entries;
  final Map<String, Fields> drafts;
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
    final drafts = <String, Fields>{};
    for (final raw in root['drafts']) {
      final d = _strict(raw, draftKeys);
      final date = d['targetDate'],
          score = d['score'],
          base = d['baseUpdatedAt'];
      _require(date is String && validDate(date) && !drafts.containsKey(date));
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
      drafts[date as String] = d;
    }
    final prefs = _strict(root['preferences'], preferenceKeys);
    DiarySettings(prefs);
    final minute = prefs['reminderMinute'];
    _require(minute == null || minute is int && minute >= 0 && minute < 1440);
    if (prefs['uiTheme'] != null) {
      _strict(prefs['uiTheme'], {'version', 'kind'});
      _require(supportedUiTheme(prefs['uiTheme']));
    }
    return BackupData._(entries, drafts, prefs);
  }
}

class RestorePlan {
  RestorePlan(this.base, this.source) {
    final ownIds = {for (final e in base.entries.values) e.id: e.date};
    for (final date in {...source.entries.keys, ...source.drafts.keys}) {
      final incoming = source.entries[date], local = base.entries[date];
      final draft = source.drafts[date], previous = base.drafts[date];
      if (incoming != null &&
          ownIds.containsKey(incoming.id) &&
          ownIds[incoming.id] != date) {
        conflicts.add(date);
        continue;
      }
      final sameEntry =
          incoming != null &&
          local != null &&
          canonicalJson(incoming.fields) ==
              canonicalJson(_only(local.fields, entryKeys));
      final sameDraft =
          draft != null &&
          previous != null &&
          canonicalJson(draft) == canonicalJson(_draft(previous));
      if ((incoming != null && local != null && !sameEntry) ||
          (draft != null && previous != null && !sameDraft) ||
          (incoming != null && local == null && previous != null) ||
          (draft != null && local != null && !sameEntry && !sameDraft)) {
        conflicts.add(date);
        continue;
      }
      if (sameEntry) duplicates++;
      if (sameDraft) duplicates++;
      if (incoming != null && local == null) additions[date] = incoming;
      if (draft != null && previous == null) newDrafts[date] = draft;
    }
  }
  final DiaryState base;
  final BackupData source;
  final additions = <String, DiaryEntry>{};
  final newDrafts = <String, Fields>{};
  final conflicts = <String>{};
  int duplicates = 0;
  DiaryState apply(DiaryState current, {required bool preferences}) {
    if (current.revision != base.revision) {
      throw StateError('Changed since preview');
    }
    if (conflicts.isNotEmpty) throw StateError('Conflicting dates');
    if (!preferences && additions.isEmpty && newDrafts.isEmpty) return current;
    return current.copy(
      entries: {...current.entries, ...additions},
      drafts: {...current.drafts, ...newDrafts},
      settings: preferences
          ? DiarySettings({...current.settings.fields, ...source.preferences})
          : null,
    );
  }
}
