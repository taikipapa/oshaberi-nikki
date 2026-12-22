import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/data/diary_store.dart';
import 'package:oshaberi_nikki/ui/app.dart';

import 'editor_test.dart' show MemoryStore, NoAds;

class ReadingStore extends MemoryStore {
  @override
  Future<DiaryState> resolveOrphan(
    String date,
    Map<String, dynamic> expected, {
    required bool recover,
  }) async {
    final drafts = {...current.drafts}..remove(date);
    if (recover) drafts[date] = {...expected, 'baseUpdatedAt': null};
    return current = current.copy(drafts: drafts);
  }

  int deletes = 0;
  bool conflict = false;
  String? deletedDate, deletedExpected;
  @override
  Future<DiaryState> delete(
    String date,
    String expectedUpdatedAt, {
    Map<String, dynamic>? expectedDraft,
  }) async {
    deletes++;
    deletedDate = date;
    deletedExpected = expectedUpdatedAt;
    if (conflict || state.entries[date]?.updatedAt != expectedUpdatedAt) {
      throw StateError('conflict');
    }
    final drafts = {...current.drafts}..remove(date);
    if (expectedDraft != null &&
        DiaryStore.modifiedDraft(current.entries[date]!, expectedDraft)) {
      drafts[date] = {...expectedDraft, 'baseUpdatedAt': null};
    }
    return current = current.copy(
      entries: {...current.entries}..remove(date),
      drafts: drafts,
    );
  }
}

