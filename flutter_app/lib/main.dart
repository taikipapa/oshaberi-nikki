import 'dart:async';

import 'services/diagnostics.dart';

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

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(appJournal.start());
  appJournal.add(Area.system, Signal.start);
  final previous = FlutterError.onError;
  FlutterError.onError = (details) {
    appJournal.add(Area.system, Signal.failed);
    previous?.call(details);
  };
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
  final directory = await getApplicationSupportDirectory();
  final store = DiaryStore(
    Directory('${directory.path}/OshaberiFlutterV1'),
    PlatformLegacyReader(),
  );
  final catalog = CharacterCatalog(
    jsonMap(jsonDecode(await rootBundle.loadString('assets/characters.json'))),
  );
  runApp(DiaryApp(store: store, catalog: catalog, ads: DiaryAds(store)));
}
