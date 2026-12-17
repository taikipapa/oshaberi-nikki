import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() => integrationDriver(
  onScreenshot: (name, bytes, [args]) async {
    if (!['android-home', 'android-confirm'].contains(name)) {
      return false;
    }
    if (bytes.length < 8 ||
        bytes[0] != 137 ||
        bytes[1] != 80 ||
        bytes[2] != 78 ||
        bytes[3] != 71) {
      return false;
    }
    await File('../docs/qa/flutter-$name.png').writeAsBytes(bytes, flush: true);
    return true;
  },
);
