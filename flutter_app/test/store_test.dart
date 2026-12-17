import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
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
      expect(reopened.state.legacyRaw, oldFixture());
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
