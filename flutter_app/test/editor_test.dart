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
  @override
  DiaryState get state => current;
  @override
  Future<DiaryState> open() async => current;
  @override
  Future<DiaryState> saveDraft(Map<String, dynamic> draft) async =>
      current = current.copy(draft: draft);
  @override
  Future<DiaryState> save(DiaryEntry entry, {String? expectedUpdatedAt}) async {
    expected = expectedUpdatedAt;
    if (fail) throw StateError('disk full');
    return current = current.copy(
      entries: {...current.entries, entry.date: entry},
      clearDraft: true,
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
      for (final invalid in ['7.5','-1','1000']) {
        await tester.enterText(find.byType(TextField), invalid);
        await tester.ensureVisible(find.text('この点数で次へ'));
        await tester.tap(find.text('この点数で次へ')); await tester.pumpAndSettle();
        expect(find.text('今日の点数'), findsOneWidget);
        expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, invalid);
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
      final fixedComment = tester.widget<SpeechBubble>(find.byType(SpeechBubble)).text;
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
  testWidgets('editing an existing detail returns to the actual Home tab after saving', (tester) async {
    final store=MemoryStore();
    final date=targetDate(DateTime.now());
    final original=store.state.entries.values.single;
    store.current=store.current.copy(entries:{date:DiaryEntry({...original.fields,'targetDate':date})});
    final source=await tester.runAsync(() => rootBundle.loadString('assets/characters.json'));
    final catalog=CharacterCatalog(jsonMap(jsonDecode(source!)));
    tester.view.physicalSize=const Size(420,1000); tester.view.devicePixelRatio=1;
    addTearDown(tester.view.resetPhysicalSize); addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(DiaryApp(store:store,catalog:catalog,ads:NoAds())); await tester.pumpAndSettle();
    await tester.tap(find.text('カレンダー'));
    await tester.pumpAndSettle();
    if (DateTime.parse(date).month != DateTime.now().month) {
      await tester.tap(find.byTooltip('前の月')); await tester.pumpAndSettle();
    }
    await tester.tap(find.text('${DateTime.parse(date).day}')); await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('日記を編集する')); await tester.tap(find.text('日記を編集する')); await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('この点数で次へ')); await tester.tap(find.text('この点数で次へ')); await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('日記を確認する')); await tester.tap(find.text('日記を確認する')); await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('この内容で保存する')); await tester.tap(find.text('この内容で保存する')); await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('ホームへ戻る')); await tester.tap(find.text('ホームへ戻る')); await tester.pumpAndSettle();
    expect(find.text('おしゃべり日記'),findsOneWidget);
    expect(find.text('書いた日記を見る'),findsOneWidget);
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,0);
    expect(find.text('日記を編集する'),findsNothing);
    await tester.pumpWidget(const SizedBox());
  },timeout:const Timeout(Duration(seconds:30)));

}
