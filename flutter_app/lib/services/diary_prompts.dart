import 'dart:async';

import 'package:flutter/services.dart';

import '../data/diary_store.dart';
import '../domain/models.dart';
import '../domain/reminder_copy.dart';
import 'character_access.dart';
import 'premium_access.dart';
import 'subscription.dart';

const promptChannel = MethodChannel('com.daitaina.oshaberi/prompts');

bool reminderEnabled(DiarySettings settings) =>
    settings.fields['dailyReminder'] == true;
int reminderMinute(DiarySettings settings) {
  final value = settings.fields['reminderMinute'];
  return value is int && value >= 0 && value < 1440 ? value : 21 * 60;
}

Map<String, Object> reminderPlan(DiaryState state, DateTime instant) {
  final settings = state.settings;
  if (!reminderEnabled(settings)) return {'enabled': false};
  final now = instant.toLocal();
  final id = effectiveSelected(settings, now: now);
  final expiry = rewardExpiry(settings, id);
  final paid = subscription.active ? subscription.status?.expires : null;
  final limit = settings.unlocked.contains(id)
      ? null
      : paid != null && (expiry == null || paid.isAfter(expiry))
      ? paid
      : expiry;
  final fallback = characterFallbacks[id] ?? 'leon';
  return {
    'enabled': true,
    'minute': reminderMinute(settings),
    'body': reminderCopy[id] ?? reminderCopy['leon']!,
    'skip': state.entries.containsKey(dateKey(now)) ? dateKey(now) : '',
    if (limit != null) ...{
      'until': limit.millisecondsSinceEpoch,
      'fallback': reminderCopy[fallback]!,
    },
  };
}

// Keep native cancellation/add sequences ordered even across rapid saves.
Future<bool>? _scheduled;
Future<bool> syncReminder(DiaryState state, DateTime now) {
  final plan = reminderPlan(state, now);
  final next = (_scheduled ?? Future<bool>.value(true)).then((_) async {
    try {
      return await promptChannel.invokeMethod<bool>('schedule', plan) ?? false;
    } catch (_) {
      return false;
    }
  });
  _scheduled = next;
  return next.whenComplete(() {
    if (identical(_scheduled, next)) _scheduled = null;
  });
}

bool reviewDue(DiaryState state, DateTime now) {
  if (state.entries.length < 7) return false;
  final stamp = state.settings.fields['lastReviewRequestMs'];
  return stamp is! int ||
      now.millisecondsSinceEpoch - stamp >=
          const Duration(days: 90).inMilliseconds;
}

Future<bool> reviewAvailable() async {
  try {
    return await promptChannel
            .invokeMethod<bool>('reviewAvailable')
            .timeout(const Duration(seconds: 2)) ==
        true;
  } catch (_) {
    return false;
  }
}

class ReviewRequest {
  bool _busy = false;
  bool Function()? _active;
  bool get canLaunch => _active?.call() ?? false;
  Future<void> afterSave(
    DiaryStore store,
    DateTime now,
    bool Function() safe,
  ) async {
    if (_busy || !safe() || !reviewDue(store.state, now)) return;
    _busy = true;
    final stamp = now.millisecondsSinceEpoch;
    final previous = store.state.settings.fields['lastReviewRequestMs'];
    var reserved = false;
    try {
      if (!await reviewAvailable() || !safe()) {
        return;
      }
      await store.updateSettings((current) {
        if (!safe() || current.fields['lastReviewRequestMs'] != previous) {
          return {};
        }
        reserved = true;
        return {'lastReviewRequestMs': stamp};
      });
      if (!reserved) return;
      _active = safe;
      if (safe() && await promptChannel.invokeMethod<bool>('review') == true) {
        return;
      }
      // A known preflight cancellation is not an attempt. On an ambiguous
      // platform failure keep the reservation rather than ask twice.
      await store.updateSettings(
        (s) => s.fields['lastReviewRequestMs'] == stamp
            ? {'lastReviewRequestMs': previous}
            : {},
      );
    } catch (_) {
      // Review failures must never change the already committed diary.
    } finally {
      _active = null;
      _busy = false;
    }
  }
}
