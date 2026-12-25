import 'voice_tips_data.dart';

/// How many times voice input was opened on this device. It is a setting of
/// this device only and is never part of a backup.
const voiceTipKey = 'voiceTipsShown';

int voiceTipsShown(Map<String, dynamic> settings) {
  final value = settings[voiceTipKey];
  return value is int && value >= 0 ? value : 0;
}

/// One short piece of advice under the character's words. The first three
/// visits explain line breaks, and later ones take turns.
String voiceTip(
  String character,
  int shown, {
  required bool premium,
  required bool registered,
}) {
  final tips = voiceTips[character] ?? voiceTips['leon']!;
  if (shown < 3) return tips[0];
  // Someone who already registered words does not need to hear about it.
  final turn = [1, 2, 3, if (!premium) 5 else if (!registered) 4, 0];
  return tips[turn[(shown - 3) % turn.length]];
}
