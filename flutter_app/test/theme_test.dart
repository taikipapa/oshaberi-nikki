import 'billing_fixture.dart' show verifiedMembership;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/data/diary_store.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/domain/ui_theme.dart';
import 'package:oshaberi_nikki/services/ads.dart';
import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/ui/theme.dart';
import 'package:oshaberi_nikki/ui/theme_catalog.dart';
import 'package:oshaberi_nikki/ui/theme_settings.dart';

import 'fixtures.dart';

class ThemeStore extends DiaryStore {
  ThemeStore()
    : super(Directory('unused-theme-memory-fixture'), FakeLegacy({}));
  DiaryState current = DiaryState(
    settings: DiarySettings({
      'scoreInputMethod': 'manual',
      'contentInputMethod': 'manual',
      'selectedCharacterId': 'miria',
      'futureSetting': 'keep',
    }),
    entries: {'2026-12-16': diary()},
  );
  bool fail = false;
  Completer<void>? saving;
  @override
  DiaryState get state => current;
  @override
  Future<DiaryState> open() async => current;
  @override
  Future<DiaryState> updateSettings(
    Map<String, dynamic> Function(DiarySettings) change,
  ) async {
    await saving?.future;
    if (fail) throw StateError('fixture write failure');
    return current = current.copy(
      settings: DiarySettings({
        ...current.settings.stored,
        ...change(current.settings),
      }),
    );
  }

  @override
  Future<DiaryState> saveDraft(Map<String, dynamic> draft) async =>
      current = current.copy(draft: draft);
}