void main() {
  late CharacterCatalog catalog;
  setUpAll(
    () async => catalog = CharacterCatalog(
      jsonMap(
        jsonDecode(await rootBundle.loadString('assets/characters.json')),
      ),
    ),
  );
  DiaryEntry entry(
    String date,
    int score, {
    String content = '保存した本文',
    String character = 'kaito',
  }) => DiaryEntry({
    'id': 'original-$date',
    'targetDate': date,
    'score': score,
    'content': content,
    'characterId': character,
    'characterComment': 'これは保存済みの長いコメントです。原文の句読点も残します。',
    'createdAt': '2026-12-01T00:00:00.000Z',
    'updatedAt': '2026-12-01T01:00:00.000Z',
    'unknown': {'keep': true},
  });
  Future<(ReadingStore, NoAds)> mount(
    WidgetTester t, {
    Size size = const Size(390, 844),
    double scale = 1,
    bool firstScoreOnly = false,
  }) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.textScaleFactorTestValue = scale;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    final store = ReadingStore();
    final today = targetDate(DateTime.now());
    store.current = store.current.copy(
      entries: {
        today: entry(
          today,
          50,
          content: List.generate(
            30,
            (i) => '原文$i 家族と話しました 👨‍👩‍👧‍👦\n',
          ).join(),
        ),
        for (final pair in [(1, 0), (2, 1), (3, 50), (4, 100)])
          dateKey(
            DateTime(DateTime.now().year, DateTime.now().month, pair.$1),
          ): entry(
            dateKey(
              DateTime(DateTime.now().year, DateTime.now().month, pair.$1),
            ),
            pair.$2,
            content: firstScoreOnly && pair.$1 == 1 ? '' : '保存した本文',
          ),
      },
      drafts: {
        '2026-11-01': {
          'targetDate': '2026-11-01',
          'content': '保護するdraft',
          'unknown': 123,
        },
      },
    );
    final ads = NoAds();
    await t.pumpWidget(DiaryApp(store: store, catalog: catalog, ads: ads));
    await t.pumpAndSettle();
    return (store, ads);
  }

  for (final recover in [true, false]) {
    testWidgets('orphan needs confirmation before recovery=$recover', (
      t,
    ) async {
      final (store, _) = await mount(t);
      final now = DateTime.now();
      final date = dateKey(DateTime(now.year, now.month, 1));
      final original = store.state.entries[date]!;
      store.current = store.current.copy(
        entries: {...store.state.entries}..remove(date),
        draft: {
          'baseUpdatedAt': original.updatedAt,
          'content': '前の下書き',
          'score': '55',
          'targetDate': date,
        },
      );
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      await tap(find.text('カレンダー').last);
      final day = find.byKey(ValueKey('calendar-date-$date'));
      await tap(day);
      const prompt = '削除した日記の下書きを使いますか？\n新しく書くとこの下書きは消えます';
      expect(find.text(prompt), findsOneWidget);
      expect(find.bySemanticsLabel(prompt), findsOneWidget);
      await tap(find.text('キャンセル'));
      expect(store.state.drafts[date]!['baseUpdatedAt'], original.updatedAt);
      await tap(day);
      await tap(find.text(recover ? '下書きを使う' : '新しく書く'));
      final editor = t.widget<DiaryEditor>(find.byType(DiaryEditor));
      expect(editor.restored?['baseUpdatedAt'], isNull);
      expect(editor.restored?['content'], recover ? '前の下書き' : null);
      await t.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
    'pencil back delete and re-entry do not restore the deleted diary',
    (t) async {
      final (store, _) = await mount(t);
      final now = DateTime.now();
      final date = dateKey(DateTime(now.year, now.month, 1));
      Future<void> tap(Finder f) async {
        await t.tap(f);
        await t.pumpAndSettle();
      }

      Future<void> key(String k) => tap(find.byKey(ValueKey(k)));
      Future<void> calendar() async {
        await tap(find.text('カレンダー').last);
        await key('calendar-date-$date');
      }

      await calendar();
      await key('view-edit');
      await key('editor-back');
      expect(
        store.state.drafts[date]!['baseUpdatedAt'],
        store.state.entries[date]!.updatedAt,
      );
      await calendar();
      await key('view-delete');
      const warning = 'この操作は元に戻せません';
      expect(find.text(warning), findsOneWidget);
      expect(find.bySemanticsLabel(warning), findsOneWidget);
      await tap(find.text('削除する'));
      expect(store.state.drafts.containsKey(date), false);
      await key('calendar-date-$date');
      expect(t.widget<DiaryEditor>(find.byType(DiaryEditor)).restored, isNull);
      await tap(find.text('この点数で次へ'));
      await key('skip-content');
      expect(store.expected, isNull);
      expect(store.attempts.single.content, '');
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Home reads exact entry using common result without management, write or idle return',
    (t) async {
      final (store, ads) = await mount(t);
      final before = jsonEncode(store.state.toJson());
      final portrait = t.getRect(find.byKey(const ValueKey('home-portrait')));
      final comment = t.getRect(find.byKey(const ValueKey('home-comment')));
      final footer = t.getRect(find.byType(NavigationBar));
      await t.tap(find.text('書いた日記を見る'));
      await t.pumpAndSettle();
      expect(find.byType(SavedDiaryView), findsOneWidget);
      final savedFace = find.byKey(const ValueKey('saved-portrait'));
      final savedLine = find.byKey(const ValueKey('saved-comment'));
      expect(t.widget<CharacterPortrait>(savedFace).aboveComment, isTrue);
      final face = t.widget<CharacterPortrait>(savedFace).expression;
      final message = t.widget<SpeechBubble>(savedLine).text;
      await t.pump(const Duration(milliseconds: 2100));
      expect(t.widget<CharacterPortrait>(savedFace).expression, face);
      expect(t.widget<SpeechBubble>(savedLine).text, message);
      final view = t.widget<SavedDiaryView>(find.byType(SavedDiaryView));
      expect(view.entry.id, 'original-${targetDate(DateTime.now())}');
      expect(
        t.widget<DiarySceneFrame>(find.byType(DiarySceneFrame)).character,
        'serina',
      );
      expect(
        t
            .widget<SpeechBubble>(find.byKey(const ValueKey('saved-comment')))
            .text,
        isIn(jsonMap(catalog.speech['serina'])['normalScoreReactions'] as List),
      );
      final firstReaction = view.message;
      t.element(find.byType(DiaryShell)).markNeedsBuild();
      await t.pump();
      expect(
        t.widget<SavedDiaryView>(find.byType(SavedDiaryView)).message,
        firstReaction,
      );
      expect(t.getRect(find.byKey(const ValueKey('saved-portrait'))), portrait);
      expect(t.getRect(find.byKey(const ValueKey('saved-comment'))), comment);
      expect(t.getRect(find.byType(NavigationBar)), footer);
      expect(find.byKey(const ValueKey('view-edit')), findsNothing);
      expect(find.byKey(const ValueKey('view-delete')), findsNothing);
      expect(view.onEdit, isNull);
      expect(view.onDelete, isNull);
      final frame = find.byKey(const ValueKey('result-content-frame'));
      expect(comment.top, portrait.bottom);
      expect(t.getRect(frame).top, comment.bottom + 10 + 48);
      expect(t.getSize(frame).height, 114);
      final full = view.entry.content;
      final body = find.byKey(const ValueKey('diary-body-text'));
      expect(t.widget<Text>(body).data, full);
      expect(find.byTooltip('次のページ'), findsNothing);
      final scroll = t
          .state<ScrollableState>(
            find.descendant(of: frame, matching: find.byType(Scrollable)),
          )
          .position;
      expect(scroll.maxScrollExtent, greaterThan(0));
      await t.drag(frame, const Offset(0, -70));
      await t.pumpAndSettle();
      expect(scroll.pixels, greaterThan(0));
      scroll.jumpTo(scroll.maxScrollExtent);
      await t.pump();
      expect(scroll.extentAfter, 0);
      expect(t.getRect(find.byKey(const ValueKey('saved-portrait'))), portrait);
      expect(t.getRect(find.byType(NavigationBar)), footer);
      await t.pump(const Duration(seconds: 10));
      expect(find.byType(SavedDiaryView), findsOneWidget);
      expect(store.attempts, isEmpty);
      expect(ads.returns, 0);
      expect(jsonEncode(store.state.toJson()), before);
      await t.tap(find.text('ホーム').last);
      await t.pumpAndSettle();
      expect(find.byType(SavedDiaryView), findsNothing);
      expect(find.byKey(const ValueKey('diary-home')), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Calendar grants icons only for its selected entry and cancel preserves data',
    (t) async {
      final (store, ads) = await mount(t, firstScoreOnly: true);
      final before = jsonEncode(store.state.toJson());
      await t.tap(find.text('カレンダー').last);
      await t.pumpAndSettle();
      final date = dateKey(
        DateTime(DateTime.now().year, DateTime.now().month, 1),
      );
      await t.tap(find.byKey(ValueKey('calendar-date-$date')));
      await t.pumpAndSettle();
      expect(
        t.widget<SavedDiaryView>(find.byType(SavedDiaryView)).entry.date,
        date,
      );
      final frame = find.byKey(const ValueKey('result-content-frame'));
      final bubble = t.getRect(find.byKey(const ValueKey('saved-comment')));
      final portrait = t.getRect(find.byKey(const ValueKey('saved-portrait')));
      expect(bubble.top, portrait.bottom);
      expect(t.getRect(frame).top, bubble.bottom + 10 + 48);
      expect(t.getSize(frame).height, 114);
      expect(
        t
            .widget<Text>(
              find.descendant(of: frame, matching: find.byType(Text)),
            )
            .data,
        '',
      );
      expect(find.text('0点'), findsOneWidget);
      final scene = t.widget<DiarySceneFrame>(find.byType(DiarySceneFrame));
      expect(scene.character, 'serina');
      expect(
        jsonMap(catalog.speech['serina'])['lowScoreReactions'],
        contains(scene.message),
      );
      expect(
        t
            .widget<CharacterPortrait>(
              find.byKey(const ValueKey('saved-portrait')),
            )
            .expression,
        'worry',
      );
      for (final key in ['view-edit', 'view-delete']) {
        expect(t.getSize(find.byKey(ValueKey(key))), const Size(48, 48));
      }
      final score = t.getCenter(find.byKey(const ValueKey('result-score'))).dx;
      expect(score, 195);
      await t.tap(find.byKey(const ValueKey('view-delete')));
      await t.pumpAndSettle();
      expect(find.text('日記を削除しますか？'), findsOneWidget);
      await t.tap(find.text('キャンセル'));
      await t.pumpAndSettle();
      expect(store.deletes, 0);
      expect(jsonEncode(store.state.toJson()), before);
      store.current = store.current.copy(
        settings: DiarySettings({
          ...store.state.settings.stored,
          'selectedCharacterId': 'miria',
        }),
      );
      await t.tap(find.text('ホーム').last);
      await t.pumpAndSettle();
      await t.tap(find.text('書いた日記を見る'));
      await t.pumpAndSettle();
      expect(find.byKey(const ValueKey('view-edit')), findsNothing);
      expect(find.byKey(const ValueKey('view-delete')), findsNothing);
      final current = t.widget<SavedDiaryView>(find.byType(SavedDiaryView));
      expect(current.character, 'miria');
      expect(
        jsonMap(catalog.speech['miria'])['normalScoreReactions'],
        contains(current.message),
      );
      expect(ads.returns, 0);
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets(
    'Calendar edit uses current character and preserves identity content and expected timestamp',
    (t) async {
      final (store, _) = await mount(t);
      final date = dateKey(
        DateTime(DateTime.now().year, DateTime.now().month, 1),
      );
      final original = store.state.entries[date]!;
      await t.tap(find.text('カレンダー').last);
      await t.pumpAndSettle();
      await t.tap(find.byKey(ValueKey('calendar-date-$date')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('view-edit')));
      await t.pumpAndSettle();
      final editor = t.widget<DiaryEditor>(find.byType(DiaryEditor));
      expect(editor.date, date);
      expect(editor.entry, original);
      expect(
        t.widget<DiarySceneFrame>(find.byType(DiarySceneFrame)).character,
        'serina',
      );
      await t.tap(find.text('この点数で次へ'));
      await t.pumpAndSettle();
      await t.tap(find.text('日記は書かない'));
      await t.pumpAndSettle();
      final saved = store.attempts.single;
      expect(saved.id, original.id);
      expect(saved.createdAt, original.createdAt);
      expect(saved.content, original.content);
      expect(saved.fields['unknown'], original.fields['unknown']);
      expect(store.expected, original.updatedAt);
      expect(store.state.drafts['2026-11-01']!['content'], '保護するdraft');
      await t.pumpWidget(const SizedBox());
    },
  );
  testWidgets('modified draft deletion warning is readable at enlarged text', (
    t,
  ) async {
    final (store, _) = await mount(t, size: const Size(320, 568), scale: 1.6);
    final now = DateTime.now();
    final date = dateKey(DateTime(now.year, now.month, 1));
    store.current = store.current.copy(
      draft: {
        'targetDate': date,
        'baseUpdatedAt': store.state.entries[date]!.updatedAt,
        'content': '編集中',
        'score': '55',
      },
    );
    await t.tap(find.text('カレンダー').last);
    await t.pumpAndSettle();
    await t.tap(find.byKey(ValueKey('calendar-date-$date')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('view-delete')));
    await t.pumpAndSettle();
    const warning = '編集中の下書きは残ります\n削除した日記は元に戻せません';
    expect(find.text(warning), findsOneWidget);
    expect(find.bySemanticsLabel(warning), findsOneWidget);
    expect(find.text('キャンセル').hitTestable(), findsOneWidget);
    expect(find.text('削除する').hitTestable(), findsOneWidget);
    expect(t.takeException(), isNull);
    await t.tap(find.text('キャンセル'));
    await t.pumpAndSettle();
    expect(store.deletes, 0);
    expect(store.state.drafts[date]!['content'], '編集中');
    await t.pumpWidget(const SizedBox());
  });

  testWidgets(
    'Calendar deletion conflict keeps original and passes selected date token',
    (t) async {
      final (store, _) = await mount(t);
      store.conflict = true;
      final before = jsonEncode(
        store.state.entries.map((k, v) => MapEntry(k, v.fields)),
      );
      final date = dateKey(
        DateTime(DateTime.now().year, DateTime.now().month, 1),
      );
      await t.tap(find.text('カレンダー').last);
      await t.pumpAndSettle();
      await t.tap(find.byKey(ValueKey('calendar-date-$date')));
      await t.pumpAndSettle();
      await t.tap(find.byKey(const ValueKey('view-delete')));
      await t.pumpAndSettle();
      await t.tap(find.text('削除する'));
      await t.pumpAndSettle();
      expect(store.deletedDate, date);
      expect(store.deletedExpected, store.state.entries[date]!.updatedAt);
      expect(
        jsonEncode(store.state.entries.map((k, v) => MapEntry(k, v.fields))),
        before,
      );
      expect(find.byType(SavedDiaryView), findsOneWidget);
      await t.pumpWidget(const SizedBox());
    },
  );
  for (final config in [
    (const Size(390, 844), 1.0),
    (const Size(320, 568), 1.3),
  ]) {
    testWidgets(
      'Calendar date alignment score suffix all days no list ${config.$1}',
      (t) async {
        final (store, _) = await mount(t, size: config.$1, scale: config.$2);
        final before = jsonEncode(store.state.toJson());
        await t.tap(find.text('カレンダー').last);
        await t.pumpAndSettle();
        expect(find.text('この月の日記一覧'), findsNothing);
        expect(find.byType(Scrollable), findsNothing);
        final month = DateTime(DateTime.now().year, DateTime.now().month);
        final tops = <double>[];
        for (var day = 1; day <= 5; day++) {
          final date = dateKey(DateTime(month.year, month.month, day));
          tops.add(t.getRect(find.byKey(ValueKey('calendar-date-$date'))).top);
        }
        expect(tops.toSet().length, 1);
        for (final pair in [(1, 0), (2, 1), (3, 50), (4, 100)]) {
          final date = dateKey(DateTime(month.year, month.month, pair.$1));
          expect(
            t.widget<Text>(find.byKey(ValueKey('calendar-score-$date'))).data,
            '${pair.$2}点',
          );
          expect(
            t.getRect(find.byKey(ValueKey('calendar-score-$date'))).width,
            lessThanOrEqualTo((config.$1.width - 16) / 7 + .01),
          );
        }
        final seen = <String>{};
        for (var page = 0; page < 10; page++) {
          for (final w in find.byType(Text).evaluate()) {
            final key = w.widget.key;
            if (key is ValueKey<String> &&
                key.value.startsWith('calendar-date-')) {
              seen.add(key.value);
            }
          }
          final next = find.byWidgetPredicate(
            (w) => w is IconButton && w.tooltip == '次のページ',
          );
          if (next.evaluate().isEmpty ||
              t.widget<IconButton>(next).onPressed == null) {
            break;
          }
          await t.tap(next);
          await t.pumpAndSettle();
        }
        expect(seen.length, DateTime(month.year, month.month + 1, 0).day);
        expect(t.takeException(), isNull);
        expect(jsonEncode(store.state.toJson()), before);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
}
