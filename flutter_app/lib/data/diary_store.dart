import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

import '../domain/models.dart';
import 'migration.dart';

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
  DiaryState get state => _state ?? (throw StateError('Store not opened'));

  Future<T> _exclusive<T>(Future<T> Function() action) {
    final key = directory.absolute.path;
    final result = (_queues[key] ?? Future<void>.value()).then((_) async {
      await directory.create(recursive: true);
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
    if (files.isEmpty) return null;
    final file = files.last;
    if (file is! File) {
      throw const FormatException('Unexpected store file type');
    }
    final parsed = await _read(file);
    final expected = int.parse(file.uri.pathSegments.last.substring(6, 18));
    if (parsed.revision != expected) {
      throw const FormatException('Store revision mismatch');
    }
    return parsed;
  }

  Future<DiaryState> _read(File file) async {
    final envelope = jsonMap(jsonDecode(await file.readAsString()));
    final payload = envelope['payload'];
    if (payload is! String ||
        envelope['sha256'] != sha256.convert(utf8.encode(payload)).toString()) {
      throw const FormatException('Store checksum mismatch');
    }
    return DiaryState.fromJson(jsonMap(jsonDecode(payload)));
  }

  Future<DiaryState> _publish(DiaryState state, int revision) async {
    final next = state.copy(revision: revision);
    final payload = canonicalJson(next.toJson());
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
        'sha256': sha256.convert(utf8.encode(payload)).toString(),
        'payload': payload,
      }),
      flush: true,
    );
    final verified = await _read(pending);
    if (canonicalJson(verified.toJson()) != payload) {
      throw const FormatException('Store readback mismatch');
    }
    await beforePublish?.call();
    await pending.rename(file.path);
    await afterRename?.call();
    final saved = await _read(file);
    if (canonicalJson(saved.toJson()) != payload) {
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
        if (number <= 1 || number >= revision - 1) continue;
        if ((await _read(old)).revision == number) await old.delete();
      }
    } catch (_) {
      /* Cleanup failure cannot turn a committed save into failure. */
    }
    return saved;
  }

  Future<DiaryState> open() => _exclusive(() async {
    final current = await _latest();
    if (current != null) {
      if (current.sourceSchema < DiaryState.schema) {
        return _publish(current, current.revision + 1);
      }
      return _state = current;
    }
    final first = await legacy.read();
    final second = await legacy.read();
    if (canonicalJson(first) != canonicalJson(second)) {
      throw StateError('Old store changed during migration');
    }
    final migrated = LegacyMigration.convert(first);
    return _publish(migrated, 1);
  });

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
        return _publish(updated, current.revision + 1);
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
      settings: recordUsage?.call(current.settings),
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
