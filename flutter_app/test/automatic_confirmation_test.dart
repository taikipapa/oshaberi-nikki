import 'package:flutter_test/flutter_test.dart';
import 'package:oshaberi_nikki/data/backup_data.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/services/backup_service.dart';

import 'fixtures.dart';

import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/ui/backup_page.dart';
import 'package:oshaberi_nikki/ui/theme.dart';

void main() {
  test(
    'automatic summary counts entries only and rounds the full envelope',
    () {
      final entries = {
        '2026-12-16': diary(),
        '2026-12-17': DiaryEntry({
          ...entryFields(date: '2026-12-17'),
          'id': 'two',
        }),
      };
      for (final (bytes, label) in [
        (1024, '1KB'),
        (1025, '2KB'),
        (1048576, '1.0MB'),
        (1572864, '1.5MB'),
      ]) {
        final state = DiaryState(
          entries: entries,
          settings: DiarySettings({
            backupKey: {'bytes': bytes},
          }),
        );
        expect(estimate(state), '日記2件　約$label');
      }
      final legacy = DiaryState(entries: entries);
      expect(
        estimate(legacy),
        '日記2件　約${((backupBytes(legacy).length + 52) / 1024).ceil()}KB',
      );
    },
  );
  for (final size in [
    const Size(393, 852),
    const Size(375, 812),
    const Size(320, 568),
  ]) {
    for (final scale in [1.0, 1.6, 2.0]) {
      testWidgets(
        'automatic backup left skip and right confirm $size scale=$scale',
        (t) async {
          t.view.devicePixelRatio = 1;
          t.view.physicalSize = size;
          t.platformDispatcher.textScaleFactorTestValue = scale;
          addTearDown(t.view.resetPhysicalSize);
          addTearDown(t.view.resetDevicePixelRatio);
          addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
          bool? result;
          var saveNotice = '';
          await t.pumpWidget(
            MaterialApp(
              theme: DiaryTheme.light,
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () async {
                      result = await showDialog<bool>(
                        context: context,
                        builder: (c) => automaticBackupDialog(
                          c,
                          '日記123件　約10KB',
                          saveNotice,
                          (value) => Navigator.pop(c, value),
                        ),
                      );
                    },
                    child: const Text('開始'),
                  ),
                ),
              ),
            ),
          );
          for (final save in [false, true]) {
            result = null;
            saveNotice = save ? 'パスワード保護はオフです\nファイルを持つ人が内容を読めます' : '';
            await t.tap(find.text('開始'));
            await t.pumpAndSettle();
            final skip = find.text('今回はしない'), yes = find.text('バックアップする');
            final l = t.getRect(skip), r = t.getRect(yes);
            final card = t.getRect(
              find.byWidgetPredicate(
                (w) => w is Material && w.type == MaterialType.card,
              ),
            );
            final button = t.getRect(
              find.ancestor(of: yes, matching: find.byType(FilledButton)).first,
            );
            expect(l.center.dx, closeTo((card.left + button.left) / 2, 0.01));
            expect(l.center.dy, closeTo(r.center.dy, 0.01));
            final title = find.text('自動バックアップ');
            expect(t.getCenter(title).dx, closeTo(card.center.dx, 0.01));
            expect(t.widget<Text>(title).textAlign, TextAlign.center);
            final summary = find.text('日記123件　約10KB');
            expect(t.widget<Text>(summary).maxLines, 1);
            expect(t.getCenter(summary).dx, closeTo(card.center.dx, 0.01));
            expect(find.textContaining(RegExp('下書き|目安|通信状況')), findsNothing);
            if (save) expect(find.text(saveNotice), findsOneWidget);
            expect(l.overlaps(r), isFalse);
            expect(skip.hitTestable(), findsOneWidget);
            expect(yes.hitTestable(), findsOneWidget);
            expect(t.takeException(), isNull);
            await t.tap(save ? yes : skip);
            await t.pumpAndSettle();
            expect(result, save);
          }
        },
      );
    }
  }
}
