import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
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
      for (final family in [
        'Roboto',
        'Ahem',
        'CupertinoSystemText',
        'CupertinoSystemDisplay',
        '.SF UI Text',
        '.SF UI Display',
      ]) {
        await (FontLoader(family)..addFont(Future.value(bytes))).load();
      }
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  for (final section in ['guide', 'faq']) {
    for (final config in [
      (394.0, 854.0, 1.0),
      (375.0, 812.0, 1.0),
      (320.0, 568.0, 1.3),
      (320.0, 568.0, 1.6),
    ]) {
      testWidgets(
        '$section opens, shows every tip and returns to settings $config',
        (t) async {
          final (w, h, scale) = config;
          debugDefaultTargetPlatformOverride = w == 394
              ? TargetPlatform.iOS
              : TargetPlatform.android;
          addTearDown(() => debugDefaultTargetPlatformOverride = null);
          t.view.physicalSize = Size(w, h);
          t.view.devicePixelRatio = 1;
          final padding = FakeViewPadding(
            top: w == 394
                ? 58
                : w == 375
                ? 44
                : 20,
            bottom: w >= 375 ? 34 : 0,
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
          final entry = find.byKey(ValueKey('setting-$section'));
          await t.ensureVisible(entry);
          await t.pumpAndSettle();
          final nav = t.getRect(find.byType(NavigationBar));
          final banner = find.byKey(const ValueKey('diary-banner-slot'));
          final ad = t.getRect(banner);
          await t.tap(entry);
          await t.pumpAndSettle();
          expect(
            find.text(section == 'faq' ? 'よくある質問' : '使い方'),
            findsOneWidget,
          );
          expect(find.text('現在準備中です'), findsNothing);
          expect(find.byType(Scrollable), findsNothing);
          final count = section == "faq" ? 12 : 16;
          final seen = <int>{};
          double? firstTop;
          for (var page = 0; page < count; page++) {
            expect(t.getRect(find.byType(NavigationBar)), nav);
            expect(t.getRect(banner), ad);
            expect(t.takeException(), isNull);
            var first = true;
            for (var i = 0; i < count; i++) {
              final tip = find.byKey(ValueKey('$section-tip-$i'));
              if (tip.evaluate().isEmpty) continue;
              if (first && section == 'guide') {
                first = false;
                firstTop ??= t.getTopLeft(tip).dy;
                expect(t.getTopLeft(tip).dy, closeTo(firstTop, 0.01));
              }
              expect(t.getRect(tip).bottom, lessThanOrEqualTo(nav.top + .01));
              expect(
                find.descendant(of: tip, matching: find.byType(Icon)),
                findsOneWidget,
              );
              expect(
                find.descendant(of: tip, matching: find.byType(Text)),
                findsNWidgets(2),
              );
              if (section == 'faq') {
                final answer = t
                    .widgetList<Text>(
                      find.descendant(of: tip, matching: find.byType(Text)),
                    )
                    .last
                    .data!;
                if (i == 5) expect(answer.contains('音声認識'), w == 394);
                expect(
                  answer,
                  contains(
                    [
                      'この端末',
                      '日記と設定',
                      '1日1件',
                      '書きたい日',
                      'カレンダー',
                      'マイク',
                      '7日間',
                      '保存前',
                      'やり直す',
                      '接続',
                      '無料体験',
                      '72時間',
                    ][i],
                  ),
                );
              }
              if (section == 'guide' && i == 4) {
                expect(find.text('月別分析（プレミアム）'), findsOneWidget);
              }
              seen.add(i);
            }
            final dir = Platform.environment['GUIDE_QA'];
            if (w == 394 || w >= 375 && section == 'faq') {
              expect(seen.length, greaterThanOrEqualTo(6));
              if (dir != null && w == 394 && seen.length == count) {
                final boundary = t.renderObject<RenderRepaintBoundary>(
                  find.byKey(const ValueKey('capture')),
                );
                await t.runAsync(() async {
                  final image = await boundary.toImage(pixelRatio: 2);
                  final bytes = await image.toByteData(
                    format: ui.ImageByteFormat.png,
                  );
                  await File('$dir/$section.png')
                      .writeAsBytes(bytes!.buffer.asUint8List());
                  image.dispose();
                });
              }
            }
            if (seen.length == count) break;
            await t.tap(find.byTooltip('次のページ'));
            await t.pumpAndSettle();
          }
          expect(seen.length, count);
          if (w == 320) {
            await t.tap(find.byTooltip('前のページ'));
            await t.pumpAndSettle();
          }
          await t.tap(find.byType(BackButton));
          await t.pumpAndSettle();
          expect(entry.hitTestable(), findsOneWidget);
          expect(jsonEncode(store.state.toJson()), before);
          await t.pumpWidget(const SizedBox());
          debugDefaultTargetPlatformOverride = null;
        },
      );
    }
  }
}
