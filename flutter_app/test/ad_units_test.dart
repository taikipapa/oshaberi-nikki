import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oshaberi_nikki/services/ad_units.dart';

void main() {
  test('release formats match the existing Expo units for both platforms', () {
    final legacy = File('../src/constants/adUnits.ts').readAsStringSync();
    final pattern = RegExp(
      r"(rewarded|banner|interstitial):\s*\{\s*ios: '([^']+)', android: '([^']+)'",
    );
    final matches = {for (final m in pattern.allMatches(legacy)) m[1]!: m};
    expect(matches.keys, containsAll(['rewarded', 'banner', 'interstitial']));
    for (final ios in [true, false]) {
      final units = AdUnits.select(release: true, ios: ios);
      final group = ios ? 2 : 3;
      expect(units.banner, matches['banner']![group]);
      expect(units.interstitial, matches['interstitial']![group]);
      expect(units.reward, matches['rewarded']![group]);
    }
  });

  test(
    'debug and profile select only platform-specific official sample units',
    () {
      for (final ios in [true, false]) {
        final units = AdUnits.select(release: false, ios: ios);
        for (final id in [units.banner, units.interstitial, units.reward]) {
          expect(id, startsWith('ca-app-pub-3940256099942544/'));
        }
        expect(units.banner, endsWith(ios ? '/2934735716' : '/6300978111'));
      }
      // Also verify the actual configuration consumed by the SDK in Flutter tests.
      for (final id in [
        AdUnits.current.banner,
        AdUnits.current.interstitial,
        AdUnits.current.reward,
      ]) {
        expect(id, startsWith('ca-app-pub-3940256099942544/'));
      }
    },
  );
}
