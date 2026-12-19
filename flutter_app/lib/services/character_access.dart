import '../domain/additional_cast.dart';
import '../domain/models.dart';

/// Explicit presentation fallback, independent of personality strings or art IDs.
const characterFallbacks = <String, String>{
  ...additionalFallbacks,
  'leon': 'leon',
  'miria': 'miria',
  'himari': 'himari',
  'chiyobaa': 'chiyobaa',
  'genjii': 'leon',
  'aoi': 'leon',
  'tsubaki': 'miria',
  'yui': 'miria',
  'jiiyamaru': 'leon',
  'pochi': 'leon',
  'nyao': 'miria',
  'pandamaru': 'leon',
  'pontarou': 'leon',
  'takeru': 'leon',
  'emi': 'miria',
  'lulu': 'leon',
  'serina': 'miria',
  'kaito': 'leon',
  'haru': 'leon',
  'sakura': 'miria',
};
Map<String, dynamic> rewardGrants(DiarySettings settings) {
  final raw = settings.fields['rewardCharacterGrants'];
  return raw is Map && raw['version'] == 1 && raw['byId'] is Map
      ? jsonMap(raw['byId'])
      : {};
}

DateTime? rewardExpiry(DiarySettings settings, String id) {
  final grant = rewardGrants(settings)[id];
  if (!characterFallbacks.containsKey(id) ||
      grant is! Map ||
      grant['grantId'] is! String ||
      (grant['grantId'] as String).trim().isEmpty ||
      grant['grantedAt'] is! String ||
      grant['expiresAt'] is! String) {
    return null;
  }
  if (!validTimestamp(grant['grantedAt'] as String) ||
      !validTimestamp(grant['expiresAt'] as String)) {
    return null;
  }
  final start = DateTime.tryParse(grant['grantedAt'] as String);
  final end = DateTime.tryParse(grant['expiresAt'] as String);
  if (start == null ||
      end == null ||
      !start.isUtc ||
      !end.isUtc ||
      end.difference(start) != const Duration(days: 7)) {
    return null;
  }
  return end;
}

bool regularCharacterAvailable(
  DiarySettings settings,
  String id, {
  DateTime? now,
}) =>
    settings.unlocked.contains(id) ||
    (rewardExpiry(settings, id)?.isAfter((now ?? DateTime.now()).toUtc()) ??
        false);
bool selectedRewardExpired(DiarySettings settings, {DateTime? now}) {
  final id = settings.fields['selectedCharacterId'];
  if (id is! String || settings.unlocked.contains(id)) return false;
  final end = rewardExpiry(settings, id);
  return end != null && !end.isAfter((now ?? DateTime.now()).toUtc());
}

String regularSelected(DiarySettings settings, {DateTime? now}) {
  final id = settings.fields['selectedCharacterId'];
  if (id is! String) return 'leon';
  if (regularCharacterAvailable(settings, id, now: now)) return id;
  if (additionalFallbacks.containsKey(id) ||
      selectedRewardExpired(settings, now: now)) {
    return characterFallbacks[id] ?? 'leon';
  }
  return settings.selected;
}

DateTime? nextRewardExpiry(DiarySettings settings, DateTime now) {
  final values = [
    for (final id in rewardGrants(settings).keys)
      if (!settings.unlocked.contains(id) &&
          (rewardExpiry(settings, id)?.isAfter(now.toUtc()) ?? false))
        rewardExpiry(settings, id)!,
  ]..sort();
  return values.isEmpty ? null : values.first;
}

int rewardRemainingDays(DiarySettings settings, String id, DateTime now) {
  final remaining =
      rewardExpiry(settings, id)?.difference(now.toUtc()).inMicroseconds ?? 0;
  return remaining <= 0 ? 0 : (remaining / Duration.microsecondsPerDay).ceil();
}

/// Only call after the SDK has confirmed an earned reward. Retries reuse its
/// timestamp; a still-valid grant never extends or enters the legacy perm list.
Map<String, dynamic> earnedCharacterUpdate(
  DiarySettings current,
  String id,
  DateTime earnedAt, {
  DateTime? now,
  required String grantId,
}) {
  if (!characterFallbacks.containsKey(id)) {
    throw StateError('Unknown character');
  }
  if (grantId.trim().isEmpty) {
    throw StateError('Missing earned reward identity');
  }
  if (regularCharacterAvailable(current, id, now: now)) {
    return {'selectedCharacterId': id};
  }
  final start = earnedAt.toUtc(),
      end = earnedAt.toUtc().add(const Duration(days: 7));
  if (!end.isAfter((now ?? DateTime.now()).toUtc())) {
    throw StateError('Reward retry expired');
  }
  final raw = current.fields['rewardCharacterGrants'];
  if (raw != null &&
      (raw is! Map || raw['version'] != 1 || raw['byId'] is! Map)) {
    throw const FormatException('Unrecognized reward data retained');
  }
  final grants = rewardGrants(current), old = rewardGrants(current)[id];
  return {
    'selectedCharacterId': id,
    'rewardCharacterGrants': {
      if (raw is Map) ...jsonMap(raw),
      'version': 1,
      'byId': {
        ...grants,
        id: {
          if (old is Map) ...jsonMap(old),
          'grantId': grantId,
          'grantedAt': start.toIso8601String(),
          'expiresAt': end.toIso8601String(),
        },
      },
    },
  };
}
