import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oshaberi_nikki/data/backup_data.dart';
import 'package:oshaberi_nikki/data/diary_store.dart';
import 'package:oshaberi_nikki/domain/models.dart';

import 'fixtures.dart';

void main() {
  late Directory directory;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('oshaberi-owned-test-');
  });
  tearDown(() async {
    await directory.delete(recursive: true);
  });
  test('interrupted initial choice survives until explicit start', () async {
    DiaryStore reopen() => DiaryStore(directory, FakeLegacy({}));
    final initial = reopen();
    await initial.open();
    expect(initial.needsInitialChoice, isTrue);
    final resumed = reopen();
    await resumed.open();
    expect(resumed.firstLaunch, isTrue);
    await resumed.startFresh();
    final next = reopen();
    await next.open();
    expect(next.firstLaunch, isFalse);
    expect(next.needsInitialChoice, isFalse);
  });

  test('settings-only restore completes initial choice atomically', () async {
    final store = DiaryStore(directory, FakeLegacy({}));
    final base = await store.open();
    final data = BackupData.decode(backupBytes(base));
    await store.restoreBackup(RestorePlan(base, data), preferences: true);
    final next = DiaryStore(directory, FakeLegacy({}));
    await next.open();
    expect(next.firstLaunch, isFalse);
  });

  test('unchanged edit leaves automatic backup clean', () async {
    final store = DiaryStore(directory, FakeLegacy({}));
    await store.open();
    final entry = diary();
    final base = await store.save(entry);
    final clean = await store.recordBackup(
      base.revision,
      fingerprint(backupBytes(base)),
      DateTime.now(),
      folder: 'test',
    );
    final draft = {
      'targetDate': entry.date,
      'score': entry.score.toString(),
      'content': entry.content,
      'baseUpdatedAt': entry.updatedAt,
      'phase': 'score',
    };
    final same = await store.saveDraft(draft);
    expect(same.revision, clean.revision);
    expect(same.drafts, isEmpty);
    expect(backupDue(same), isFalse);
    final edited = await store.saveDraft({
      ...draft,
      'pendingInput': {'text': '変更'},
    });
    expect(backupDue(edited), isFalse);
    expect(edited.drafts, contains(entry.date));
  });

  test('only a changed draft publishes a new generation', () async {
    final store = DiaryStore(directory, FakeLegacy(oldFixture()));
    await store.open();
    final draft = {'targetDate': '2026-12-19', 'content': '本文', 'score': '50'};
    final saved = await store.saveDraft(draft);
    expect((await store.saveDraft({...draft})).revision, saved.revision);
    final changed = await store.saveDraft({
      ...draft,
      'pendingInput': {'text': '新しい本文'},
    });
    expect(changed.revision, saved.revision + 1);
  });
  test('usage is atomic with entry, local to save day and independent per character', () async {
    final legacy = FakeLegacy(oldFixture());
    final store = DiaryStore(directory, legacy);
    final original = await store.open();
    expect(original.settings.usageDays('serina'), 0);
    final evening = DateTime(2026, 12, 20, 23, 59);
    final tomorrow = DateTime(2026, 12, 21);
    final old = original.entries.values.single;
    final edited = DiaryEntry({
      ...old.fields,
      'content': '',
      'updatedAt': evening.toUtc().toIso8601String(),
    });
    DiarySettings credit(DiarySettings s) =>
        s.recordUsage('serina', evening.toUtc());
    await store.saveDraft({
      'targetDate': old.date,
      'score': '55',
      'content': 'draft',
    });
    final failed = DiaryStore(
      directory,
      legacy,
      beforePublish: () async => throw StateError('disk full'),
    );
    await expectLater(
      failed.save(
        edited,
        expectedUpdatedAt: old.updatedAt,
        recordUsage: credit,
      ),
      throwsStateError,
    );
    final unchanged = await store.open();
    expect(unchanged.settings.usageDays('serina'), 0);
    expect(unchanged.entries[old.date]!.content, old.content);
    expect(unchanged.drafts[old.date], isNot(contains('characterUsageV1')));
    final lost = DiaryStore(
      directory,
      legacy,
      afterRename: () async => throw StateError('lost ack'),
    );
    await expectLater(
      lost.save(edited, expectedUpdatedAt: old.updatedAt, recordUsage: credit),
      throwsStateError,
    );
    final reopened = DiaryStore(directory, legacy);
    final saved = await reopened.open();
    expect(saved.revision, unchanged.revision + 1);
    expect(saved.settings.usageDays('serina'), 1);
    expect(
      saved.settings.fields['characterUsageV1']['serina']['lastDay'],
      '2026-12-20',
    );
    expect(saved.entries[old.date]!.content, '');
    expect(
      saved.entries[old.date]!.fields.keys,
      isNot(contains('characterId')),
    );
    expect(saved.drafts.containsKey(old.date), false);
    final retry = await reopened.save(
      edited,
      expectedUpdatedAt: old.updatedAt,
      recordUsage: (_) => throw StateError('already published'),
    );
    expect(retry.revision, saved.revision);
    await reopened.save(diary('2026-11-01'), recordUsage: credit);
    expect(reopened.state.settings.usageDays('serina'), 1);
    await reopened.save(
      diary('2026-11-02'),
      recordUsage: (s) => s.recordUsage('miria', evening),
    );
    expect(reopened.state.settings.usageDays('miria'), 1);
    await reopened.save(
      diary('2026-11-03'),
      recordUsage: (s) => s.recordUsage('serina', tomorrow),
    );
    final result = await DiaryStore(directory, legacy).open();
    expect(result.settings.usageDays('serina'), 2);
    expect(result.settings.usageDays('miria'), 1);
    expect(result.settings.unlocked, original.settings.unlocked);
    expect(result.settings.fields['futureSetting'], '保持');
    expect(result.legacyRaw, original.legacyRaw);
    expect(
      result.settings.recordUsage('serina', evening).usageDays('serina'),
      2,
    );
  });

  for (final schema in [1, 2]) {
    test(
      'schema $schema removes diary presentation only, atomically and once',
      () async {
        const date = '2026-12-16';
        final raw = oldFixture();
        final legacy = FakeLegacy(raw)..fail = true;
        final draft = {
          'targetDate': date,
          'content': '下書き',
          'score': '０点',
          'characterId': 'kaito',
          'characterComment': '旧セリフ',
          'reactionScore': 0,
          'pendingInput': {'text': '未確定'},
          'future': {'id': 42},
        };
        final prior = {
          'schema': schema,
          'revision': 1,
          'entries': {date: entryFields()},
          'settings': jsonDecode(raw['app_settings']!),
          'legacyRaw': raw,
          'migration': {'sourceSha256': 'unchanged'},
          'futureState': 123,
          if (schema == 1) 'draft': draft else 'drafts': {date: draft},
        };
        final payload = jsonEncode(prior);
        final first = File('${directory.path}/state-000000000001.json');
        final bytes = jsonEncode({
          'payload': payload,
          'sha256': sha256.convert(utf8.encode(payload)).toString(),
        });
        await first.writeAsString(bytes);
        final broken = DiaryStore(
          directory,
          legacy,
          beforePublish: () async => throw StateError('interrupt'),
        );
        await expectLater(broken.open(), throwsStateError);
        expect(await first.readAsString(), bytes);
        final store = DiaryStore(directory, legacy);
        final next = await store.open();
        expect(next.revision, 2);
        expect(
          next.entries[date]!.fields,
          entryFields()
            ..remove('characterId')
            ..remove('characterComment'),
        );
        expect(
          next.draft,
          {...draft}
            ..remove('characterId')
            ..remove('characterComment')
            ..remove('reactionScore'),
        );
        expect(next.settings.selected, 'serina');
        expect(next.settings.unlocked, contains('future-character'));
        expect(next.toJson()['futureState'], 123);
        expect(next.migration!['sourceSha256'], 'unchanged');
        final latest = await File('${directory.path}/state-000000000002.json')
            .readAsString();
        for (final key in [
          'characterId',
          'characterComment',
          'reactionScore',
          '旧セリフ',
          '保存されていたコメント',
        ]) {
          expect(latest, isNot(contains(key)));
        }
        expect((await store.open()).revision, 2);
        await store.saveDraft(draft);
        expect(store.state.draft, next.draft);
        expect(await first.readAsString(), bytes);
        expect(legacy.reads, 0);
      },
    );
  }
  test(
    'migration commits once; reopened edited data wins over old source',
    () async {
      final legacy = FakeLegacy(oldFixture());
      final store = DiaryStore(directory, legacy);
      await store.open();
      final old = store.state.entries['2026-12-16']!;
      final edited = DiaryEntry({
        ...old.fields,
        'content': 'Flutterで追記',
        'updatedAt': '2026-12-17T01:00:00Z',
      });
      await store.save(edited, expectedUpdatedAt: old.updatedAt);
      legacy.fail = true;
      final reopened = DiaryStore(directory, legacy);
      await reopened.open();
      expect(reopened.state.entries[old.date]!.content, 'Flutterで追記');
      expect(legacy.reads, 2);
      expect(
        reopened.state.legacyRaw['unrelated_future_key'],
        'raw value preserved',
      );
      expect(
        reopened.state.legacyRaw['diary_2026-12-16'],
        isNot(contains('characterComment')),
      );
    },
  );
  test('interruption before publication has no success receipt; retry reads source', () async {
    final legacy = FakeLegacy(oldFixture());
    final failed = DiaryStore(
      directory,
      legacy,
      beforePublish: () async => throw const FileSystemException('Disk full'),
    );
    await expectLater(failed.open(), throwsA(isA<FileSystemException>()));
    expect(
      await directory
          .list()
          .where((e) => e.uri.pathSegments.last.startsWith('state-'))
          .length,
      0,
    );
    final retry = DiaryStore(directory, legacy);
    await retry.open();
    expect(retry.state.entries.length, 1);
    expect(retry.state.revision, 1);
    expect(legacy.values, oldFixture());
  });
  test(
    'failed save preserves previous generation and a later operation recovers',
    () async {
      final legacy = FakeLegacy({});
      final first = DiaryStore(directory, legacy);
      await first.open();
      final broken = DiaryStore(
        directory,
        legacy,
        beforePublish: () async => throw StateError('Write interrupted'),
      );
      await broken.open();
      await expectLater(broken.save(diary()), throwsStateError);
      final retry = DiaryStore(directory, legacy);
      await retry.open();
      expect(retry.state.entries, isEmpty);
      await retry.save(diary());
      expect(retry.state.entries.length, 1);
    },
  );
  test('concurrent settings changes merge newest disk state', () async {
    final first = DiaryStore(directory, FakeLegacy({}));
    await first.open();
    final second = DiaryStore(directory, FakeLegacy({}));
    await second.open();
    await Future.wait([
      first.updateSettings(
        (s) => {
          'unlockedCharacterIds': {...s.unlocked, 'serina'}.toList(),
        },
      ),
      second.updateSettings((_) => {'scoreInputMethod': 'manual'}),
    ]);
    await first.open();
    expect(first.state.settings.unlocked, contains('serina'));
    expect(first.state.settings.scoreInput, 'manual');
  });
  test('stale edit and deletion cannot overwrite a newer diary', () async {
    final store = DiaryStore(directory, FakeLegacy(oldFixture()));
    await store.open();
    final old = store.state.entries.values.single;
    await store.save(
      DiaryEntry({
        ...old.fields,
        'content': 'new',
        'updatedAt': '2026-12-17T01:00:00Z',
      }),
      expectedUpdatedAt: old.updatedAt,
    );
    await expectLater(
      store.save(old, expectedUpdatedAt: old.updatedAt),
      throwsStateError,
    );
    await expectLater(store.delete(old.date, old.updatedAt), throwsStateError);
    expect(store.state.entries[old.date]!.content, 'new');
  });
  test(
    'corrupt latest generation blocks instead of silently restoring old data',
    () async {
      final store = DiaryStore(directory, FakeLegacy(oldFixture()));
      await store.open();
      await store.updateSettings((_) => {'scoreInputMethod': 'manual'});
      await File('${directory.path}/state-000000000002.json')
          .writeAsString('{broken');
      final reopened = DiaryStore(directory, FakeLegacy({}));
      await expectLater(reopened.open(), throwsFormatException);
      expect(
        await File('${directory.path}/state-000000000001.json').exists(),
        isTrue,
      );
    },
  );
  test('draft survives restart and is cleared atomically with successful diary save', () async {
    final store = DiaryStore(directory, FakeLegacy({}));
    await store.open();
    await store.saveDraft({'content': '途中の文章', 'targetDate': '2026-12-16'});
    final reopened = DiaryStore(directory, FakeLegacy({}));
    await reopened.open();
    expect(reopened.state.draft!['content'], '途中の文章');
    await reopened.save(diary());
    expect(reopened.state.draft, isNull);
    await reopened.open();
    expect(reopened.state.draft, isNull);
  });
  test(
    'generation pruning retains original migration receipt and last two',
    () async {
      final store = DiaryStore(directory, FakeLegacy(oldFixture()));
      await store.open();
      for (var i = 0; i < 6; i++) {
        await store.updateSettings((_) => {'futureValue': i});
      }
      final files = await directory
          .list()
          .where((e) => e.path.contains('/state-'))
          .toList();
      expect(files.length, 3);
      expect(
        await File('${directory.path}/state-000000000001.json').exists(),
        isTrue,
      );
      await store.open();
      expect(store.state.revision, 7);
      expect(store.state.settings.fields['futureValue'], 5);
    },
  );
  test('drafts on other dates survive editing and saving one date', () async {
    final store = DiaryStore(directory, FakeLegacy({}));
    await store.open();
    await store.saveDraft({'targetDate': '2026-12-15', 'content': '先の日の書きかけ'});
    await store.saveDraft({'targetDate': '2026-12-16', 'content': '別の日の書きかけ'});
    await store.open();
    expect(store.state.drafts.length, 2);
    await store.save(diary());
    await store.open();
    expect(store.state.drafts.keys, ['2026-12-15']);
    expect(store.state.draft!['content'], '先の日の書きかけ');
  });

  for (final changed in [false, true]) {
    test(
      'delete and re-enter a date preserving edited draft=$changed',
      () async {
        final store = DiaryStore(directory, FakeLegacy(oldFixture()));
        await store.open();
        final old = store.state.entries.values.single;
        final draft = {
          'targetDate': old.date,
          'baseUpdatedAt': old.updatedAt,
          'score': old.score.toString(),
          'content': old.content,
          'characterId': 'miria',
          if (changed) 'pendingInput': {'text': '未確定の変更'},
        };
        await store.saveDraft(draft);
        if (changed) {
          await expectLater(
            store.delete(old.date, old.updatedAt),
            throwsStateError,
          );
          await store.delete(old.date, old.updatedAt, expectedDraft: draft);
        } else {
          expect(store.state.drafts.containsKey(old.date), isFalse);
          await store.delete(old.date, old.updatedAt);
        }
        await store.open();
        expect(store.state.drafts.containsKey(old.date), changed);
        if (changed) {
          expect(store.state.drafts[old.date]!['baseUpdatedAt'], isNull);
          expect(
            store.state.drafts[old.date]!['pendingInput'],
            draft['pendingInput'],
          );
        }
        await store.save(
          DiaryEntry({...old.fields, 'id': 'replacement', 'content': '新規'}),
        );
        expect(store.state.entries[old.date]!.content, '新規');
      },
    );
  }
  test('orphan recovery and discard reject concurrent replacement', () async {
    final store = DiaryStore(directory, FakeLegacy({}));
    await store.open();
    final old = diary();
    final draft = {
      'targetDate': old.date,
      'baseUpdatedAt': old.updatedAt,
      'content': '変更中',
    };
    await store.saveDraft(draft);
    await expectLater(
      store.resolveOrphan(old.date, {...draft, 'content': '別'}, recover: false),
      throwsStateError,
    );
    await store.resolveOrphan(old.date, draft, recover: true);
    expect(store.state.draft!['content'], '変更中');
    expect(store.state.draft!['baseUpdatedAt'], isNull);
    await store.saveDraft(draft);
    await store.resolveOrphan(old.date, draft, recover: false);
    expect(store.state.drafts, isEmpty);
  });
  test('post-rename acknowledgement never clears a newer draft', () async {
    final store = DiaryStore(directory, FakeLegacy({}));
    await store.open();
    final entry = diary();
    await store.save(entry);
    await store.saveDraft({'targetDate': entry.date, 'content': '次の編集'});
    final revision = store.state.revision;
    await store.save(entry);
    expect(store.state.revision, revision);
    expect(store.state.draft!['content'], '次の編集');
  });
  test('a committed request retries without a second revision after post-rename failure', () async {
    final initial = DiaryStore(directory, FakeLegacy(oldFixture()));
    await initial.open();
    final old = initial.state.entries.values.single;
    final edited = DiaryEntry({
      ...old.fields,
      'content': '切替直後の保存',
      'updatedAt': '2026-12-17T02:00:00Z',
    });
    final interrupted = DiaryStore(
      directory,
      FakeLegacy({}),
      afterRename: () async =>
          throw const FileSystemException('Readback unavailable'),
    );
    await interrupted.open();
    await expectLater(
      interrupted.save(edited, expectedUpdatedAt: old.updatedAt),
      throwsA(isA<FileSystemException>()),
    );
    expect(interrupted.state.entries.values.single.content, old.content);
    final committed = await interrupted.save(
      edited,
      expectedUpdatedAt: old.updatedAt,
    );
    expect(committed.revision, 2);
    expect(committed.entries.values.single.fields, edited.fields);
    final reopened = DiaryStore(directory, FakeLegacy({}));
    await reopened.open();
    expect(reopened.state.revision, 2);
    expect(reopened.state.entries.length, 1);
    await expectLater(
      reopened.save(
        DiaryEntry({...edited.fields, 'content': '別の古い要求'}),
        expectedUpdatedAt: old.updatedAt,
      ),
      throwsStateError,
    );
  });
}
