import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide Fake;
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/ui_theme.dart';
import 'package:oshaberi_nikki/services/subscription.dart';
import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/ui/diary_navigation.dart';
import 'package:oshaberi_nikki/ui/settings_divider.dart';
import 'package:oshaberi_nikki/ui/theme.dart';
import 'package:oshaberi_nikki/ui/theme_catalog.dart';
import 'package:oshaberi_nikki/ui/theme_settings.dart';

import 'billing_fixture.dart';
import 'theme_test.dart' show ThemeStore;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (Platform.isMacOS) {
      final font = Directory('/System/Library/Fonts').listSync().firstWhere(
        (f) => f.path.contains(' W3.ttc') && f.path.contains('角'),
      );
      final bytes = ByteData.sublistView(await File(font.path).readAsBytes());
      for (final name in ['Roboto', 'Ahem']) {
        await (FontLoader(name)..addFont(Future.value(bytes))).load();
      }
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  for (final small in [false, true]) {
    testWidgets('paid thanks across palettes small=$small', (t) async {
      final out = Platform.environment['THANKS_QA'];
      final rows = StringBuffer();
      final width = small ? 320.0 : 393.0;
      t.view.physicalSize = small
          ? const Size(640, 1136)
          : const Size(1179, 2556);
      t.view.devicePixelRatio = small ? 2 : 3;
      t.view.padding = t.view.viewPadding = FakeViewPadding(
        top: small ? 40 : 177,
        bottom: small ? 0 : 102,
      );
      t.platformDispatcher.textScaleFactorTestValue = small ? 1.6 : 1;
      addTearDown(t.view.reset);
      addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
      const message = 'ご加入いただき\nありがとうございます';
      for (final kind in [null, ...UiThemeKind.values]) {
        final theme = DiaryTheme.forKind(kind);
        final api = Fake(!small);
        final billing = Subscription(api, sales: true, clock: () => start);
        final store = ThemeStore();
        final key = GlobalKey();
        int characters = 0, themes = 0;
        api.current = info(apple: !small, renews: true);
        await billing.refresh();
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme,
              home: Scaffold(
                body: Navigator(
                  initialRoute: '/plan',
                  onGenerateRoute: (settings) => MaterialPageRoute<void>(
                    settings: settings,
                    builder: (_) => settings.name == '/'
                        ? const SizedBox()
                        : PremiumPlanPage(
                            store: store,
                            billing: billing,
                            onChange: () {},
                            chooseCharacter: () {
                              characters++;
                            },
                            chooseTheme: () async {
                              themes++;
                            },
                          ),
                  ),
                ),
                bottomNavigationBar: DiaryFooter(
                  navigation: DiaryNavigation(
                    selectedIndex: 3,
                    onSelected: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        Rect? first;
        for (final renews in [true, false]) {
          if (!renews) {
            api.current = info(apple: !small, renews: false);
            await billing.refresh();
            await t.pumpAndSettle();
          }
          expect(billing.status!.renews, renews);
          final thanks = find.text(message);
          final text = t.widget<Text>(thanks);
          final color = text.style!.color!;
          final contrast = uiContrast(color, theme.scaffoldBackgroundColor);
          expect(contrast, greaterThanOrEqualTo(4.5), reason: kind?.name);
          expect(text.textAlign, TextAlign.center);
          final paragraph = t.renderObject<RenderParagraph>(thanks);
          expect(paragraph.didExceedMaxLines, isFalse);
          final lines = paragraph.getBoxesForSelection(
            const TextSelection(baseOffset: 0, extentOffset: message.length),
          );
          expect(lines.map((b) => b.top).toSet(), hasLength(2));
          final rect = t.getRect(thanks);
          first ??= rect;
          expect(rect, first);
          expect(rect.center.dx, closeTo(width / 2, .01));
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(width));
          expect(find.byKey(const ValueKey('premium-title')), findsOneWidget);
          expect(
            t.getBottomLeft(find.byType(SettingsDivider)).dy,
            lessThan(rect.top),
          );
          expect(find.textContaining('加入中'), findsNothing);
          expect(find.textContaining('期限'), findsNothing);
          expect(find.text('ストアで契約管理・解約').hitTestable(), findsOneWidget);
          final a = find.byKey(const ValueKey('premium-character'));
          final b = find.byKey(const ValueKey('premium-theme'));
          expect(rect.bottom, lessThanOrEqualTo(t.getTopLeft(a).dy));
          expect(
            t.getBottomLeft(a).dy,
            lessThanOrEqualTo(t.getTopLeft(b).dy + .01),
          );
          rows.writeln(
            '${kind?.label ?? "クラシック"},$renews,${color.toARGB32().toRadixString(16)},${theme.scaffoldBackgroundColor.toARGB32().toRadixString(16)},${contrast.toStringAsFixed(3)},${rect.height.toStringAsFixed(1)}',
          );
          if (out != null &&
              ((kind == UiThemeKind.mint && renews) ||
                  (kind == UiThemeKind.blackGold && !renews))) {
            final boundary = t.renderObject<RenderRepaintBoundary>(
              find.byKey(key),
            );
            await t.runAsync(() async {
              final img = await boundary.toImage(pixelRatio: 2);
              File('$out/${kind!.name}-$small.png').writeAsBytesSync(
                (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer
                    .asUint8List(),
              );
              img.dispose();
            });
          }
          if (kind == null) {
            final offline = find.text('オフラインでも最大3日間');
            expect(offline, findsOneWidget);
            expect(find.text('ストアで確認'), findsNothing);
            final icons = [
              Icons.block,
              Icons.insights_rounded,
              Icons.mic_none,
              Icons.cloud_off_outlined,
              Icons.people_outline,
              Icons.color_lens_outlined,
            ];
            final tops = icons
                .map((icon) => t.getCenter(find.byIcon(icon)).dy)
                .toList();
            expect(tops, orderedEquals(tops.toList()..sort()));
            await t.tap(offline);
            await t.pumpAndSettle();
            expect(find.text('利用条件'), findsNothing);
          }
          for (final f in [a, b]) {
            await t.tap(f);
            await t.pumpAndSettle();
          }
          expect(characters, renews ? 1 : 2);
          expect(themes, characters);
          expect(api.manages, 0);
          expect(api.orders, 0);
          expect(t.takeException(), isNull);
        }
        if (kind == null) {
          api.current = info(apple: !small, trial: true);
          await billing.refresh();
          await t.pumpAndSettle();
          expect(find.textContaining('無料体験中'), findsOneWidget);
          final link = find.text('オフラインでも最大3日間');
          expect(t.getSemantics(link).label, contains('オフラインでも最大3日間'));
          Future<void> preview(String name) async {
            if (out == null) return;
            final boundary = t.renderObject<RenderRepaintBoundary>(
              find.byKey(key),
            );
            await t.runAsync(() async {
              final img = await boundary.toImage(pixelRatio: 2);
              File('$out/$name-$small.png').writeAsBytesSync(
                (await img.toByteData(format: ui.ImageByteFormat.png))!.buffer
                    .asUint8List(),
              );
              img.dispose();
            });
          }

          await preview('trial');
          await t.tap(link);
          await t.pumpAndSettle();
          expect(find.text('利用条件'), findsNothing);
          expect(api.orders, 0);
        }
        await t.pumpWidget(const SizedBox());
        billing.dispose();
      }
      if (out != null) {
        File('$out/$small.csv').writeAsStringSync(rows.toString());
      }
    });
  }
}
