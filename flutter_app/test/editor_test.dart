import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/data/diary_store.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/services/ads.dart';
import 'package:oshaberi_nikki/ui/app.dart';

import 'fixtures.dart';

import 'package:oshaberi_nikki/data/migration.dart';

class NoAds implements AdsGateway {
  int returns = 0;
  void Function()? cover;
  Completer<void>? returning;
  @override
  Future<bool> reward({bool Function()? canPresent}) async => false;
  @override
  Future<void> preloadInterstitial() async {}
  @override
  Future<void> beforeResult({
    bool Function()? canPresent,
    void Function()? onCovered,
  }) async {
    returns++;
    cover = onCovered;
    await returning?.future;
  }

  @override
  void dispose() {}
}

class MemoryStore extends DiaryStore {
  MemoryStore() : super(Directory('unused-ui-fixture'), FakeLegacy({}));
  DiaryState current = LegacyMigration.convert(oldFixture()).copy(revision: 1);
  bool fail = false;
  int draftWrites = 0;
  String? expected;
  final attempts = <DiaryEntry>[];
  Completer<void>? saving;
  @override
  DiaryState get state => current;
  @override
  Future<DiaryState> open() async => current;
  @override
  Future<DiaryState> saveDraft(Map<String, dynamic> draft) async {
    draftWrites++;
    return current = current.copy(draft: draft);
  }

