import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../domain/models.dart';
import 'migration.dart';
import 'backup_data.dart';

typedef BeforePublish = Future<void> Function();

/// Single envelope contains data, settings and migration receipt together.
/// Write+flush a new generation, verify it, then rename within one directory.
/// Never fall back from a corrupt committed generation to an empty/new store.
class DiaryStore {
  DiaryStore(
    this.directory,
    this.legacy, {
    this.beforePublish,
    this.afterRename,
  });
  final Directory directory;
  final LegacyReader legacy;
  final BeforePublish? beforePublish;
  final BeforePublish? afterRename;
  static final Map<String, Future<void>> _queues = {};
  DiaryState? _state;
  bool settingsRecovered = false;
  bool firstLaunch = false;
  static const _pendingChoice = 'pendingInitialRestoreV1';
  bool get needsInitialChoice => state.extensions[_pendingChoice] == true;

  DiaryState _choiceMade(DiaryState value) =>
      value.extensions[_pendingChoice] == true
      ? value.copy(extensions: {...value.extensions}..remove(_pendingChoice))
      : value;

  Future<void> startFresh() async {
    await _change(_choiceMade);
    firstLaunch = false;
  }

  // Fixed diagnostic codes only. Never display exception text or diary keys.
  String openStage = 'D10';

  DiaryState get state => _state ?? (throw StateError('Store not opened'));

  Future<T> _exclusive<T>(
    Future<T> Function() action, {
    bool initializing = false,
  }) {
    final key = directory.absolute.path;
    final result = (_queues[key] ?? Future<void>.value()).then((_) async {
      if (!await directory.exists()) {
        if (!initializing) throw StateError('Missing store');
        return await action();
      }
      if (await FileSystemEntity.type(directory.path, followLinks: false) !=
          FileSystemEntityType.directory) {
        throw const FormatException('Unexpected store directory');
      }
      final lock = await File('${directory.path}/store.lock')
          .open(mode: FileMode.append);
      try {
        await lock.lock(FileLock.blockingExclusive);
        return await action();
      } finally {
        await lock.unlock();
        await lock.close();
      }
    });
    _queues[key] = result.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return result;
  }

  Future<DiaryState?> _latest() async {
    final files = await directory
        .list(followLinks: false)
        .where((e) => RegExp(r'/state-\d{12}\.json$').hasMatch(e.path))
        .toList();
    files.sort((a, b) => a.path.compareTo(b.path));
    if (files.isEmpty) {
      await for (final item in directory.list(followLinks: false)) {
        final name = item.uri.pathSegments.last;
        if (item is! File ||
            (name != 'store.lock' &&
                !RegExp(r'^\.pending-\d+-\d+\.json$').hasMatch(name))) {
          throw const FormatException('Unrecognized store contents');
        }
      }
      return null;
    }
    final file = files.last;
    if (file is! File) {
      throw const FormatException('Unexpected store file type');
    }
    final parsed = await _read(file, recover: true);
    final expected = int.parse(file.uri.pathSegments.last.substring(6, 18));
    if (parsed.revision != expected) {
      throw const FormatException('Store revision mismatch');
    }
    return parsed;
  }

  Future<DiaryState> _read(File file, {bool recover = false}) async {
    final envelope = jsonMap(jsonDecode(await file.readAsString()));
    final payload = envelope['payload'];
    if (payload is! String ||
        envelope['sha256'] != sha256.convert(utf8.encode(payload)).toString()) {
      throw const FormatException('Store checksum mismatch');
    }
    final fields = jsonMap(jsonDecode(payload));
    // The diary digest covers the expected settings digest as well. A
    // settings-only failure cannot authorize substitution of another diary.
    try {
      if (fields['settings'] is String && envelope['format'] == 2) {
        final raw = envelope['settings'];
        if (raw is! String || _digest(raw) != fields['settings']) {
          throw const FormatException('Damaged settings');
        }
        fields['settings'] = jsonDecode(raw);
      }
      DiarySettings(jsonMap(fields['settings']));
    } on FormatException {
      if (!recover) rethrow;
      fields['settings'] = <String, dynamic>{};
      settingsRecovered = true;
    }
    return DiaryState.fromJson(fields);
  }

  static String _digest(String value) =>
      sha256.convert(utf8.encode(value)).toString();

