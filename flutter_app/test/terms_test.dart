import 'billing_fixture.dart' as data;

import 'package:oshaberi_nikki/services/subscription.dart';
import 'package:purchases_flutter/purchases_flutter.dart' as rc;

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/additional_cast.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/ui/terms.dart';
import 'package:oshaberi_nikki/ui/theme_settings.dart';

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
    testWidgets('price header with and without trial small=$small', (t) async {
      final original = subscription;
      final api = data.Fake(!small);
      final billing = Subscription(api, sales: true, clock: () => data.start);
      useSubscriptionForTest(billing);
      addTearDown(() {
        billing.dispose();
        useSubscriptionForTest(original);
      });
      await billing.refresh();
      t.view.physicalSize = small ? const Size(320, 568) : const Size(393, 852);
      t.view.devicePixelRatio = 1;
      final padding = FakeViewPadding(
        top: small ? 20 : 59,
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

      Future<void> capture(String name) async {
        final output = Platform.environment['PLAN_QA'];
        if (output == null) return;
        final boundary = t.renderObject<RenderRepaintBoundary>(
          find.byKey(const ValueKey('capture')),
        );
        await t.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 3);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await File('$output/$name${small ? '-small' : ''}.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      await t.tap(find.byKey(const ValueKey('setting-premium')));
      await t.pumpAndSettle();
      for (final phase in ['month', 'week', 'regular']) {
        api.period = phase == 'month'
            ? data.month
            : const rc.Period(rc.PeriodUnit.week, 1, 'P1W');
        api.eligible = phase != 'regular';
        await billing.refresh();
        await t.pumpAndSettle();
        final price = find.text('月額￥300');
        expect(price, findsOneWidget);
        expect(find.text('月額プラン'), findsNothing);
        if (api.eligible) {
          final trial = find.text(phase == 'month' ? '初回1か月無料' : '初回7日間無料');
          expect(t.getCenter(trial).dy, closeTo(t.getCenter(price).dy, 1));
          expect(t.getTopRight(price).dx, lessThan(t.getTopLeft(trial).dx));
        } else {
          expect(find.textContaining('無料'), findsNothing);
        }
        expect(t.takeException(), isNull);
        expect(find.textContaining('自動更新'), findsNothing);
        if (!api.eligible) {
          expect(t.getCenter(price).dx, closeTo(small ? 160 : 196.5, 1));
        }
        expect(find.textContaining('解約は'), findsNothing);
        await capture('plan-$phase');
        await t.tap(find.byKey(const ValueKey('premium-buy')));
        await t.pumpAndSettle();
        expect(find.textContaining('月額￥300で毎月自動更新'), findsOneWidget);
        expect(find.textContaining('解約は'), findsOneWidget);
        expect(api.orders, 0);
        await t.tap(find.text('キャンセル'));
        await t.pumpAndSettle();
        expect(api.orders, 0);
      }
      await t.pumpWidget(const SizedBox());
    });
    testWidgets(
      'terms from settings and plan, complete text, ad settings and report small=$small',
      (t) async {
        t.view.physicalSize = small
            ? const Size(320, 568)
            : const Size(393, 852);
        t.view.devicePixelRatio = 1;
        final padding = FakeViewPadding(
          top: small ? 20 : 59,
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
          final output = name == 'ios-ad-settings'
              ? Platform.environment['AD_SETTINGS_QA']
              : name.startsWith('plan')
              ? Platform.environment['PLAN_QA']
              : dir;
          if (output == null ||
              (small &&
                  !name.startsWith('terms-') &&
                  !name.startsWith('plan') &&
                  name != 'ios-ad-settings')) {
            return;
          }
          final boundary = t.renderObject<RenderRepaintBoundary>(
            find.byKey(const ValueKey('capture')),
          );
          await t.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 3);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File('$output/$name${small ? '-small' : ''}.png')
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
        expect(find.textContaining('表示日時'), findsNothing);
        expect(
          t
              .widgetList<Text>(
                find.descendant(
                  of: find.byType(Dialog),
                  matching: find.byType(Text),
                ),
              )
              .map((e) => e.data),
          unorderedEquals(['サイトに移動していいですか？', 'キャンセル', '移動']),
        );
        await capture('contact');
        await t.tap(find.text('キャンセル'));
        await t.pumpAndSettle();
        await open('ad-privacy');
        if (Theme.of(t.element(find.byType(Dialog))).platform ==
            TargetPlatform.iOS) {
          final rows = [
            find.text('端末の設定に移動します。\nよろしいですか？'),
            find.text('トラッキングの項目がない場合は\n以下の順にご確認ください。'),
            find.text('プライバシーとセキュリティ'),
            find.byIcon(Icons.arrow_downward),
            find.text('トラッキング'),
          ];
          final dialog = t.getRect(find.byType(Dialog));
          var bottom = dialog.top;
          for (final row in rows) {
            final rect = t.getRect(row);
            expect(rect.center.dx, closeTo(dialog.center.dx, 1));
            expect(rect.top, greaterThan(bottom));
            expect(rect.bottom, lessThan(t.getTopLeft(find.text('移動')).dy));
            bottom = rect.bottom;
          }
          expect(
            t.getTopLeft(rows[1]).dy - t.getBottomLeft(rows[0]).dy,
            greaterThanOrEqualTo(22),
          );
          expect(
            t.getSize(find.widgetWithText(TextButton, 'キャンセル')).width,
            t.getSize(find.widgetWithText(TextButton, '移動')).width,
          );
          expect(t.takeException(), isNull);
          await capture('ios-ad-settings');
        }
        await capture('settings');
        await t.tap(find.text('キャンセル'));
        await t.pumpAndSettle();
        for (final plan in [false, true]) {
          if (plan) {
            await open('premium');
            expect(find.byType(Scrollable), findsNothing);
            expect(find.byTooltip('次のページ'), findsNothing);
            expect(find.textContaining('準備中'), findsNothing);
            expect(find.textContaining('課金されません'), findsNothing);
            expect(find.textContaining('無料プラン'), findsNothing);
            final title = find.byKey(const ValueKey('premium-title'));
            final mark = find.byType(PremiumMark);
            final back = find.byType(BackButton);
            final group = find
                .ancestor(of: mark, matching: find.byType(Row))
                .first;
            expect(t.getCenter(group).dx, closeTo(nav.center.dx, 1));
            expect(t.getCenter(mark).dy, closeTo(t.getCenter(back).dy, 1));
            expect(t.getCenter(title).dy, closeTo(t.getCenter(back).dy, 1));
            expect(
              t.getTopLeft(title).dx - t.getTopRight(mark).dx,
              inInclusiveRange(0, 5),
            );
            for (final icon in [
              Icons.block,
              Icons.people_outline,
              Icons.color_lens_outlined,
            ]) {
              expect(find.byIcon(icon), findsOneWidget);
            }
            for (final label in [
              '月額プラン',
              '広告なし',
              '購入する',
              '購入を復元',
              '利用規約',
              'プライバシーポリシー',
            ]) {
              expect(find.text(label), findsOneWidget);
            }
            expect(
              find.textContaining('$availableCharacterCount体'),
              findsOneWidget,
            );
            expect(find.textContaining('25種'), findsOneWidget);
            final buy = t.getRect(find.byKey(const ValueKey('premium-buy')));
            expect(buy.height, inInclusiveRange(48, 56));
            expect(buy.width, greaterThan(nav.width * .75));
            final terms = find.text('利用規約');
            final privacy = find.text('プライバシーポリシー');
            expect(t.getCenter(terms).dy, closeTo(t.getCenter(privacy).dy, 1));
            expect(t.getCenter(terms).dx, lessThan(t.getCenter(privacy).dx));
            expect(
              t.getCenter(terms).dy,
              greaterThan(t.getCenter(find.text('購入を復元')).dy),
            );
            expect(t.getRect(find.byType(NavigationBar)), nav);
            expect(
              t.getRect(find.byKey(const ValueKey('diary-banner-slot'))),
              ad,
            );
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

            await t.tap(find.text('利用規約'));
            await t.pumpAndSettle();
          } else {
            await open('terms');
          }
          expect(find.byType(TermsPage), findsOneWidget);
          expect(find.byType(Scrollable), findsNothing);
          final read = List.filled(diaryTerms.length, '');
          for (var page = 1; page < 100; page++) {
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
          expect(read.join(), contains("月別分析"));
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
        expect(find.byType(Switch), findsNothing);
        expect(
          find.byKey(const ValueKey('premium-simulation-confirm')),
          findsNothing,
        );
        expect(
          t
              .widget<FilledButton>(find.byKey(const ValueKey('premium-buy')))
              .onPressed,
          isNull,
        );
        expect(t.getRect(find.byType(NavigationBar)), nav);
        await t.pumpWidget(const SizedBox());
      },
      variant: TargetPlatformVariant({
        TargetPlatform.iOS,
        if (small) TargetPlatform.android,
      }),
    );
  }
}
