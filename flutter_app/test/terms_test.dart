import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/ui/terms.dart';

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
  for (final small in [false, true]) {
    testWidgets(
      'terms from settings and plan, complete text, ad settings and report small=$small',
      (t) async {
        t.view.physicalSize = small
            ? const Size(320, 568)
            : const Size(394, 854);
        t.view.devicePixelRatio = 1;
        final padding = FakeViewPadding(
          top: small ? 20 : 58,
          bottom: small ? 0 : 34,
        );
        t.view.padding = padding;
        t.view.viewPadding = padding;
        t.platformDispatcher.textScaleFactorTestValue = small ? 1.6 : 1;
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
        final nav = t.getRect(find.byType(NavigationBar));
        final ad = t.getRect(find.byKey(const ValueKey('diary-banner-slot')));
        final dir = Platform.environment['TERMS_QA'];
        Future<void> capture(String name) async {
          if (small || dir == null) return;
          final boundary = t.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('capture')),
          );
          await t.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 2);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File('$dir/$name.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }

        Future<void> open(String name) async {
          final row = find.byKey(ValueKey('setting-$name'));
          await t.ensureVisible(row);
          await t.pumpAndSettle();
          await t.tap(row);
          await t.pumpAndSettle();
        }

        expect(find.text('不適切な広告の報告もこちら'), findsOneWidget);
        expect(find.text('不適切な広告を報告'), findsNothing);
        for (final k in ['about', 'license']) {
          expect(find.byKey(ValueKey('setting-$k')), findsOneWidget);
        }
        await open('contact');
        expect(find.textContaining('表示日時'), findsOneWidget);
        await capture('contact');
        await t.tap(find.text('キャンセル'));
        await t.pumpAndSettle();
        await open('ad-privacy');
        await capture('settings');
        await t.tap(find.text('キャンセル'));
        await t.pumpAndSettle();
        for (final plan in [false, true]) {
          if (plan) {
            await open('premium');
            for (
              var i = 0;
              i < 9 && find.text('利用規約').evaluate().isEmpty;
              i++
            ) {
              await t.tap(find.byTooltip('次のページ'));
              await t.pumpAndSettle();
            }
            await t.tap(find.text('利用規約'));
            await t.pumpAndSettle();
          } else {
            await open('terms');
          }
          expect(find.byType(TermsPage), findsOneWidget);
          expect(find.byType(Scrollable), findsNothing);
          final read = List.filled(diaryTerms.length, '');
          for (var page = 1; page < 60; page++) {
            expect(t.getRect(find.byType(NavigationBar)), nav);
            expect(
              t.getRect(find.byKey(const ValueKey('diary-banner-slot'))),
              ad,
            );
            for (var i = 0; i < read.length; i++) {
              final block = find.byKey(ValueKey('terms-body-$i'));
              if (block.evaluate().isNotEmpty) {
                read[i] += t.widget<Text>(block).data!;
                expect(t.getBottomRight(block).dy, lessThanOrEqualTo(nav.top));
              }
            }
            if (!plan) await capture('terms-$page');
            final next = find.widgetWithIcon(IconButton, Icons.chevron_right);
            if (t.widget<IconButton>(next).onPressed == null) break;
            await t.tap(next);
            await t.pumpAndSettle();
          }
          expect(read, diaryTerms.map((s) => s.$2).toList());
          await t.tap(find.byTooltip('前のページ'));
          await t.pumpAndSettle();
          await t.tap(find.byType(BackButton));
          await t.pumpAndSettle();
          expect(find.byType(TermsPage), findsNothing);
          expect(
            plan
                ? find.text('利用規約')
                : find.byKey(const ValueKey('setting-terms')),
            findsOneWidget,
          );
        }
        expect(jsonEncode(store.state.toJson()), before);
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant.only(
        small ? TargetPlatform.android : TargetPlatform.iOS,
      ),
    );
  }
}