  @override
  Future<DiaryState> updateSettings(
    Map<String, dynamic> Function(DiarySettings) change,
  ) async => current = current.copy(
    settings: DiarySettings({
      ...current.settings.stored,
      ...change(current.settings),
    }),
  );
  @override
  Future<DiaryState> save(
    DiaryEntry entry, {
    String? expectedUpdatedAt,
    DiarySettings Function(DiarySettings)? recordUsage,
  }) async {
    attempts.add(entry);
    expected = expectedUpdatedAt;
    await saving?.future;
    if (fail) throw StateError('disk full');
    return current = current.copy(
      settings: recordUsage?.call(current.settings),
      entries: {...current.entries, entry.date: entry},
      drafts: {...current.drafts}..remove(entry.date),
    );
  }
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
  });
  Future<void> mount(
    WidgetTester t,
    MemoryStore store, {
    DiaryEntry? entry,
  }) async {
    t.view.physicalSize = const Size(390, 844);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    await t.pumpWidget(
      MaterialApp(
        home: DiaryEditor(
          store: store,
          catalog: catalog,
          ads: NoAds(),
          date: entry?.date ?? '2026-12-14',
          entry: entry,
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> click(WidgetTester t, String text) async {
    await t.tap(find.text(text));
    await t.pumpAndSettle();
  }

  testWidgets(
    'new score is provisional until accepted; zero and boundaries are valid',
    (t) async {
      final store = MemoryStore();
      await mount(t, store);
      expect(find.byType(TextField), findsNothing);
      expect(find.byTooltip('話して入力'), findsNothing);
      await t.pump(const Duration(seconds: 1));
      expect(store.state.drafts.containsKey('2026-12-14'), false);
      final slider = t.widget<Slider>(find.byType(Slider));
      expect(slider.divisions, 100);
      slider.onChanged!(0);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(store.draftWrites, 0);
      expect(
        t
            .widget<IconButton>(find.byKey(const ValueKey('score-minus')))
            .onPressed,
        isNull,
      );
      t.widget<Slider>(find.byType(Slider)).onChanged!(100);
      await t.pump();
      expect(
        t
            .widget<IconButton>(find.byKey(const ValueKey('score-plus')))
            .onPressed,
        isNull,
      );
      await t.tap(find.byKey(const ValueKey('score-minus')));
      await t.pump();
      expect(find.text('99点'), findsOneWidget);
      await click(t, 'この点数で次へ');
      expect(store.draftWrites, 0);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'explicit next accepts displayed 50 without altering legacy method settings',
    (t) async {
      final store = MemoryStore();
      final method = store.state.settings.stored['scoreInputMethod'];
      await mount(t, store);
      await click(t, 'この点数で次へ');
      expect(store.draftWrites, 0);
      expect(store.state.settings.stored['scoreInputMethod'], method);
      expect(store.state.settings.usageDays('serina'), 0);
      await click(t, '日記は書かない');
      expect(store.state.settings.usageDays('serina'), 1);
      expect(store.state.entries['2026-12-14']!.content, '');
      await t.pumpWidget(const SizedBox());
    },
  );

  testWidgets('audit changed score after failed save', (t) async {
    final store = MemoryStore();
    await mount(t, store);
    t.widget<Slider>(find.byType(Slider)).onChanged!(22);
    await t.pump();
    await click(t, 'この点数で次へ');
    store.fail = true;
    await click(t, '日記は書かない');
    expect(find.text('もう一度保存する'), findsOneWidget);
    for (int i = 0; i < 2; i++) {
      await t.tap(find.byKey(const ValueKey('editor-back')));
      await t.pumpAndSettle();
    }
    t.widget<Slider>(find.byType(Slider)).onChanged!(88);
    await t.pump();
    await click(t, 'この点数で次へ');
    store.fail = false;
    await click(t, '日記は書かない');
    final saved = store.state.entries['2026-12-14']!;
    expect(store.attempts.first.score, 22);
    await t.pumpWidget(const SizedBox());
    expect(saved.score, 88);
  });
  testWidgets('revised text replaces the failed save candidate', (t) async {
    final store = MemoryStore();
    await mount(t, store);
    await click(t, 'この点数で次へ');
    for (final text in ['最初', '修正後']) {
      store.fail = text == '最初';
      await click(t, '手入力');
      await t.enterText(find.byKey(const ValueKey('modal-input')), text);
      await click(t, 'OK');
      if (store.fail) {
        await t.tap(find.byKey(const ValueKey('editor-back')));
        await t.pumpAndSettle();
      }
    }
    expect(store.state.entries['2026-12-14']!.content, '修正後');
    await t.pumpWidget(const SizedBox());
  });
  testWidgets(
    'existing entry beats a legacy draft and retry preserves text and identity',
    (t) async {
      final store = MemoryStore();
      final old = store.state.entries.values.single;
      final draft = <String, dynamic>{
        'targetDate': old.date,
        'score': '０点',
        'content': '保持する本文\n末尾も残す\n',
        'phase': 'confirm',
        'characterId': 'miria',
        'characterComment': '保持する反応',
        'reactionScore': 0,
        'baseUpdatedAt': old.updatedAt,
      };
      store.current = store.current.copy(drafts: {old.date: draft});
      await mount(t, store, entry: old);
      expect(t.widget<Slider>(find.byType(Slider)).value, old.score);
      t.widget<Slider>(find.byType(Slider)).onChanged!(0);
      await t.pump();
      await click(t, 'この点数で次へ');
      expect(store.draftWrites, 0);
      store.fail = true;
      await click(t, '日記は書かない');
      expect(find.text('もう一度保存する'), findsOneWidget);
      expect(store.state.settings.usageDays('serina'), 0);
      await t.pump(const Duration(seconds: 4));
      expect(store.state.entries[old.date]!.content, old.content);
      store.fail = false;
      await click(t, 'もう一度保存する');
      expect(store.state.settings.usageDays('serina'), 1);
      expect(store.state.settings.usageDays('miria'), 0);
      final saved = store.state.entries[old.date]!;
      expect(identical(store.attempts[0], store.attempts[1]), true);
      expect(saved.content, old.content);
      expect(saved.score, 0);
      expect(saved.id, old.id);
      expect(saved.createdAt, old.createdAt);
      expect(saved.fields['futureField'], old.fields['futureField']);
      expect(saved.fields.containsKey('characterComment'), isFalse);
      final result = t.widget<DiarySceneFrame>(find.byType(DiarySceneFrame));
      expect(result.character, 'serina');
      expect(
        jsonMap(catalog.speech['serina'])['lowScoreReactions'],
        contains(result.message),
      );
      expect(store.expected, old.updatedAt);
      expect(find.byKey(const ValueKey('editor-back')), findsNothing);
      expect(find.text('この内容で保存する'), findsNothing);
      await t.pumpWidget(const SizedBox());
    },
  );
}
