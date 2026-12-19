import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/additional_cast.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/ui/app.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CharacterCatalog catalog;
  setUpAll(() async {
    if (Platform.isMacOS) {
      final font = Directory('/System/Library/Fonts').listSync().firstWhere(
        (f) => f.path.contains(' W3.ttc') && f.path.contains('角'),
      );
      await (FontLoader('Roboto')..addFont(
            Future.value(
              ByteData.sublistView(await File(font.path).readAsBytes()),
            ),
          ))
          .load();
    }
    catalog = CharacterCatalog(
      jsonMap(
        jsonDecode(await rootBundle.loadString('assets/characters.json')),
      ),
    );
  });

  test(
    'all bundled portraits match WebP hashes and exclude original PNGs',
    () async {
      final manifest = jsonMap(
        jsonDecode(File('../tool/flutter_portraits.json').readAsStringSync()),
      );
      final approved = jsonMap(manifest['characters']);
      final assets = (await AssetManifest.loadFromAssetBundle(rootBundle))
          .listAssets()
          .where((path) => path.startsWith('assets/characters/'))
          .toSet();
      expect(assets, hasLength(availableCharacterCount * 5));
      expect(assets.every((path) => path.endsWith('.webp')), isTrue);
      var count = 0;
      for (final character in approved.entries) {
        for (final value in jsonMap(character.value).values) {
          final entry = jsonMap(value);
          expect(assets.remove(entry['path']), isTrue);
          final bytes = (await rootBundle.load(entry['path'] as String)).buffer
              .asUint8List();
          expect(bytes.length, entry['bytes']);
          expect(sha256.convert(bytes).toString(), entry['sha256']);
          count++;
        }
      }
      expect(assets, isEmpty);
      expect(count, availableCharacterCount * 5);
    },
  );

  for (final dark in [false, true]) {
    testWidgets(
      'all approved portraits render on ${dark ? 'dark' : 'light'} surfaces',
      (t) async {
        t.view.physicalSize = const Size(900, 1300);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        final boundary = GlobalKey();
        const expressions = ['normal', 'joy', 'anger', 'concern', 'content'];
        for (var page = 0; page * 5 < catalog.characters.length; page++) {
          final characters = catalog.characters.skip(page * 5).take(5);
          await t.pumpWidget(
            MaterialApp(
              home: RepaintBoundary(
                key: boundary,
                child: ColoredBox(
                  color: dark
                      ? const Color(0xff202530)
                      : const Color(0xfffffaef),
                  child: Column(
                    children: [
                      for (final c in characters)
                        Row(
                          children: [
                            for (final expression in expressions)
                              SizedBox(
                                width: 180,
                                height: 260,
                                child: Column(
                                  children: [
                                    Text(
                                      '${c['id']} / $expression',
                                      style: TextStyle(
                                        color: dark
                                            ? Colors.white
                                            : Colors.black,
                                        fontSize: 12,
                                        fontFamily: 'Roboto',
                                      ),
                                    ),
                                    CharacterPortrait(
                                      catalog: catalog,
                                      id: c['id'] as String,
                                      expression: expression,
                                      height: 230,
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),
              ),
            ),
          );
          await t.runAsync(() async {
            for (final element in find.byType(Image).evaluate()) {
              await precacheImage((element.widget as Image).image, element);
            }
          });
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          final output = Platform.environment['PORTRAIT_QA'];
          if (output != null) {
            await t.runAsync(() async {
              final image =
                  await (boundary.currentContext!.findRenderObject()
                          as RenderRepaintBoundary)
                      .toImage(pixelRatio: 1);
              final bytes = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File(
                '$output/portraits-${dark ? 'dark' : 'light'}-${page + 1}.png',
              ).writeAsBytes(bytes!.buffer.asUint8List());
              image.dispose();
            });
          }
          await t.pumpWidget(const SizedBox());
          PaintingBinding.instance.imageCache.clear();
          PaintingBinding.instance.imageCache.clearLiveImages();
        }
      },
    );
  }
}
