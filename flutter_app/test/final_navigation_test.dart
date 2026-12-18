import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/domain/ui_theme.dart';
import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/ui/diary_navigation.dart';
import 'package:oshaberi_nikki/ui/theme.dart';

import 'editor_test.dart' show MemoryStore;
import 'home_editor_layout_test.dart' show FixedLayoutAds;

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
        (f) => f.path.contains(' W3.ttc') && f.path.contains('\u89d2'),
      );
      final bytes = await File(font.path).readAsBytes();
      await (FontLoader(
        'Roboto',
      )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    }
  });
  Future<MemoryStore> mount(
    WidgetTester t, {
    UiThemeKind? kind,
    Size size = const Size(320, 568),
    double scale = 1.3,
  }) async {
    final store = MemoryStore();
    store.current = store.current.copy(
      settings: DiarySettings({
        ...store.state.settings.stored,
        'selectedCharacterId': 'miria',
      }),
    );
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    t.view.padding = const FakeViewPadding(top: 24, bottom: 34);
    t.view.viewPadding = const FakeViewPadding(top: 24, bottom: 34);
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.view.resetPadding);
    addTearDown(t.view.resetViewPadding);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await t.pumpWidget(
      MaterialApp(
        theme: DiaryTheme.forKind(kind),
        locale: const Locale('ja'),
        supportedLocales: const [Locale('ja')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: DiaryShell(
          store: store,
          catalog: catalog,
          ads: FixedLayoutAds(store),
        ),
      ),
    );
    await t.pumpAndSettle();
    return store;
  }

  void inside(Rect outer, Rect inner) {
    expect(inner.left, greaterThanOrEqualTo(outer.left - .1));
    expect(inner.right, lessThanOrEqualTo(outer.right + .1));
    expect(inner.top, greaterThanOrEqualTo(outer.top - .1));
    expect(inner.bottom, lessThanOrEqualTo(outer.bottom + .1));
  }

  test('only the specified Miria candidates have literal line breaks and no punctuation', () {
    final m = jsonMap(catalog.speech['miria']);
    expect(
      m['askTodayScore'],
      contains(
        '\u4eca\u65e5\u4e00\u65e5\u3092\u70b9\u6570\u306b\u3059\u308b\u3068\u3057\u305f\u3089\n\u4f55\u70b9\u3067\u3057\u3087\u3046',
      ),
    );
    expect(
      m['normalScoreReactions'],
      contains(
        '\u4eca\u65e5\u306e\u6c17\u6301\u3061\u3092\n\u5c11\u3057\u6574\u7406\u3057\u3066\u307e\u3044\u308a\u307e\u3057\u3087\u3046',
      ),
    );
  });
  testWidgets(
    'all 30 themes keep selected surface icon and full label together at small enlarged width',
    (t) async {
      final semantics = t.ensureSemantics();

      for (final kind in <UiThemeKind?>[null, ...UiThemeKind.values]) {
        await mount(t, kind: kind);
        final footer = t.getRect(find.byType(NavigationBar));
        expect(footer.height, 80);
        for (var index = 0; index < 4; index++) {
          await t.tap(find.byKey(ValueKey('nav-action-$index')));
          await t.pumpAndSettle();
          expect(
            t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
            index,
          );
          final face = t.getRect(find.byKey(ValueKey('nav-surface-$index')));
          expect(face.width, 76);
          expect(face.height, 76);
          inside(face, t.getRect(find.byKey(ValueKey('nav-label-$index'))));
          expect(
            t.widget<Text>(find.byKey(ValueKey('nav-label-$index'))).data,
            DiaryNavigation.labels[index],
          );
          for (final icon
              in find
                  .descendant(
                    of: find.byKey(ValueKey('nav-surface-$index')),
                    matching: find.byType(Icon),
                  )
                  .evaluate()) {
            inside(face, t.getRect(find.byWidget(icon.widget)));
          }
          final node = t.getSemantics(
            find.byKey(ValueKey('nav-semantics-$index')),
          );
          expect(
            node.getSemanticsData().flagsCollection.isSelected,
            ui.Tristate.isTrue,
          );
          expect(t.takeException(), isNull);
        }
        final boy = t.getRect(find.byKey(const ValueKey('nav-boy'))),
            girl = t.getRect(find.byKey(const ValueKey('nav-girl')));
        expect(boy.size, girl.size);
        expect(girl.left - boy.right, 4);
        expect(
          (boy.left + girl.right) / 2,
          t.getCenter(find.byKey(const ValueKey('nav-surface-2'))).dx,
        );
        expect(t.getRect(find.byType(NavigationBar)), footer);
        expect(
          find.descendant(
            of: find.byKey(const ValueKey('diary-home')),
            matching: find.byType(Scrollable),
          ),
          findsNothing,
        );
        await t.pumpWidget(const SizedBox());
      }
      semantics.dispose();
    },
  );
  testWidgets(
    'bottom Home leaves editing through persisted draft and can resume it',
    (t) async {
      final store = await mount(t, size: const Size(390, 844), scale: 1);
      await t.tap(find.byKey(const ValueKey('home-write')));
      await t.pumpAndSettle();
      t.widget<Slider>(find.byType(Slider)).onChanged!(87);
      await t.pump();
      await t.tap(find.byKey(const ValueKey('nav-action-0')));
      await t.pumpAndSettle();
      expect(find.byType(DiaryEditor), findsNothing);
      expect(store.state.drafts[targetDate(DateTime.now())]!['score'], '87');
      await t.tap(find.byKey(const ValueKey('home-write')));
      await t.pumpAndSettle();
      expect(t.widget<Slider>(find.byType(Slider)).value, 87);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'calendar unrecorded selection keeps date and fixed scene through autosave',
    (t) async {
      final store = await mount(t, size: const Size(390, 844), scale: 1);
      final portrait = t.getRect(find.byKey(const ValueKey('home-portrait'))),
          bubble = t.getRect(find.byKey(const ValueKey('home-comment')));
      final date = dateKey(
        DateTime(DateTime.now().year, DateTime.now().month, 1),
      );
      await t.tap(find.byKey(const ValueKey('nav-action-1')));
      await t.pumpAndSettle();
      await t.tap(find.text('1'));
      await t.pumpAndSettle();
      expect(t.widget<DiaryEditor>(find.byType(DiaryEditor)).date, date);
      expect(
        t.getRect(find.byKey(const ValueKey('editor-portrait'))),
        portrait,
      );
      expect(t.getRect(find.byKey(const ValueKey('editor-comment'))), bubble);
      await t.tap(find.text('\u3053\u306e\u70b9\u6570\u3067\u6b21\u3078'));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('skip-content')));
      await t.pumpAndSettle();
      expect(store.state.entries[date]!.date, date);
      expect(find.byKey(const ValueKey('result-home')), findsNothing);
      expect(
        find.text('3\u79d2\u5f8c\u306b\u30db\u30fc\u30e0\u3078'),
        findsNothing,
      );
      await t.tap(find.byKey(const ValueKey('nav-action-0')));
      await t.pumpAndSettle();
      expect(find.byType(DiaryEditor), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('theme modal blocks background until cancelled', (t) async {
    await mount(t);
    final focus = find.descendant(
      of: find.byKey(const ValueKey('nav-action-3')),
      matching: find.byType(Focus),
    );
    ((t.state(focus.last) as dynamic).focusNode as FocusNode).requestFocus();
    await t.pump();
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.pumpAndSettle();
    expect(
      t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      3,
    );
    for (
      var i = 0;
      i < 10 && find.byKey(const ValueKey('setting-theme')).evaluate().isEmpty;
      i++
    ) {
      await t.tap(find.byTooltip('次のページ').last);
      await t.pumpAndSettle();
    }
    await t.tap(find.text('\u30ab\u30e9\u30fc\u30c6\u30fc\u30de'));
    await t.pumpAndSettle();
    await t.tapAt(const Offset(20, 80));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('theme-options')), findsOneWidget);
    await t.tap(find.text('キャンセル'));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('nav-action-0')));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('home-write')), findsOneWidget);
    expect(find.byKey(const ValueKey('theme-options')), findsNothing);
    await t.pumpWidget(const SizedBox());
  });
  for (final kind in [UiThemeKind.mint, UiThemeKind.dark]) {
    testWidgets('back remains muted and hittable in ${kind.name}', (t) async {
      await mount(t, kind: kind);
      await t.tap(find.byKey(const ValueKey('home-write')));
      await t.pumpAndSettle();
      final back = find.byKey(const ValueKey('editor-back'));
      expect(t.getSize(back), const Size(48, 48));
      expect(back.hitTestable(), findsOneWidget);
      final button = t.widget<IconButton>(back), context = t.element(back);
      expect(
        button.style!.foregroundColor!.resolve({}),
        DiaryTheme.colours(context).muted,
      );
      expect(button.tooltip, '\u623b\u308b');
      expect(t.getRect(back).top, 24);
      await t.pumpWidget(const SizedBox());
    });
  }
}
