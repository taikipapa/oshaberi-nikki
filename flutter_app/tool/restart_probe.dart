import 'dart:convert';
import 'dart:async';
import 'dart:io';

import 'package:oshaberi_nikki/data/diary_store.dart';
import 'package:oshaberi_nikki/data/migration.dart';
import 'package:oshaberi_nikki/domain/models.dart';

class ProbeLegacy implements LegacyReader {
  ProbeLegacy(this.allow);
  final bool allow;
  @override
  Future<Map<String, String>> read() async {
    if (!allow) throw StateError('Legacy must never be read after migration');
    return {
      'diary_all_ids': '["2026-12-16"]',
      'diary_2026-12-16': jsonEncode({
        'id': 'probe-original',
        'targetDate': '2026-12-16',
        'score': 73,
        'content': '再起動をまたぐ日記😊',
        'characterId': 'serina',
        'characterComment': '原文のコメント',
        'createdAt': '2026-12-16T10:00:00.000Z',
        'updatedAt': '2026-12-16T10:00:00.000Z',
      }),
      'app_settings': jsonEncode({
        'selectedCharacterId': 'serina',
        'unlockedCharacterIds': ['serina'],
      }),
    };
  }
}

Future<void> main(List<String> args) async {
  final mode = args.first;
  final seed = mode == 'seed';
  Future<void> checkpoint(String boundary) async {
    stdout.writeln(jsonEncode({'checkpoint': boundary, 'pid': pid}));
    await stdout.flush();
    Timer.periodic(const Duration(seconds: 1), (_) {});
    await Completer<void>().future;
  }

  final store = DiaryStore(
    Directory(args[1]),
    ProbeLegacy(seed),
    beforePublish: mode == 'interrupt'
        ? () => checkpoint('before-rename')
        : null,
    afterRename: mode == 'interruptPublished'
        ? () => checkpoint('after-rename')
        : null,
  );
  await store.open();
  if (mode == 'interrupt' ||
      mode == 'interruptPublished' ||
      mode == 'retry' ||
      mode == 'retryPublished') {
    final old = store.state.entries.values.single;
    await store.save(
      DiaryEntry({
        ...old.fields,
        'content': '中断後に一度だけ再試行',
        'updatedAt': '2026-12-18T02:00:00.000Z',
      }),
      expectedUpdatedAt: mode == 'retryPublished'
          ? '2026-12-17T01:00:00.000Z'
          : old.updatedAt,
    );
  } else if (mode == 'reopenRetry' || mode == 'reopenPublished') {
    if (store.state.entries.length != 1 ||
        store.state.entries.values.single.content != '中断後に一度だけ再試行' ||
        store.state.entries.values.single.id != 'probe-original') {
      throw StateError('Interrupted retry verification failed');
    }
  } else if (seed) {
    final old = store.state.entries.values.single;
    await store.save(
      DiaryEntry({
        ...old.fields,
        'content': 'Flutterで更新・再起動後も保持😊',
        'updatedAt': '2026-12-17T01:00:00.000Z',
      }),
      expectedUpdatedAt: old.updatedAt,
    );
    await store.saveDraft({'content': '再起動後の書きかけ', 'targetDate': '2026-12-17'});
  } else {
    final entry = store.state.entries.values.single;
    if (entry.id != 'probe-original' ||
        entry.createdAt != '2026-12-16T10:00:00.000Z' ||
        entry.content != 'Flutterで更新・再起動後も保持😊' ||
        store.state.settings.selected != 'serina' ||
        store.state.draft?['content'] != '再起動後の書きかけ') {
      throw StateError('Restart verification failed');
    }
  }
  stdout.writeln(
    jsonEncode({
      'mode': args.first,
      'pid': pid,
      'revision': store.state.revision,
      'entries': store.state.entries.length,
      'selected': store.state.settings.selected,
      'verified': true,
    }),
  );
}
