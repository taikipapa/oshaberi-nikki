import 'dart:convert';

import 'package:crypto/crypto.dart';

import '../domain/models.dart';

/// Native readers return all relevant old keys, never writing to old storage.
abstract interface class LegacyReader {
  Future<Map<String, String>> read();
}

class LegacyMigration {
  static DiaryState convert(
    Map<String, String> raw, {
    void Function()? onInvalidSettings,
  }) {
    final entries = <String, DiaryEntry>{};
    final indexed = <String>{};
    if (raw.containsKey('diary_all_ids')) {
      final index = jsonDecode(raw['diary_all_ids']!);
      if (index is! List || index.any((e) => e is! String || !validDate(e))) {
        throw const FormatException('Invalid old diary index');
      }
      indexed.addAll(index.cast<String>());
    }
    for (final item in raw.entries) {
      if (item.key == 'diary_all_ids' || !item.key.startsWith('diary_')) {
        continue;
      }
      final date = item.key.substring(6);
      if (!validDate(date)) {
        throw const FormatException('Unknown old diary key');
      }
      final entry = DiaryEntry(jsonMap(jsonDecode(item.value)));
      if (entry.date != date) {
        throw const FormatException('Old diary date mismatch');
      }
      entries[date] = entry;
    }
    final missing = indexed.difference(entries.keys.toSet());
    if (missing.isNotEmpty) {
      throw const FormatException('Old index references missing diary');
    }
    var settings = DiarySettings();
    if (raw.containsKey('app_settings')) {
      try {
        settings = DiarySettings(jsonMap(jsonDecode(raw['app_settings']!)));
      } on FormatException {
        if (onInvalidSettings == null) rethrow;
        onInvalidSettings();
      }
    }
    final lastAd = raw['interstitial_last_date'];
    if (lastAd != null && !validDate(lastAd)) {
      throw const FormatException('Invalid old ad date');
    }
    final hash = sha256.convert(utf8.encode(canonicalJson(raw))).toString();
    return DiaryState(
      entries: entries,
      settings: settings,
      legacyRaw: cleanLegacyDiaries(raw),
      lastInterstitialDate: lastAd,
      migration: {
        'version': 1,
        'sourceSha256': hash,
        'entryCount': entries.length,
        'indexedCount': indexed.length,
        'recoveredUnindexedCount': entries.keys
            .toSet()
            .difference(indexed)
            .length,
        'completedAt': DateTime.now().toUtc().toIso8601String(),
      },
    );
  }
}
