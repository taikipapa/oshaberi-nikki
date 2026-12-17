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
  @override
  Future<bool> reward() async => false;
  @override
  Future<void> preloadInterstitial() async {}
  @override
  Future<void> returnHome() async {}
  @override
  void dispose() {}
}

class MemoryStore extends DiaryStore {
  MemoryStore() : super(Directory('unused-ui-fixture'), FakeLegacy({}));
  DiaryState current = LegacyMigration.convert(oldFixture()).copy(revision: 1);
  bool fail = false;
  bool failDraft = false;
  String? expected;
  Completer<void>? saving;
  @override
  DiaryState get state => current;
  @override
  Future<DiaryState> open() async => current;
  @override
  Future<DiaryState> saveDraft(Map<String, dynamic> draft) async {
    if (failDraft) throw StateError('draft full');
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
  Future<DiaryState> save(DiaryEntry entry, {String? expectedUpdatedAt}) async {
    expected = expectedUpdatedAt;
    await saving?.future;
    if (fail) throw StateError('disk full');
    return current = current.copy(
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
    Map<String, dynamic>? draft,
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
          restored: draft,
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
      expect(store.state.drafts['2026-12-14']!['score'], '0');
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
      expect(store.state.drafts['2026-12-14']!['score'], '99');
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
      expect(store.state.drafts['2026-12-14']!['score'], '50');
      expect(store.state.settings.stored['scoreInputMethod'], method);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final phase in ['content', 'confirm']) {
    testWidgets(
      'restore $phase zero preserves content reaction unknown data and save identity',
      (t) async {
        final store = MemoryStore();
        final old = store.state.entries.values.single;
        final draft = <String, dynamic>{
          'score': '０点',
          'content': '保持する本文\n末尾も残す\n',
          'phase': phase,
          'characterId': 'miria',
          'characterComment': '保持する反応',
          'reactionScore': 0,
          'baseUpdatedAt': old.updatedAt,
        };
        await mount(t, store, draft: draft, entry: old);
        expect(
          t.widget<SpeechBubble>(find.byType(SpeechBubble)).text,
          '保持する反応',
        );
        if (phase == 'confirm') {
          await t.tap(find.byTooltip('戻って修正する'));
          await t.pumpAndSettle();
        }
        await t.tap(find.byTooltip('点数を修正する'));
        await t.pumpAndSettle();
        expect(find.text('0点'), findsOneWidget);
        await click(t, 'この点数で次へ');
        expect(
          t.widget<SpeechBubble>(find.byType(SpeechBubble)).text,
          '保持する反応',
        );
        await click(t, '確認する');
        store.fail = true;
        await click(t, 'この内容で保存する');
        expect(store.state.entries[old.date]!.content, old.content);
        store.fail = false;
        await click(t, 'この内容で保存する');
        final saved = store.state.entries[old.date]!;
        expect(saved.score, 0);
        expect(saved.content, draft['content']);
        expect(saved.id, old.id);
        expect(saved.createdAt, old.createdAt);
        expect(saved.fields['futureField'], old.fields['futureField']);
        expect(store.expected, old.updatedAt);
        expect(saved.comment, '保持する反応');
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets(
    'background during saving cannot resurrect a draft or remove another date',
    (t) async {
      final store = MemoryStore();
      final old = store.state.entries.values.single;
      final draft = <String, dynamic>{
        'score': '80',
        'content': '保持する本文',
        'phase': 'confirm',
        'baseUpdatedAt': old.updatedAt,
      };
      store.current = store.current.copy(
        drafts: {
          old.date: {...draft, 'targetDate': old.date},
          '2026-12-13': {'targetDate': '2026-12-13', 'content': '別日'},
        },
      );
      await mount(t, store, draft: draft, entry: old);
      store.saving = Completer<void>();
      await t.tap(find.text('この内容で保存する'));
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      store.saving!.complete();
      await t.pumpAndSettle();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(store.state.drafts.containsKey(old.date), false);
      expect(store.state.drafts['2026-12-13']!['content'], '別日');
      await t.pumpWidget(const SizedBox());
    },
  );
}
