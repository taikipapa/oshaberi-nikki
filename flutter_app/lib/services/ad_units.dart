import 'dart:io';

import 'package:flutter/foundation.dart';

/// Existing app units from app.json and src/constants/adUnits.ts.
/// AdMob automatically treats iOS simulators and Android emulators as test devices.
/// Debug/profile builds and Flutter tests always use Google's sample units.
class AdUnits {
  const AdUnits(this.banner, this.interstitial, this.reward);
  final String banner;
  final String interstitial;
  final String reward;

  static String appId({required bool ios, required bool release}) => release
      ? (ios
            ? 'ca-app-pub-2833241675946579~6946681711'
            : 'ca-app-pub-2833241675946579~8381649947')
      : (ios
            ? 'ca-app-pub-3940256099942544~1458002511'
            : 'ca-app-pub-3940256099942544~3347511713');

  static final current = select(release: kReleaseMode, ios: Platform.isIOS);

  static AdUnits select({required bool release, required bool ios}) {
    if (release) {
      return ios
          ? const AdUnits(
              'ca-app-pub-2833241675946579/3654303967',
              'ca-app-pub-2833241675946579/7593970431',
              'ca-app-pub-2833241675946579/9583050974',
            )
          : const AdUnits(
              'ca-app-pub-2833241675946579/8906630640',
              'ca-app-pub-2833241675946579/9675384460',
              'ca-app-pub-2833241675946579/7068568270',
            );
    }
    return ios
        ? const AdUnits(
            'ca-app-pub-3940256099942544/2934735716',
            'ca-app-pub-3940256099942544/4411468910',
            'ca-app-pub-3940256099942544/1712485313',
          )
        : const AdUnits(
            'ca-app-pub-3940256099942544/6300978111',
            'ca-app-pub-3940256099942544/1033173712',
            'ca-app-pub-3940256099942544/5224354917',
          );
  }
}
