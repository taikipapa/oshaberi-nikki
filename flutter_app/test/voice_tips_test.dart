import 'package:flutter_test/flutter_test.dart';
import 'package:oshaberi_nikki/domain/voice_tips.dart';
import 'package:oshaberi_nikki/domain/voice_tips_data.dart';
import 'package:oshaberi_nikki/ui/input_modal.dart' show voicePrompts;

void main() {
  test('every character has six short lines', () {
    // hana is only a name in very old diaries.
    expect(voiceTips.keys.toSet(), voicePrompts.keys.toSet()..remove('hana'));
    for (final MapEntry(:key, value: tips) in voiceTips.entries) {
      expect(tips, hasLength(6), reason: key);
      expect(tips.toSet(), hasLength(6), reason: key);
      for (final tip in tips) {
        expect(tip.length, lessThanOrEqualTo(18), reason: tip);
        expect(tip, isNot(matches(RegExp('[、。\\s]'))), reason: tip);
      }
      expect(tips[2], contains('「やり直す」'));
      expect(tips[5], startsWith('プレミアム'));
    }
  });

  test('line breaks come first and then the advice takes turns', () {
    List<int> order({required bool premium, required bool registered}) => [
      for (var shown = 0; shown < 13; shown++)
        voiceTips['miria']!.indexOf(
          voiceTip('miria', shown, premium: premium, registered: registered),
        ),
    ];
    expect(order(premium: false, registered: false), [
      ...[0, 0, 0],
      ...[1, 2, 3, 5, 0],
      ...[1, 2, 3, 5, 0],
    ]);
    expect(order(premium: true, registered: false).skip(3), [
      ...[1, 2, 3, 4, 0],
      ...[1, 2, 3, 4, 0],
    ]);
    expect(
      order(premium: true, registered: true),
      isNot(anyOf(contains(4), contains(5))),
    );
    expect(voiceTipsShown({voiceTipKey: 'x'}), 0);
    expect(voiceTipsShown({voiceTipKey: -1}), 0);
  });
}
