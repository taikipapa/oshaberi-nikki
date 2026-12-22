/// Only the latest offer facts, never a product, account or purchase history.
enum PeriodState {
  notFetched('未取得'),
  failed('取得失敗'),
  none('期間なし'),
  notOffered('今回の提示なし'),
  unknown('不明'),
  available('取得済み');

  const PeriodState(this.label);
  final String label;
}

enum TrialEligibility {
  eligible('対象'),
  ineligible('対象外'),
  unknown('不明'),
  failed('確認失敗');

  const TrialEligibility(this.label);
  final String label;
}

class TrialSnapshot {
  const TrialSnapshot(this.state, [this.eligibility = TrialEligibility.unknown])
    : duration = null;
  const TrialSnapshot._(this.duration, this.eligibility)
    : state = PeriodState.available;
  factory TrialSnapshot.period(String? iso, TrialEligibility eligibility) {
    final duration = trialDuration(iso);
    return duration == null
        ? TrialSnapshot(PeriodState.unknown, eligibility)
        : TrialSnapshot._(duration, eligibility);
  }
  final PeriodState state;
  final String? duration;
  final TrialEligibility eligibility;
  Map<String, Object?> toJson() => {
    'periodStatus': state.name,
    'duration': duration,
    'eligibility': eligibility.name,
  };
  TrialSnapshot withoutEligibility() => duration == null
      ? TrialSnapshot(state)
      : TrialSnapshot._(duration, TrialEligibility.unknown);
}

String? trialDuration(String? iso) {
  final match = RegExp(r'^P([1-9][0-9]{0,3})([DWMY])$').firstMatch(iso ?? '');
  if (match == null) return null;
  final count = int.parse(match[1]!);
  return switch (match[2]) {
    'D' => '$count日間',
    'W' => '${count * 7}日間',
    'M' => '$countか月',
    'Y' => '$count年間',
    _ => null,
  };
}