  Future<DiaryState> _publish(
    DiaryState state,
    int revision, {
    DiaryState? previous,
  }) async {
    final next = trackBackup(
      (state.entries.isNotEmpty || state.drafts.isNotEmpty
              ? _choiceMade(state)
              : state)
          .copy(revision: revision),
      previous: previous,
    );
    final expected = canonicalJson(next.toJson());
    final settings = canonicalJson(next.settings.stored);
    final payload = canonicalJson({
      ...next.toJson(),
      'settings': _digest(settings),
    });
    final file = File(
      '${directory.path}/state-${revision.toString().padLeft(12, '0')}.json',
    );
    if (await FileSystemEntity.type(file.path, followLinks: false) !=
        FileSystemEntityType.notFound) {
      throw StateError('Generation already exists');
    }
    final pending = File(
      '${directory.path}/.pending-$pid-${DateTime.now().microsecondsSinceEpoch}.json',
    );
    await pending.writeAsString(
      jsonEncode({
        'format': 2,
        'settings': settings,
        'sha256': _digest(payload),
        'payload': payload,
      }),
      flush: true,
    );
    final verified = await _read(pending);
    if (canonicalJson(verified.toJson()) != expected) {
      throw const FormatException('Store readback mismatch');
    }
    await beforePublish?.call();
    await pending.rename(file.path);
    await afterRename?.call();
    final saved = await _read(file);
    if (canonicalJson(saved.toJson()) != expected) {
      throw const FormatException('Published readback mismatch');
    }
    _state = saved;
    // Keep the migration evidence generation and two most recent generations.
    // Only validated files authored by this store are eligible for pruning.
    try {
      await for (final old in directory.list(followLinks: false)) {
        final match = RegExp(r'/state-(\d{12})\.json$').firstMatch(old.path);
        if (old is! File || match == null) continue;
        final number = int.parse(match[1]!);
        final fence = next.extensions['preserveThrough'];
        if (number <= 1 ||
            number >= revision - 1 ||
            (fence is int && number <= fence)) {
          continue;
        }
        if ((await _read(old)).revision == number) await old.delete();
      }
    } catch (_) {
      /* Cleanup failure cannot turn a committed save into failure. */
    }
    return saved;
  }

  Future<DiaryState> open() => _exclusive(() async {
    openStage = 'D10';
    if (!await directory.exists()) {
      final parent = directory.parent;
      await parent.create(recursive: true);
      final stage = await parent.createTemp('.oshaberi-init-');
      final staged = DiaryStore(stage, legacy, beforePublish: beforePublish);
      var published = false;
      try {
        late final DiaryState initial;
        try {
          initial = await staged.open();
        } catch (_) {
          openStage = staged.openStage;
          rethrow;
        }
        openStage = 'D14';
        if (await FileSystemEntity.type(directory.path, followLinks: false) !=
            FileSystemEntityType.notFound) {
          throw StateError('Store appeared during initialization');
        }
        await stage.rename(directory.path);
        published = true;
        await afterRename?.call();
        final committed = await _latest();
        if (committed == null ||
            canonicalJson(committed.toJson()) !=
                canonicalJson(initial.toJson())) {
          throw const FormatException('Initialization readback mismatch');
        }
        settingsRecovered = staged.settingsRecovered;
        firstLaunch = committed.extensions[_pendingChoice] == true;
        return _state = committed;
      } finally {
        if (!published && await stage.exists()) {
          await stage.delete(recursive: true);
        }
      }
    }
    openStage = 'D11';
    final current = await _latest();
    if (current != null) {
      firstLaunch = current.extensions[_pendingChoice] == true;
      if (current.sourceSchema < DiaryState.schema) {
        openStage = 'D14';
        return _publish(current, current.revision + 1);
      }
      return _state = current;
    }
    openStage = 'D12';
    final first = await legacy.read();
    final second = await legacy.read();
    if (canonicalJson(first) != canonicalJson(second)) {
      throw StateError('Old store changed during migration');
    }
    openStage = 'D13';
    final migrated = LegacyMigration.convert(
      first,
      onInvalidSettings: () {
        settingsRecovered = true;
      },
    );
    openStage = 'D14';
    final initial = migrated.entries.isEmpty && migrated.drafts.isEmpty
        ? migrated.copy(
            extensions: {...migrated.extensions, _pendingChoice: true},
          )
        : migrated;
    final saved = await _publish(initial, 1);
    firstLaunch = saved.extensions[_pendingChoice] == true;
    return saved;
  }, initializing: true);

  Future<DiaryState> _change(DiaryState Function(DiaryState) update) =>
      _exclusive(() async {
        final current = await _latest();
        if (current == null) {
          throw StateError('Store must be opened before writing');
        }
        final updated = update(current);
        if (identical(updated, current)) {
          _state = current;
          return current;
        }
        return _publish(updated, current.revision + 1, previous: current);
      });

