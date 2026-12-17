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
  String? expected;
  Completer<void>? saving;
  @override
  DiaryState get state => current;
  @override
  Future<DiaryState> open() async => current;
  @override
  Future<DiaryState> saveDraft(Map<String, dynamic> draft) async =>
      current = current.copy(draft: draft);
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
  testWidgets(
    'revise -> failed save -> retry preserves input and original identity',
    (tester) async {
      final store = MemoryStore();
      final catalog = CharacterCatalog(
        jsonMap(
          jsonDecode(
            (await tester.runAsync(
              () => rootBundle.loadString('assets/characters.json'),
            ))!,
          ),
        ),
      );
      tester.view.physicalSize = const Size(420, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final original = store.state.entries.values.single;
      await tester.pumpWidget(
        MaterialApp(
          home: DiaryEditor(
            store: store,
            catalog: catalog,
            ads: NoAds(),
            date: original.date,
            entry: original,
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final invalid in ['7.5', '-1', '1000']) {
        await tester.enterText(find.byType(TextField), invalid);
        await tester.ensureVisible(find.text('この点数で次へ'));
        await tester.tap(find.text('この点数で次へ'));
        await tester.pumpAndSettle();
        expect(find.text('今日の点数'), findsOneWidget);
        expect(
          tester.widget<TextField>(find.byType(TextField)).controller!.text,
          invalid,
        );
      }
      await tester.enterText(find.byType(TextField), '80');
      await tester.ensureVisible(find.text('この点数で次へ'));
      await tester.tap(find.text('この点数で次へ'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '修正した日記の本文');
      await tester.ensureVisible(find.text('日記を確認する'));
      await tester.tap(find.text('日記を確認する'));
      await tester.pumpAndSettle();
      expect(find.text('修正した日記の本文'), findsOneWidget);
      final fixedComment = tester
          .widget<SpeechBubble>(find.byType(SpeechBubble))
          .text;
      await tester.ensureVisible(find.text('戻って修正する'));
      await tester.tap(find.text('戻って修正する'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '修正した日記の本文',
      );
      await tester.ensureVisible(find.text('日記を確認する'));
      await tester.tap(find.text('日記を確認する'));
      await tester.pumpAndSettle();
      store.fail = true;
      await tester.ensureVisible(find.text('この内容で保存する'));
      await tester.tap(find.text('この内容で保存する'));
      await tester.pumpAndSettle();
      expect(store.state.entries[original.date]!.content, original.content);
      expect(find.text('修正した日記の本文'), findsOneWidget);
      store.fail = false;
      await tester.ensureVisible(find.text('この内容で保存する'));
      await tester.tap(find.text('この内容で保存する'));
      await tester.pumpAndSettle();
      final saved = store.state.entries[original.date]!;
      expect(store.expected, original.updatedAt);
      expect(saved.id, original.id);
      expect(saved.createdAt, original.createdAt);
      expect(saved.content, '修正した日記の本文');
      expect(saved.score, 80);
      expect(saved.comment, fixedComment);
      expect(saved.fields['futureField'], original.fields['futureField']);
      expect(store.state.draft, isNull);
      expect(find.text('保存できました'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );
  testWidgets(
    'editing an existing detail returns to the actual Home tab after saving',
    (tester) async {
      final store = MemoryStore();
      final date = targetDate(DateTime.now());
      final original = store.state.entries.values.single;
      store.current = store.current.copy(
        entries: {
          date: DiaryEntry({...original.fields, 'targetDate': date}),
        },
      );
      final source = await tester.runAsync(
        () => rootBundle.loadString('assets/characters.json'),
      );
      final catalog = CharacterCatalog(jsonMap(jsonDecode(source!)));
      tester.view.physicalSize = const Size(420, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        DiaryApp(store: store, catalog: catalog, ads: NoAds()),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('カレンダー'));
      await tester.pumpAndSettle();
      if (DateTime.parse(date).month != DateTime.now().month) {
        await tester.tap(find.byTooltip('前の月'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('${DateTime.parse(date).day}'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('日記を編集する'));
      await tester.tap(find.text('日記を編集する'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('この点数で次へ'));
      await tester.tap(find.text('この点数で次へ'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('日記を確認する'));
      await tester.tap(find.text('日記を確認する'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('この内容で保存する'));
      await tester.tap(find.text('この内容で保存する'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('ホームへ戻る'));
      await tester.tap(find.text('ホームへ戻る'));
      await tester.pumpAndSettle();
      expect(find.text('おしゃべり日記'), findsOneWidget);
      expect(find.text('書いた日記を見る'), findsOneWidget);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
      expect(find.text('日記を編集する'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );

  Future<CharacterCatalog> loadCatalog(WidgetTester tester) async =>
      CharacterCatalog(
        jsonMap(
          jsonDecode(
            (await tester.runAsync(
              () => rootBundle.loadString('assets/characters.json'),
            ))!,
          ),
        ),
      );
  Map<String, dynamic> restored(MemoryStore store, String phase) {
    final old = store.state.entries.values.single;
    return {
      'targetDate': old.date,
      'score': '80',
      'content': '保持する本文',
      'characterId': 'serina',
      'characterComment': '保持する反応',
      'reactionScore': 80,
      'baseUpdatedAt': old.updatedAt,
      'phase': phase,
    };
  }

  Future<void> openEditor(
    WidgetTester tester,
    MemoryStore store,
    CharacterCatalog catalog,
    Map<String, dynamic> draft,
  ) async {
    tester.view.physicalSize = const Size(420, 1000);
    tester.view.devicePixelRatio = 1;
    await tester.pumpWidget(
      MaterialApp(
        home: DiaryEditor(
          store: store,
          catalog: catalog,
          ads: NoAds(),
          date: draft['targetDate'] as String,
          entry: store.state.entries.values.single,
          restored: draft,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final phase in ['content', 'confirm']) {
    testWidgets('restore $phase without rerolling the same-score reaction', (
      tester,
    ) async {
      final store = MemoryStore();
      final catalog = await loadCatalog(tester);
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await openEditor(tester, store, catalog, restored(store, phase));
      expect(
        tester.widget<SpeechBubble>(find.byType(SpeechBubble)).text,
        '保持する反応',
      );
      if (phase == 'confirm') {
        expect(find.text('この内容で保存する'), findsOneWidget);
        await tester.ensureVisible(find.text('戻って修正する'));
        await tester.tap(find.text('戻って修正する'));
        await tester.pumpAndSettle();
      }
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '保持する本文',
      );
      await tester.ensureVisible(find.text('点数を修正する'));
      await tester.tap(find.text('点数を修正する'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('この点数で次へ'));
      await tester.tap(find.text('この点数で次へ'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SpeechBubble>(find.byType(SpeechBubble)).text,
        '保持する反応',
      );
      await tester.ensureVisible(find.text('点数を修正する'));
      await tester.tap(find.text('点数を修正する'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '20');
      await tester.ensureVisible(find.text('この点数で次へ'));
      await tester.tap(find.text('この点数で次へ'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SpeechBubble>(find.byType(SpeechBubble)).text,
        isNot('保持する反応'),
      );
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
    'background during saving cannot resurrect a stale draft or remove other dates',
    (tester) async {
      final store = MemoryStore();
      final catalog = await loadCatalog(tester);
      final draft = restored(store, 'confirm');
      store.current = store.current.copy(
        drafts: {
          draft['targetDate'] as String: draft,
          '2026-12-15': {'targetDate': '2026-12-15', 'content': '別の日'},
        },
      );
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await openEditor(tester, store, catalog, draft);
      store.saving = Completer<void>();
      await tester.ensureVisible(find.text('この内容で保存する'));
      await tester.tap(find.text('この内容で保存する'));
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      store.saving!.complete();
      await tester.pumpAndSettle();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      final reloaded = DiaryState.fromJson(
        jsonMap(jsonDecode(jsonEncode(store.state.toJson()))),
      );
      expect(reloaded.drafts.containsKey(draft['targetDate']), isFalse);
      expect(reloaded.drafts['2026-12-15']!['content'], '別の日');
      expect(reloaded.entries[draft['targetDate']]!.content, '保持する本文');
      expect(find.text('保存できました'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'permission-pending speech preserves the score in the persisted draft',
    (tester) async {
      final store = MemoryStore();
      final catalog = await loadCatalog(tester);
      final draft = restored(store, 'score');
      final permission = Completer<bool>();
      const channel = MethodChannel('com.daitaina.oshaberi/voice');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        channel,
        (call) async => call.method == 'start' ? permission.future : null,
      );
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await openEditor(tester, store, catalog, draft);
      await tester.ensureVisible(find.text('音声入力へ切り替える'));
      await tester.tap(find.text('音声入力へ切り替える'));
      await tester.pumpAndSettle();
      expect(store.state.settings.scoreInput, 'voice');
      expect(store.state.settings.contentInput, 'manual');
      await tester.ensureVisible(find.text('話して入力'));
      await tester.tap(find.text('話して入力'));
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      final reloaded = DiaryState.fromJson(
        jsonMap(jsonDecode(jsonEncode(store.state.toJson()))),
      );
      expect(reloaded.drafts[draft['targetDate']]!['score'], '80');
      expect(reloaded.settings.scoreInput, 'voice');
      expect(reloaded.settings.contentInput, 'manual');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      permission.complete(false);
      await tester.pumpAndSettle();
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '80',
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
}
