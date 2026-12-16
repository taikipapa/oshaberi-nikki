import 'dart:convert';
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
  final seed = args.first == 'seed';
  final store = DiaryStore(Directory(args[1]), ProbeLegacy(seed));
  await store.open();
  if (seed) {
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
        store.state.draft?['content'] != '再起動後の書きかけ')
      throw StateError('Restart verification failed');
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