  Future<DiaryState> restoreBackup(
    RestorePlan plan, {
    required bool preferences,
  }) => _change(
    (current) => _choiceMade(plan.apply(current, preferences: preferences)),
  );

  // Only a damaged latest envelope may enter recovery. Never substitute an
  // earlier generation or prune any file from before the explicit recovery.
  Future<({int revision, String hash})> damagedGeneration() =>
      _exclusive(_damaged);
  Future<({int revision, String hash})> _damaged() async {
    final files = await directory
        .list(followLinks: false)
        .where((e) => RegExp(r'/state-\d{12}\.json$').hasMatch(e.path))
        .toList();
    files.sort((a, b) => a.path.compareTo(b.path));
    if (files.isEmpty || files.last is! File) throw StateError('No generation');
    final file = files.last as File;
    final revision = int.parse(file.uri.pathSegments.last.substring(6, 18));
    final hash = (await sha256.bind(file.openRead()).first).toString();
    try {
      final current = await _read(file, recover: true);
      if (current.revision == revision) throw StateError('Healthy generation');
    } on FormatException catch (error) {
      if (error.message == 'Unknown storage schema') rethrow;
      // The caller must authenticate and explicitly accept the preview.
    }
    return (revision: revision, hash: hash);
  }

  Future<DiaryState> recoverDamaged(
    ({int revision, String hash}) expected,
    RestorePlan plan, {
    required bool preferences,
  }) => _exclusive(() async {
    if (await _damaged() != expected ||
        expected.revision >= 999999999999 ||
        plan.base.revision != 0 ||
        (plan.additions.isEmpty && plan.newDrafts.isEmpty)) {
      throw StateError('Recovery source changed or empty');
    }
    final base = DiaryState(extensions: {'preserveThrough': expected.revision});
    return _publish(
      plan.apply(base, preferences: preferences),
      expected.revision + 1,
    );
  });

  Future<DiaryState> protectionChanging() => _change((s) {
    final meta = localBackup(s);
    if (meta['last'] == null && meta['folder'] == null) return s;
    return s.copy(
      settings: DiarySettings({
        ...s.settings.fields,
        backupKey: {
          ...meta,
          'policyPending': true,
          if (meta['folder'] != null) 'autoPolicyPending': true,
        },
      }),
    );
  });

  Future<DiaryState> beginBackup(int revision, String request, String folder) =>
      _change((s) {
        final meta = localBackup(s);
        final pending = backupTransactions(s);
        if (s.revision != revision ||
            pending.any((t) => t['folder'] == folder)) {
          throw StateError('Backup changed');
        }
        return s.copy(
          settings: DiarySettings({
            ...s.settings.fields,
            backupKey: {
              ...meta,
              if (pending.isNotEmpty) 'deferred': pending,
              'transaction': {
                'request': request,
                'folder': folder,
                'committed': false,
              },
            },
          }),
        );
      });

  Future<DiaryState> finishBackup(String request) => _change((s) {
    final meta = localBackup(s);
    final pending = backupTransactions(s);
    if (!pending.any((t) => t['request'] == request)) return s;
    pending.removeWhere((t) => t['request'] == request);
    meta.remove('deferred');
    meta.remove('transaction');
    if (pending.isNotEmpty) meta['transaction'] = pending.removeLast();
    if (pending.isNotEmpty) meta['deferred'] = pending;
    return s.copy(
      settings: DiarySettings({...s.settings.fields, backupKey: meta}),
    );
  });

  Future<DiaryState> rereadBackup() => _exclusive(() async {
    final current = await _latest();
    if (current == null ||
        settingsRecovered && localBackup(current)['transaction'] == null) {
      throw StateError('Cannot establish commit');
    }
    return _state = current;
  });

  Future<DiaryState> recordBackup(
    int revision,
    String digest,
    DateTime when, {
    String? folder,
    String? request,
  }) => _change((current) {
    if ((request != null &&
            localBackup(current)['transaction']?['request'] != request) ||
        current.revision != revision ||
        fingerprint(backupBytes(current)) != digest) {
      throw StateError('Changed during backup');
    }
    final local = localBackup(current);
    return current.copy(
      settings: DiarySettings({
        ...current.settings.fields,
        backupKey: {
          ...local,
          if (request != null)
            'transaction': {
              ...jsonMap(local['transaction']),
              'committed': true,
            },
          'policyPending': false,
          'last': when.toUtc().toIso8601String(),
          'pendingDates': <String>[],
          if (folder != null) ...{
            'folder': folder,
            'saved': digest,
            'autoSelection': current.settings.stored['selectedCharacterId'],
            'autoPolicyPending': false,
            'autoLast': when.toUtc().toIso8601String(),
          },
        },
      }),
    );
  });

