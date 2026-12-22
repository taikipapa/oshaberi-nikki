import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/ui/diary_scene.dart';
import 'package:oshaberi_nikki/ui/diary_navigation.dart';
import 'package:oshaberi_nikki/ui/theme.dart';
import 'package:oshaberi_nikki/domain/ui_theme.dart';

const shifts = {
  'alice': 3,
  'crow': 3,
  'eve': 3,
  'koharu': 3,
  'lilith': 3,
  'maou': 8,
  'musashi': 3,
  'nagisa': 3,
  'noah': 3,
  'nonta': 9,
  'okanemochi': 9,
  'pontarou': 16,
  'reina': 4,
  'ren': 3,
  'ryu': 3,
  'shion': 3,
  'takeru': 13,
  'takumi': 3,
};
const rounded = {
  'dorabou',
  'fukuro',
  'hiyoko',
  'kotaro',
  'kurumi',
  'miirakun',
  'mochikichi',
  'penta',
  'pukari',
  'pyoko',
  'sennin',
  'shiromaru',
  'yumebaku',
};
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CharacterCatalog catalog;
  setUpAll(() async {
    catalog = CharacterCatalog(
      jsonMap(
        jsonDecode(await rootBundle.loadString('assets/characters.json')),
      ),
    );
    if (Platform.isMacOS) {
      final font = Directory('/System/Library/Fonts').listSync().firstWhere(
        (f) => f.path.contains(' W3.ttc') && f.path.contains('角'),
      );
      await (FontLoader('Roboto')..addFont(
            File(font.path).readAsBytes().then((b) => ByteData.sublistView(b)),
          ))
          .load();
    }
  });
  for (final small in [false, true]) {
    for (final paid in [false, true]) {
      testWidgets('portrait baseline small=$small paid=$paid', (t) async {
        final ratio = small ? 2.0 : 3.0;
        t.view.physicalSize = small
            ? const Size(640, 1136)
            : const Size(1179, 2556);
        t.view.devicePixelRatio = ratio;
        t.view.padding = t.view.viewPadding = FakeViewPadding(
          top: small ? 40 : 177,
          bottom: small ? 0 : 102,
        );
        t.platformDispatcher.textScaleFactorTestValue = small ? 1.3 : 1;
        addTearDown(t.view.reset);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final key = GlobalKey();
        final output = Platform.environment['SEAM_QA'];
        final rows = StringBuffer();
        late DiarySceneLayout scene;
        final issues = <String>[];
        for (final character in catalog.characters) {
          final id = character['id'] as String;
          Matrix4? initial;
          for (final expression in [
            'normal',
            'joy',
            'anger',
            'concern',
            'content',
          ]) {
            final tag = '$id/$expression';
            await t.pumpWidget(
              MaterialApp(
                theme: DiaryTheme.forKind(UiThemeKind.mint),
                home: Scaffold(
                  bottomNavigationBar: DiaryFooter(
                    navigation: DiaryNavigation(
                      selectedIndex: 0,
                      onSelected: (_) {},
                    ),
                    banner: paid ? null : const SizedBox(height: 50),
                  ),
                  body: SafeArea(
                    bottom: false,
                    child: LayoutBuilder(
                      builder: (context, box) {
                        scene = DiarySceneLayout.homeGeometry(
                          context,
                          box.biggest,
                        );
                        return Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: scene.horizontalPadding,
                            vertical: scene.verticalPadding,
                          ),
                          child: RepaintBoundary(
                            key: key,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                SizedBox(
                                  height: scene.portraitHeight,
                                  child: CharacterPortrait(
                                    catalog: catalog,
                                    id: id,
                                    expression: expression,
                                    aboveComment: true,
                                    height: scene.portraitHeight,
                                  ),
                                ),
                                SizedBox(
                                  height: scene.bubbleHeight,
                                  child: SpeechBubble(
                                    name: catalog.name(id),
                                    text: 'テスト',
                                    compact: scene.compact,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            );
            final f = find.byType(CharacterPortrait);
            final face = t.widget<CharacterPortrait>(f);
            await t.runAsync(() async {
              await precacheImage(face.provider(t.element(f)), t.element(f));
            });
            await t.pump();
            await t.pump();
            final raw = find.descendant(of: f, matching: find.byType(RawImage));
            expect(t.widget<RawImage>(raw).image, isNotNull, reason: tag);
            final h = scene.portraitHeight;
            final width = scene.width;
            final slot = t.getRect(f);
            expect(slot.bottom, t.getTopLeft(find.byType(SpeechBubble)).dy);
            if (!small) expect(h, paid ? 361 : 286);
            final transform = t
                .renderObject<RenderBox>(raw)
                .getTransformTo(t.renderObject<RenderBox>(f));
            initial ??= transform.clone();
            expect(transform, initial, reason: tag);
            final base = MatrixUtils.transformPoint(
              transform,
              Offset(t.getSize(raw).width / 2, t.getSize(raw).height),
            );
            expect(base.dx, closeTo(width / 2, 0.001), reason: tag);
            expect(
              base.dy,
              closeTo(h + (shifts[id] ?? 0) / 3, 0.001),
              reason: tag,
            );
            final layer =
                t
                        .renderObject<RenderRepaintBoundary>(find.byKey(key))
                        .debugLayer
                    as OffsetLayer;
            final result = await t.runAsync(() async {
              final img = await layer.toImage(
                Rect.fromLTWH(0, h - 10, width, 12),
                pixelRatio: ratio,
              );
              final b = (await img.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              ))!.buffer.asUint8List();
              final w = img.width;
              final edge = (10 * ratio).round();
              int alpha(int x, int y) => b[((edge - 1 - y) * w + x) * 4 + 3];
              int gap = 0;
              while (gap < edge &&
                  ![for (var x = 0; x < w; x++) alpha(x, gap)]
                      .any((a) => a >= 128)) {
                gap++;
              }
              final radius = (h * ratio * .08).floor();
              final center = [
                for (int x = w ~/ 2 - radius; x < w ~/ 2 + radius; x++)
                  alpha(x, 0),
              ]..sort();
              final border = alpha(w ~/ 2, -1);
              img.dispose();
              return (gap, center[radius], border);
            });
            final (gap, median, border) = result!;
            if (!rounded.contains(id) && gap > 0) issues.add('$tag: $gap');
            if (shifts.containsKey(id)) {
              expect(median, greaterThanOrEqualTo(128), reason: tag);
              expect(
                find.descendant(of: f, matching: find.byType(ClipRect)),
                findsWidgets,
              );
            }
            expect(border, 255);
            rows.writeln(
              '$id,${catalog.name(id)},$expression,$h,${shifts[id] ?? 0},$gap,$median',
            );
          }
        }
        if (output != null) {
          File('$output/$small-$paid.csv').writeAsStringSync(rows.toString());
        }
        expect(issues, isEmpty);
      }, timeout: const Timeout(Duration(minutes: 5)));
    }
  }
}
