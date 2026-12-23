import 'services/connection_access.dart';

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'data/diary_store.dart';
import 'data/platform_legacy_reader.dart';
import 'domain/models.dart';
import 'services/ads.dart';
import 'ui/app.dart';

// Only credit a native launch surface that already shows the large artwork.
Future<Duration Function()> _launchClock() async {
  // Android starts with a solid window or the OS-masked splash. Neither
  // displays the full artwork, so its two seconds begin at Flutter's first paint.
  if (Platform.isAndroid) return () => Duration.zero;
  try {
    final ms = await const MethodChannel('com.daitaina.oshaberi/links')
        .invokeMethod<int>('launchArtworkMillis');
    if (ms != null && ms >= 0) {
      final clock = Stopwatch()..start();
      return () => Duration(milliseconds: ms) + clock.elapsed;
    }
  } on PlatformException {
    // Fall back to the first painted Flutter icon.
  } on MissingPluginException {
    // Older hosts do not provide a native clock.
  }
  return () => Duration.zero;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    if (Platform.isAndroid) {
      yield LicenseEntryWithLineBreaks(
        ['Bouncy Castle'],
        await rootBundle.loadString('assets/licenses/BouncyCastle_LICENSE.txt'),
      );
    }
    yield LicenseEntryWithLineBreaks(
      ['Material Icons — Google / Flutter Authors (unmodified)'],
      await rootBundle.loadString('assets/licenses/MaterialIcons_LICENSE.txt'),
    );
  });
  final clock = _launchClock();
  final icon = prepareLaunchIcon();
  final directory = await getApplicationSupportDirectory();
  final store = DiaryStore(
    Directory('${directory.path}/OshaberiFlutterV1'),
    PlatformLegacyReader(),
  );
  final catalog = CharacterCatalog(
    jsonMap(jsonDecode(await rootBundle.loadString('assets/characters.json'))),
  );
  await icon;
  runApp(
    PortraitPreparation(
      child: DiaryApp(
        network: checkInternet,
        store: store,
        catalog: catalog,
        ads: DiaryAds(store),
        launchElapsed: await clock,
      ),
    ),
  );
}