  Future<DiaryState> disableBackup() => _change((s) {
    final meta = localBackup(s)
      ..remove('folder')
      ..remove('current')
      ..remove('autoSelection')
      ..remove('autoCurrent')
      ..remove('saved');
    return s.copy(
      settings: DiarySettings({...s.settings.fields, backupKey: meta}),
    );
  });

  Future<DiaryState> save(
    DiaryEntry entry, {
    String? expectedUpdatedAt,
    DiarySettings Function(DiarySettings)? recordUsage,
  }) => _change((current) {
    final old = current.entries[entry.date];
    if (old?.updatedAt != expectedUpdatedAt) {
      // A prior attempt may have committed before its readback failed.
      // Only the byte-equivalent request is an idempotent acknowledgement.
      if (old != null &&
          canonicalJson(old.fields) == canonicalJson(entry.fields)) {
        // A later draft belongs to a different editing session.
        return current;
      }
      throw StateError('Diary changed; reload before saving');
    }
    if (old != null &&
        (entry.id != old.id || entry.createdAt != old.createdAt)) {
      throw StateError('Diary identity changed');
    }
    return current.copy(
      settings: recordBackupChange(
        current,
        recordUsage?.call(current.settings) ?? current.settings,
        entry.date,
      ),
      entries: {...current.entries, entry.date: entry},
      drafts: {...current.drafts}..remove(entry.date),
    );
  });
  static bool modifiedDraft(DiaryEntry entry, Map<String, dynamic>? draft) {
    if (draft == null) return false;
    final pending = draft['pendingInput'];
    return draft['baseUpdatedAt'] != entry.updatedAt ||
        draft['content'] != entry.content ||
        draft['score']?.toString() != entry.score.toString() ||
        pending != null &&
            (pending is! Map || pending['text'] != entry.content);
  }

  Future<DiaryState> delete(
    String date,
    String expectedUpdatedAt, {
    Map<String, dynamic>? expectedDraft,
  }) => _change((current) {
    final entry = current.entries[date];
    final draft = current.drafts[date];
    if (entry == null ||
        entry.updatedAt != expectedUpdatedAt ||
        canonicalJson(draft) !=
            canonicalJson(
              expectedDraft == null ? null : diaryData(expectedDraft),
            )) {
      throw StateError('Diary or draft changed before deletion');
    }
    final drafts = {...current.drafts}..remove(date);
    if (draft != null && modifiedDraft(entry, draft)) {
      drafts[date] = {...draft, 'baseUpdatedAt': null};
    }
    return current.copy(
      settings: recordBackupChange(
        current,
        current.settings,
        date,
        deleted: true,
      ),
      entries: {...current.entries}..remove(date),
      drafts: drafts,
    );
  });

  Future<DiaryState> resolveOrphan(
    String date,
    Map<String, dynamic> expected, {
    required bool recover,
  }) => _change((current) {
    if (current.entries.containsKey(date) ||
        expected['baseUpdatedAt'] == null ||
        canonicalJson(current.drafts[date]) !=
            canonicalJson(diaryData(expected))) {
      throw StateError('Diary or draft changed during recovery');
    }
    final drafts = {...current.drafts}..remove(date);
    if (recover) drafts[date] = {...expected, 'baseUpdatedAt': null};
    return current.copy(drafts: drafts);
  });

  Future<DiaryState> updateSettings(
    Map<String, dynamic> Function(DiarySettings) change,
  ) => _change((current) {
    final settings = DiarySettings({
      ...current.settings.stored,
      ...change(current.settings),
    });
    return current.copy(settings: settings);
  });
  Future<DiaryState> saveDraft(Map<String, dynamic> draft) => _change((
    current,
  ) {
    // Compare inside the lock, after reading the latest verified generation.
    final prior = current.drafts[draft['targetDate']];
    final entry = current.entries[draft['targetDate']];
    // Leaving an untouched edit is not a new draft.
    if (prior == null && entry != null && !modifiedDraft(entry, draft)) {
      return current;
    }
    if (prior != null &&
        canonicalJson(prior) == canonicalJson(diaryData(draft))) {
      return current;
    }
    return current.copy(draft: draft);
  });
  Future<DiaryState> clearDraft() =>
      _change((current) => current.copy(clearDraft: true));
  Future<DiaryState> markInterstitial(String date) =>
      _change((current) => current.copy(lastInterstitialDate: date));
}
