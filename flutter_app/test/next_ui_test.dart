import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide Fake;
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/domain/ui_theme.dart';
import 'package:oshaberi_nikki/services/backup_service.dart';
import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/ui/theme.dart';
import 'package:oshaberi_nikki/ui/theme_catalog.dart' show uiContrast;

import 'billing_fixture.dart' show verifiedMembership;
import 'editor_test.dart' show NoAds, MemoryStore;
import 'theme_test.dart' show PreviewAds;
import 'fixtures.dart' show eveningClock;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late CharacterCatalog catalog;
  final out = Platform.environment['PICKER_PREVIEW'];
  setUpAll(() async {
    catalog = CharacterCatalog(
      jsonMap(
        jsonDecode(await rootBundle.loadString('assets/characters.json')),
      ),
    );
    if (Platform.isMacOS) {
      final font = Directory('/System/Library/Fonts').listSync().firstWhere(
        (e) => e.path.contains('角') && e.path.contains(' W3.ttc'),
      );
      final data = ByteData.sublistView(await File(font.path).readAsBytes());
      for (final name in [
        'Roboto',
        'Ahem',
        'CupertinoSystemText',
        'CupertinoSystemDisplay',
        '.SF UI Text',
        '.SF UI Display',
      ]) {
        await (FontLoader(name)..addFont(Future.value(data))).load();
      }
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  Finder key(String k) => find.byKey(ValueKey(k));
  Future<void> capture(WidgetTester t, String file) async {
    if (out == null) return;
    final boundary = t.renderObject<RenderRepaintBoundary>(key('screen'));
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      await File('$out/$file.png').writeAsBytes(data!.buffer.asUint8List());
      image.dispose();
    });
  }

  for (final paid in [false, true]) {
    testWidgets('choice colors, geometry and save lock paid=$paid', (t) async {
      await verifiedMembership(paid: paid);
      t.view.devicePixelRatio = 3;
      t.view.physicalSize = const Size(1179, 2556);
      t.view.padding = t.view.viewPadding = const FakeViewPadding(
        top: 177,
        bottom: 102,
      );
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        t.view.resetPadding();
        t.view.resetViewPadding();
      });
      for (final kind in <UiThemeKind?>[null, ...UiThemeKind.values]) {
        if (!paid && kind?.premium == true) continue;
        final store = MemoryStore();
        await store.updateSettings(
          (_) => {
            'uiTheme': uiThemeUpdate(null, kind),
            'selectedCharacterId': 'miria',
          },
        );
        await t.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('screen'),
            child: DiaryApp(
              store: store,
              catalog: catalog,
              ads: PreviewAds(store),
              clock: () => DateTime(2026, 12, 22, 14),
            ),
          ),
        );
        await t.pumpAndSettle();
        await t.tap(key('home-write'));
        await t.pumpAndSettle();
        final nextRect = t.getRect(
          find.widgetWithText(FilledButton, 'この点数で次へ'),
        );
        final nextInk = DefaultTextStyle.of(t.element(find.text('この点数で次へ')))
            .style
            .color;
        await t.tap(find.text('この点数で次へ'));
        await t.pumpAndSettle();
        final skip = key('skip-content');
        final left = t.getRect(key('choose-voice')),
            right = t.getRect(key('choose-manual')),
            bottom = t.getRect(skip);
        expect(bottom.left, left.left);
        expect(bottom.right, right.right);
        // Equal space above and below the choices, which keep their size.
        final comment = t.getRect(key('editor-comment'));
        expect(
          left.top - comment.bottom,
          closeTo(bottom.top - left.bottom, .01),
        );
        expect(bottom.top - left.bottom, closeTo(14, .01));
        expect(left.height, 88);
        expect(bottom, nextRect);
        expect(bottom.height, 56);
        expect(key('diary-banner-slot'), paid ? findsNothing : findsOneWidget);
        final theme = Theme.of(t.element(skip));
        expect(
          theme.colorScheme.primary,
          DiaryTheme.forKind(kind).colorScheme.primary,
        );
        for (final id in ['choose-voice', 'choose-manual']) {
          final style = t.widget<OutlinedButton>(key(id)).style!;
          expect(style.backgroundColor!.resolve({}), Colors.transparent);
          expect(style.side!.resolve({})!.width, 1.5);
          expect(
            uiContrast(
              style.foregroundColor!.resolve({})!,
              theme.colorScheme.surface,
            ),
            greaterThanOrEqualTo(4.5),
          );
        }
        final button = t.widget<FilledButton>(skip);
        expect(button.onPressed, isNotNull);
        final fill = t
            .widget<Material>(
              find.descendant(of: skip, matching: find.byType(Material)),
            )
            .color!;
        final ink = DefaultTextStyle.of(t.element(find.text('日記は書かない')))
            .style
            .color!;
        expect(
          fill,
          theme.filledButtonTheme.style!.backgroundColor!.resolve({}),
        );
        expect(fill.a, 1);
        expect(ink, nextInk);
        expect(ink, isNot(Colors.black));
        final contrast = uiContrast(ink, fill);
        expect(contrast, greaterThanOrEqualTo(4.5));
        debugPrint(
          'CONTRAST paid=$paid theme=${kind?.name ?? "classic"} ratio=${contrast.toStringAsFixed(3)}',
        );
        debugPrint(
          'CHOICE paid=$paid theme=${kind?.name ?? "classic"} top=$left right=$right bottom=$bottom',
        );
        if (out != null &&
            (kind == UiThemeKind.blue ||
                kind == UiThemeKind.blackGold ||
                kind == UiThemeKind.dark)) {
          for (final e in find.byType(CharacterPortrait).evaluate()) {
            final provider = (e.widget as CharacterPortrait).provider(e);
            await t.runAsync(() => precacheImage(provider, e));
          }
          await t.pumpAndSettle();
          await capture(t, '${paid ? "premium" : "free"}-${kind!.name}');
        }
        if (kind == UiThemeKind.blue) {
          final saving = store.saving = Completer<void>();
          await t.tap(skip);
          await t.pump();
          expect(skip, findsOneWidget);
          await t.tapAt(bottom.center);
          await t.pump();
          expect(store.attempts, hasLength(1));
          saving.complete();
          await t.pumpAndSettle();
          expect(store.attempts.single.content, isEmpty);
        }
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
      }
    });
  }

  for (final small in [false, true]) {
    testWidgets('Membership and backup transitions, small=$small', (t) async {
      await verifiedMembership();
      t.view.devicePixelRatio = 3;
      t.view.physicalSize = small
          ? const Size(960, 1704)
          : const Size(1179, 2556);
      t.view.padding = t.view.viewPadding = const FakeViewPadding(
        top: 177,
        bottom: 102,
      );
      if (small) t.platformDispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetPadding();
        t.view.resetViewPadding();
        t.view.resetViewInsets();
        t.view.resetDevicePixelRatio();
        t.platformDispatcher.clearTextScaleFactorTestValue();
      });
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      bool enabled = false, saved = false;
      final writes = <String>[];
      messenger.setMockMethodCallHandler(backupChannel, (call) async {
        if (call.method == 'folder') throw PlatformException(code: 'backup');
        if (call.method == 'setProtection') {
          writes.add(call.method);
          enabled = call.arguments as bool;
        }
        if (call.method == 'setPassword') {
          writes.add(call.method);
          enabled = saved = true;
        }
        return {'protected': enabled, 'saved': saved};
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(backupChannel, null),
      );
      Future<void> tap(Finder f) async {
        await t.ensureVisible(f);
        await t.pumpAndSettle();
        await t.tap(f);
        await t.pumpAndSettle();
      }

      Future<void> open(String name) async {
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
        final store = MemoryStore();
        await store.updateSettings(
          (_) => {'uiTheme': uiThemeUpdate(null, UiThemeKind.blue)},
        );
        await t.pumpWidget(
          RepaintBoundary(
            key: const ValueKey('screen'),
            child: DiaryApp(
              clock: eveningClock,
              store: store,
              catalog: catalog,
              ads: NoAds(),
            ),
          ),
        );
        await t.pumpAndSettle();
        if (name == 'home') return;
        await tap(find.text('設定').last);
        await tap(key('setting-$name'));
      }

      Future<void> shot(String name) =>
          capture(t, small ? '$name-small' : name);
      Future<void> scene(String name) async {
        if (out == null) return;
        for (final el in find.byType(CharacterPortrait).evaluate()) {
          final w = el.widget as CharacterPortrait;
          final provider = w.provider(el);
          await t.runAsync(() => precacheImage(provider, el));
        }
        await t.pumpAndSettle();
        await shot(name);
      }

      await open('home');
      await scene('home');
      await tap(key('home-write'));
      await tap(find.text('この点数で次へ'));
      for (final id in ['choose-voice', 'choose-manual']) {
        expect(
          t.widget<OutlinedButton>(key(id)).style!.backgroundColor!.resolve({}),
          Colors.transparent,
        );
      }
      expect(t.widget<FilledButton>(key('skip-content')).enabled, isTrue);
      await scene('choice');
      await open('home');
      await tap(key('nav-action-2'));
      final sort = t.getTopLeft(key('character-sort')).dy;
      final selected = find.byKey(const ValueKey('character-card-miria'));
      await t.longPress(selected);
      await t.pumpAndSettle();
      final dialog = find.byKey(const ValueKey('character-details'));
      final surface = find
          .descendant(of: dialog, matching: find.byType(Material))
          .first;
      final bounds = t.getRect(surface);
      expect(bounds.top, greaterThanOrEqualTo(59));
      expect(
        bounds.bottom,
        lessThanOrEqualTo(t.view.physicalSize.height / 3 - 34),
      );
      if (!small) expect(bounds.top, closeTo(sort, 1));
      await scene('details');
      await open('premium');
      expect(find.text('ご加入いただき\nありがとうございます'), findsOneWidget);
      await shot('premium');
      await open('backup');
      final toggle = key('backup-protected');
      bool on() => t.widget<SwitchListTile>(toggle).value;
      expect(on(), false);
      await tap(toggle);
      await tap(find.text('キャンセル'));
      expect(on(), false);
      await tap(toggle);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(on(), false);
      expect(writes, isEmpty);
      await open('backup');
      expect(on(), false);
      await tap(toggle);
      final fields = find.byType(TextField);
      expect(
        t.getRect(fields.last).top - t.getRect(fields.first).bottom,
        greaterThanOrEqualTo(24),
      );
      await shot('password');
      await tap(fields.first);
      await t.enterText(fields.first, '123456789012');
      await tap(fields.last);
      t.view.viewInsets = FakeViewPadding(bottom: small ? 630 : 900);
      t.view.padding = const FakeViewPadding(top: 177);
      await t.pumpAndSettle();
      await t.ensureVisible(fields.last);
      await t.pumpAndSettle();
      await shot('focus');
      t.view.resetViewInsets();
      t.view.padding = t.view.viewPadding;
      await t.pumpAndSettle();
      await tap(find.text('次へ'));
      expect(find.textContaining('一致しません'), findsOneWidget);
      expect(writes, isEmpty);
      await t.enterText(fields.last, '123456789012');
      await tap(find.text('次へ'));
      expect(on(), true);
      expect(writes, ['setPassword']);
      expect(key('backup-set-password'), findsNothing);
      expect(key('backup-change-password'), findsOneWidget);
      await open('backup');
      await tap(find.text('手動バックアップ'));
      expect(find.textContaining('自動保存先は選び直してください'), findsNothing);
      await shot('manual-error');
      await open('backup');
      if (small) {
        await t.dragUntilVisible(
          key('backup-auto'),
          find.byType(ListView).last,
          const Offset(0, -150),
        );
        await t.pumpAndSettle();
      }
      await tap(key('backup-auto'));
      final error = find.textContaining('自動保存先は選び直してください');
      expect(error, findsOneWidget);
      expect(t.getRect(error).top, greaterThanOrEqualTo(115));
      await t.pumpAndSettle();
      await shot('auto-error');
      await open('backup');
      await shot('saved');
      if (!small) {
        await tap(key('backup-change-password'));
        await tap(find.text('変更する'));
        await tap(find.text('キャンセル'));
        expect(on(), true);
        expect(writes, ['setPassword']);
      }
      await tap(toggle);
      expect(find.text('パスワード保護を解除'), findsOneWidget);
      final left = t.getRect(find.widgetWithText(TextButton, 'キャンセル')),
          right = t.getRect(find.widgetWithText(FilledButton, '保護をオフにする'));
      expect(left.width, closeTo(right.width, 1));
      expect(left.center.dy, closeTo(right.center.dy, 1));
      await shot('disable');
      await tap(find.text('キャンセル'));
      expect(on(), true);
      expect(writes, ['setPassword']);
      await tap(toggle);
      await tap(find.text('保護をオフにする'));
      expect(on(), false);
      expect(writes, ['setPassword', 'setProtection']);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
}