class PreviewAds extends DiaryAds {
  PreviewAds(super.store);
  @override
  Future<bool> initialize() async => false;
}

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
      final bytes = await File(font.path).readAsBytes();
      for (final family in ['Roboto', 'Ahem']) {
        await (FontLoader(
          family,
        )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
      }
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });

  test('all 29 ids labels premium flags dark flags and palette colours match the source', () async {
    final reference = jsonMap(
      jsonDecode(
        await File('test/fixtures/theme_reference.json').readAsString(),
      ),
    );
    final rows = reference['themes'] as List;
    expect(rows.length, UiThemeKind.values.length);
    expect(UiThemeKind.values.where((k) => !k.premium).length, 4);
    expect(UiThemeKind.values.where((k) => k.premium).length, 25);
    for (var i = 0; i < rows.length; i++) {
      final kind = UiThemeKind.values[i];
      final r = rows[i];
      expect(
        [kind.name, kind.label, kind.premium, kind.isDark],
        [r['id'], r['label'], r['premium'], r['dark']],
      );
      expect(themeBases[kind], r['baseColors']);
      final theme = DiaryTheme.forKind(kind), scheme = theme.colorScheme;
      expect(
        theme.scaffoldBackgroundColor.toARGB32(),
        (r['baseColors'] as List).first,
      );
      expect(
        uiContrast(scheme.onSurface, scheme.surface),
        greaterThanOrEqualTo(4.5),
        reason: kind.name,
      );
      expect(
        uiContrast(scheme.onSurface, scheme.surfaceContainerLow),
        greaterThanOrEqualTo(4.5),
        reason: kind.name,
      );
      expect(
        uiContrast(scheme.onPrimary, scheme.primary),
        greaterThanOrEqualTo(4.5),
        reason: kind.name,
      );
      expect(
        uiContrast(scheme.onPrimaryContainer, scheme.primaryContainer),
        greaterThanOrEqualTo(4.5),
        reason: kind.name,
      );
    }
    expect(themeSwatchColours(UiThemeKind.mint).map((c) => c.toARGB32()), [
      0xfff5f4ef,
      0xffeff5f2,
      0xff006a61,
      0xff9ef2e5,
    ]);
    expect(
      DiaryTheme.forKind(null).scaffoldBackgroundColor,
      DiaryTheme.background,
    );
    expect(DiaryTheme.effectiveKind(UiThemeKind.purple), isNull);
  });

  test('unknown theme data never blocks diary loading and is preserved until explicit selection', () {
    for (final raw in [
      42,
      {'version': 2, 'kind': 'future', 'extra': 5},
      {'version': 1, 'kind': 'future'},
      {'version': 1.0, 'kind': 'blue'},
    ]) {
      final settings = DiarySettings({'uiTheme': raw, 'futureField': true});
      expect(settings.uiTheme, isNull);
      expect(settings.hasSupportedUiTheme, isFalse);
      expect(settings.stored['uiTheme'], raw);
      expect(settings.stored['futureField'], true);
    }
    expect(
      uiThemeUpdate({
        'version': 1,
        'kind': 'mint',
        'extra': 5,
      }, UiThemeKind.blue),
      {'version': 1, 'kind': 'blue', 'extra': 5},
    );
  });

  test('persist and reopen theme through real atomic store while keeping legacy diary drafts and unknown fields', () async {
    final dir = await Directory.systemTemp.createTemp('diary-theme-store-');
    try {
      final legacy = FakeLegacy(oldFixture());
      final store = DiaryStore(dir, legacy);
      await store.open();
      await store.saveDraft({
        'targetDate': '2026-12-17',
        'content': '保持',
        'score': '80',
        'phase': 'content',
        'characterId': 'miria',
      });
      final before = store.state;
      await store.updateSettings(
        (s) => {
          'uiTheme': uiThemeUpdate(s.fields['uiTheme'], UiThemeKind.dark),
        },
      );
      final reader = FakeLegacy({});
      final reopened = await DiaryStore(dir, reader).open();
      expect(reader.reads, 0);
      expect(reopened.settings.uiTheme, UiThemeKind.dark);
      expect(
        reopened.entries['2026-12-16']!.fields,
        before.entries['2026-12-16']!.fields,
      );
      expect(reopened.drafts, before.drafts);
      expect(reopened.legacyRaw, before.legacyRaw);
      expect(reopened.settings.stored['futureSetting'], '保持');
      expect(reopened.settings.unlocked, before.settings.unlocked);
      expect(reopened.settings.selected, before.settings.selected);
    } finally {
      await dir.delete(recursive: true);
    }
  });

  Future<void> mount(
    WidgetTester tester,
    ThemeStore store, {
    Size size = const Size(390, 844),
    double scale = 1,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 24, bottom: 34);
    tester.view.viewPadding = const FakeViewPadding(top: 24, bottom: 34);
    tester.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const ValueKey('theme-test-screen'),
        child: DiaryApp(
          clock: eveningClock,
          store: store,
          catalog: catalog,
          ads: PreviewAds(store),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> openThemes(WidgetTester tester) async {
    await tester.tap(find.text('設定').last);
    await tester.pumpAndSettle();
    for (var i = 0; i < 10 && find.text('カラーテーマ').evaluate().isEmpty; i++) {
      await tester.tap(find.byTooltip('次のページ'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('カラーテーマ'));
    await tester.pumpAndSettle();
  }

  Future<void> select(WidgetTester tester, String kind) async {
    final finder = find.byKey(ValueKey('theme-$kind'));
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Color rootBackground(WidgetTester tester) =>
      Theme.of(tester.element(find.byType(DiaryShell, skipOffstage: false)))
          .scaffoldBackgroundColor;

  testWidgets('preview cancel save and failure leave root and data coherent', (
    tester,
  ) async {
    final store = ThemeStore();
    await mount(tester, store);
    final shellState = tester.state(find.byType(DiaryShell));
    await openThemes(tester);
    await select(tester, 'blue');
    expect(rootBackground(tester), const Color(0xfff0f5fa));
    expect(store.state.settings.uiTheme, isNull);
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(store.state.settings.uiTheme, isNull);
    expect(rootBackground(tester), DiaryTheme.background);
    for (var i = 0; i < 10 && find.text('カラーテーマ').evaluate().isEmpty; i++) {
      await tester.tap(find.byTooltip('次のページ'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('カラーテーマ'));
    await tester.pumpAndSettle();
    await select(tester, 'blue');
    store.fail = true;
    await tester.tap(find.byKey(const ValueKey('theme-save')));
    await tester.pumpAndSettle();
    expect(find.text('配色を保存できませんでした\nもう一度お試しください'), findsOneWidget);
    expect(rootBackground(tester), const Color(0xfff0f5fa));
    expect(store.state.settings.uiTheme, isNull);
    store.fail = false;
    await tester.tap(find.byKey(const ValueKey('theme-save')));
    await tester.pumpAndSettle();
    expect(store.state.settings.uiTheme, UiThemeKind.blue);
    expect(rootBackground(tester), const Color(0xfff0f5fa));
    expect(identical(tester.state(find.byType(DiaryShell)), shellState), true);
    expect(store.state.settings.stored['futureSetting'], 'keep');
    expect(store.state.entries.length, 1);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final small in [false, true]) {
    testWidgets(
      'theme offer retains draft and offset until explicit selection small=$small',
      (t) async {
        final store = ThemeStore();
        await mount(
          t,
          store,
          size: small ? const Size(320, 568) : const Size(390, 844),
          scale: small ? 1.6 : 1,
        );
        await openThemes(t);
        await select(t, 'blue');
        final old = jsonEncode(store.state.toJson());
        final preview = rootBackground(t);
        final tile = find.byKey(const ValueKey('theme-navy'));
        await Scrollable.ensureVisible(t.element(tile), alignment: .5);
        await t.pumpAndSettle();
        final rect = t.getRect(tile);
        final panel = t.state(find.byType(ThemeSelectionPage));
        for (final action in ['close', 'back', 'join']) {
          await t.tap(tile);
          await t.pumpAndSettle();
          expect(
            find.descendant(
              of: find.byType(AlertDialog),
              matching: find.text('カラーテーマ'),
            ),
            findsOneWidget,
          );
          expect(find.text('プレミアムプランの特典です'), findsOneWidget);
          expect(rootBackground(t), preview);
          expect(jsonEncode(store.state.toJson()), old);
          if (action == 'close') {
            final dir = Platform.environment['THEME_OFFER_QA'];
            if (dir != null) {
              final boundary = t.renderObject<RenderRepaintBoundary>(
                find.byKey(const ValueKey('theme-test-screen')),
              );
              await t.runAsync(() async {
                final image = await boundary.toImage(pixelRatio: 2);
                final bytes = await image.toByteData(
                  format: ui.ImageByteFormat.png,
                );
                await File('$dir/${small ? "small" : "standard"}.png')
                    .writeAsBytes(bytes!.buffer.asUint8List());
                image.dispose();
              });
            }
            await t.tap(find.text('閉じる'));
          } else {
            await t.tap(find.text('プレミアムプランに加入する'));
            await t.pumpAndSettle();
            final toggle = find.byKey(const ValueKey('premium-test-switch'));
            expect(toggle, findsNothing);
            expect(jsonEncode(store.state.toJson()), old);
            if (action == 'back') {
              await t.binding.handlePopRoute();
            } else {
              await verifiedMembership();
              await t.pumpAndSettle();
              await t.tap(find.byType(BackButton));
            }
          }
          await t.pumpAndSettle();
          expect(t.state(find.byType(ThemeSelectionPage)), same(panel));
          expect(t.getRect(tile), rect);
          expect(rootBackground(t), preview);
          expect(store.state.settings.uiTheme, isNull);
          expect(t.takeException(), isNull);
        }
        await t.tap(tile);
        await t.pumpAndSettle();
        expect(find.byType(AlertDialog), findsNothing);
        expect(rootBackground(t), isNot(preview));
        await t.tap(find.text('決定'));
        await t.pumpAndSettle();
        expect(store.state.settings.uiTheme, UiThemeKind.navy);
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'locked colours offer the plan without preview and unchanged confirmation preserves unknown data',
    (tester) async {
      final store = ThemeStore();
      const raw = {'version': 99, 'kind': 'future'};
      await store.updateSettings((_) => {'uiTheme': raw});
      await mount(tester, store);
      await openThemes(tester);
      expect(find.text('点数入力'), findsNothing);
      expect(find.text('日記の入力方法'), findsNothing);
      expect(
        tester.getRect(find.byKey(const ValueKey('theme-panel'))).bottom,
        lessThan(
          tester.getRect(find.byKey(const ValueKey('diary-banner-slot'))).top,
        ),
      );
      for (final k in UiThemeKind.values.where((k) => k.premium)) {
        final option = find.byKey(ValueKey('theme-${k.name}'));
        expect(
          find.descendant(of: option, matching: find.byType(PremiumMark)),
          findsOneWidget,
        );
        await select(tester, k.name);
        expect(find.text('プレミアムプランの特典です'), findsOneWidget);
        await tester.tap(find.text('閉じる'));
        await tester.pumpAndSettle();
        expect(rootBackground(tester), DiaryTheme.background);
        expect(find.textContaining('プレビュー'), findsNothing);
        expect(find.textContaining('選択中'), findsNothing);
      }
      await tester.tap(find.text('決定'));
      await tester.pumpAndSettle();
      expect(store.state.settings.fields['uiTheme'], raw);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'root theme change retains an active editor route and its input',
    (tester) async {
      final store = ThemeStore();
      await mount(tester, store);
      final notify = tester
          .widget<DiaryShell>(find.byType(DiaryShell))
          .onSettingsChanged!;
      await tester.tap(find.text('今日の日記を書く'));
      await tester.pumpAndSettle();
      tester.widget<Slider>(find.byType(Slider)).onChanged!(88);
      await tester.pump();
      final editorState = tester.state(find.byType(DiaryEditor));
      await store.updateSettings(
        (s) => {
          'uiTheme': uiThemeUpdate(s.fields['uiTheme'], UiThemeKind.dark),
        },
      );
      notify();
      await tester.pumpAndSettle();
      expect(
        identical(tester.state(find.byType(DiaryEditor)), editorState),
        true,
      );
      expect(tester.widget<Slider>(find.byType(Slider)).value, 88.0);
      expect(
        Theme.of(tester.element(find.byType(DiaryEditor))).brightness,
        Brightness.dark,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'all free themes retain non-scroll home and ad navigation spacing on small enlarged viewport',
    (tester) async {
      for (final kind in UiThemeKind.values.where((k) => !k.premium)) {
        final store = ThemeStore();
        store.current = store.current.copy(
          settings: DiarySettings({
            ...store.state.settings.stored,
            'uiTheme': {'version': 1, 'kind': kind.name},
          }),
        );
        await mount(tester, store, size: const Size(320, 568), scale: 1.3);
        final home = find.byKey(const ValueKey('diary-home'));
        expect(
          find.descendant(of: home, matching: find.byType(Scrollable)),
          findsNothing,
        );
        expect(find.text('今日の日記を書く').hitTestable(), findsOneWidget);
        expect(
          tester.getRect(home).bottom,
          lessThanOrEqualTo(tester.getRect(find.byType(NavigationBar)).top),
        );
        final slot = tester.getRect(
          find.byKey(const ValueKey('diary-banner-slot')),
        );
        expect(
          slot.top - tester.getRect(find.byType(NavigationBar)).bottom,
          25,
        );
        expect(slot.height, 50);
        expect(
          tester.getSize(find.byKey(const ValueKey('home-portrait'))).height,
          greaterThan(24),
        );
        expect(tester.takeException(), isNull, reason: kind.name);
        await tester.pumpWidget(const SizedBox());
      }
    },
  );

  testWidgets('capture theme chooser and dark home from Flutter widgets', (
    tester,
  ) async {
    final directory = Platform.environment['THEMES_QA'];
    if (directory == null) return;
    Future<void> capture(String name) async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(const ValueKey('theme-test-screen')),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 1);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await File('$directory/$name.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
        image.dispose();
      });
    }

    final store = ThemeStore();
    await mount(tester, store);
    await tester.tap(find.text('設定').last);
    await tester.pumpAndSettle();
    await capture('settings');
    await tester.tap(find.text('カラーテーマ'));
    await tester.pumpAndSettle();
    await capture('theme-chooser');
    await select(tester, 'pink');
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const ValueKey('theme-pink'))),
      alignment: 0.1,
    );
    await tester.pumpAndSettle();
    await capture('theme-locked');
    await select(tester, 'dark');
    await tester.tap(find.byKey(const ValueKey('theme-save')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ホーム').last);
    await tester.pumpAndSettle();
    await capture('dark-home');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
