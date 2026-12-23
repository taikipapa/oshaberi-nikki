import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:oshaberi_nikki/services/ad_units.dart';

void main() {
  test(
    'app identifiers and delayed measurement match the diary native targets',
    () {
      final legacy = File('../app.json').readAsStringSync();
      final ios = File('ios/Runner.xcodeproj/project.pbxproj')
          .readAsStringSync();
      final android = File('android/app/build.gradle.kts').readAsStringSync();
      for (final apple in [true, false]) {
        final id = AdUnits.appId(ios: apple, release: true);
        expect(legacy, contains(id));
        expect(apple ? ios : android, contains(id));
        expect(
          apple ? ios : android,
          contains(AdUnits.appId(ios: apple, release: false)),
        );
      }
      expect(
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
        contains(
          'com.google.android.gms.ads.DELAY_APP_MEASUREMENT_INIT" android:value="true"',
        ),
      );
      // The app promises that diaries stay on this device.
      expect(
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
        contains('android:allowBackup="false"'),
      );
      expect(
        File('ios/Runner/Info.plist').readAsStringSync(),
        matches(RegExp(r'GADDelayAppMeasurementInit</key>\s*<true/>')),
      );
    },
  );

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
