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

/// Freeze the local calendar at the earned callback, before persistence or retry.
class RewardPeriod {
  RewardPeriod._(this.start, this.end, this.startOffset, this.endOffset);
  final DateTime start, end;
  final int startOffset, endOffset;

  factory RewardPeriod.earned(DateTime instant) {
    final local = instant.toLocal();
    final midnight = DateTime(local.year, local.month, local.day + 7);
    final nominal = DateTime.utc(local.year, local.month, local.day + 7);
    return RewardPeriod._(
      instant.toUtc(),
      midnight.toUtc(),
      local.timeZoneOffset.inMinutes,
      nominal.difference(midnight).inMinutes,
    );
  }

  Map<String, dynamic> get calendar => {
    'startOffsetMinutes': startOffset,
    'endOffsetMinutes': endOffset,
  };

  // Reconstruct both calendar boundaries without consulting today's time zone.
  static bool valid(Object? calendar, DateTime start, DateTime end) {
    if (calendar is! Map) return false;
    final from = calendar['startOffsetMinutes'],
        to = calendar['endOffsetMinutes'];
    if (from is! int || to is! int || from.abs() > 840 || to.abs() > 840) {
      return false;
    }
    final day = start.add(Duration(minutes: from));
    final midnight = DateTime.utc(day.year, day.month, day.day + 7);
    return end == midnight.subtract(Duration(minutes: to));
  }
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
  if (start == null || end == null || !start.isUtc || !end.isUtc) {
    return null;
  }
  if (grant.containsKey('calendarV1')) {
    if (!RewardPeriod.valid(grant['calendarV1'], start, end)) return null;
  } else if (end.difference(start) != const Duration(days: 7)) {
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
  final end = rewardExpiry(settings, id);
  if (end == null || !end.isAfter(now)) return 0;
  final today = now.toLocal(), limit = end.toLocal();
  // Compare date labels rather than elapsed hours across daylight-saving changes.
  final days = DateTime.utc(
    limit.year,
    limit.month,
    limit.day,
  ).difference(DateTime.utc(today.year, today.month, today.day)).inDays;
  // A legacy time-of-day expiry can still be valid on its final morning.
  return days.clamp(1, 7);
}

/// Only call after the SDK has confirmed an earned reward. Retries reuse its
/// timestamp; a still-valid grant never extends or enters the legacy perm list.
Map<String, dynamic> earnedCharacterUpdate(
  DiarySettings current,
  String id,
  DateTime earnedAt, {
  DateTime? now,
  required String grantId,
  RewardPeriod? period,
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
  final window = period ?? RewardPeriod.earned(earnedAt);
  final start = window.start, end = window.end;
  if (start != earnedAt.toUtc()) throw StateError('Mismatched earned time');
  if (!end.isAfter((now ?? DateTime.now()).toUtc())) {
    throw StateError('Reward retry expired');
  }
  final raw = current.fields['rewardCharacterGrants'];
  if (raw != null &&
      (raw is! Map || raw['version'] != 1 || raw['byId'] is! Map)) {
    throw const FormatException('Unrecognized reward data retained');
  }
  final grants = rewardGrants(current);
  final old = grants[id];
  final previousEnd = rewardExpiry(current, id);
  if (old is Map && old['grantId'] == grantId ||
      previousEnd != null && start.isBefore(previousEnd)) {
    throw StateError('Reward already applied');
  }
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
          'calendarV1': window.calendar,
        },
      },
    },
  };
}
