import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/ui/app.dart';

import 'theme_test.dart' show ThemeStore, PreviewAds;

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
      final bytes = ByteData.sublistView(await File(font.path).readAsBytes());
      for (final family in ['Roboto', 'Ahem']) {
        await (FontLoader(family)..addFont(Future.value(bytes))).load();
      }
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  for (final config in [
    (394.0, 854.0, 1.0),
    (320.0, 568.0, 1.3),
    (320.0, 568.0, 1.6),
  ]) {
    testWidgets(
      'guide opens, shows every tip and returns to settings $config',
      (t) async {
        final (w, h, scale) = config;
        t.view.physicalSize = Size(w, h);
        t.view.devicePixelRatio = 1;
        final padding = FakeViewPadding(
          top: w == 394 ? 58 : 20,
          bottom: w == 394 ? 34 : 0,
        );
        t.view.padding = padding;
        t.view.viewPadding = padding;
        t.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.view.resetPadding);
        addTearDown(t.view.resetViewPadding);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        final store = ThemeStore();
        final before = jsonEncode(store.state.toJson());
        await t.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('capture'),
            child: DiaryApp(
              store: store,
              catalog: catalog,
              ads: PreviewAds(store),
            ),
          ),
        );
        await t.pumpAndSettle();
        await t.tap(find.text('設定').last);
        await t.pumpAndSettle();
        final entry = find.byKey(const ValueKey('setting-guide'));
        await t.ensureVisible(entry);
        await t.pumpAndSettle();
        final nav = t.getRect(find.byType(NavigationBar));
        final banner = find.byKey(const ValueKey('diary-banner-slot'));
        final ad = t.getRect(banner);
        await t.tap(entry);
        await t.pumpAndSettle();
        expect(find.text('使い方'), findsOneWidget);
        expect(find.text('現在準備中です'), findsNothing);
        expect(find.byType(Scrollable), findsNothing);
        final seen = <int>{};
        for (var page = 0; page < 7; page++) {
          expect(t.getRect(find.byType(NavigationBar)), nav);
          expect(t.getRect(banner), ad);
          expect(t.takeException(), isNull);
          for (var i = 0; i < 7; i++) {
            final tip = find.byKey(ValueKey('guide-tip-$i'));
            if (tip.evaluate().isEmpty) continue;
            expect(t.getRect(tip).bottom, lessThanOrEqualTo(nav.top + .01));
            expect(
              find.descendant(of: tip, matching: find.byType(Icon)),
              findsOneWidget,
            );
            expect(
              find.descendant(of: tip, matching: find.byType(Text)),
              findsNWidgets(2),
            );
            seen.add(i);
          }
          final dir = Platform.environment['GUIDE_QA'];
          if (w == 394) {
            expect(seen.length, 7);
            if (dir != null) {
              final boundary = t.renderObject<RenderRepaintBoundary>(
                find.byKey(const ValueKey('capture')),
              );
              await t.runAsync(() async {
                final image = await boundary.toImage(pixelRatio: 2);
                final bytes = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                await File('$dir/guide.png')
                    .writeAsBytes(bytes!.buffer.asUint8List());
                image.dispose();
              });
            }
          }
          if (seen.length == 7) break;
          await t.tap(find.byTooltip('次のページ'));
          await t.pumpAndSettle();
        }
        expect(seen.length, 7);
        if (w == 320) {
          await t.tap(find.byTooltip('前のページ'));
          await t.pumpAndSettle();
        }
        await t.tap(find.byType(BackButton));
        await t.pumpAndSettle();
        expect(entry.hitTestable(), findsOneWidget);
        expect(jsonEncode(store.state.toJson()), before);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
