import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oshaberi_nikki/data/diary_store.dart';

import 'fixtures.dart';

class ChangingReader extends FakeLegacy {
  ChangingReader(super.values);

  @override
  Future<Map<String, String>> read() async {
    final result = await super.read();
    if (reads == 2) result['diary_all_ids'] = '[]';
    return result;
  }
}

void main() {
  late Directory root;
  late Directory target;
  setUp(() async {
    root = await Directory.systemTemp.createTemp('diary-migration-test-');
    target = Directory('${root.path}/store');
  });
  tearDown(() async => root.delete(recursive: true));

  test(
    'unstable snapshots never publish, retry reads twice and preserves text',
    () async {
      final reader = ChangingReader(oldFixture());
      final store = DiaryStore(target, reader);
      await expectLater(store.open(), throwsStateError);
      expect(store.openStage, 'D12');
      expect(await target.exists(), isFalse);
      final saved = await store.open();
      expect(reader.reads, 4);
      expect(saved.entries.values.single.content, entryFields()['content']);
      reader.fail = true;
      final reopened = await DiaryStore(target, reader).open();
      expect(reopened.toJson(), saved.toJson());
      expect(reader.reads, 4);
    },
  );

  test(
    'missing indexed record blocks both attempts without exposing keys',
    () async {
      final reader = FakeLegacy(oldFixture()..remove('diary_2026-12-16'));
      final store = DiaryStore(target, reader);
      for (var i = 0; i < 2; i++) {
        await expectLater(store.open(), throwsFormatException);
        expect(store.openStage, 'D13');
        expect(await target.exists(), isFalse);
      }
    },
  );

  test(
    'failed publish keeps legacy readable and no committed empty store',
    () async {
      final reader = FakeLegacy(oldFixture()..remove('diary_all_ids'));
      final store = DiaryStore(
        target,
        reader,
        beforePublish: () async => throw const FileSystemException('full'),
      );
      await expectLater(store.open(), throwsA(isA<FileSystemException>()));
      expect(store.openStage, 'D14');
      expect(await target.exists(), isFalse);
      final saved = await DiaryStore(target, reader).open();
      expect(saved.entries.values.single.score, 75);
      expect(saved.migration!['recoveredUnindexedCount'], 1);
    },
  );
}
