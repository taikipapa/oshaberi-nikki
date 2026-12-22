import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/ui/backup_page.dart';
import 'package:oshaberi_nikki/ui/theme.dart';

void main() {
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
          await t.pumpWidget(
            MaterialApp(
              theme: DiaryTheme.light,
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () async {
                      result = await confirmAutomaticBackup(
                        context,
                        'パスワード保護はオフです\\nファイルを持つ人が内容を読めます\\n日記123件・下書き3件\\n約10 KB・目安7秒\\n保存先や通信状況により時間がかかることがあります',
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
            await t.tap(find.text('開始'));
            await t.pumpAndSettle();
            final skip = find.text('今回はしない'), yes = find.text('バックアップする');
            final l = t.getRect(skip), r = t.getRect(yes);
            expect(l.left, lessThan(size.width * .25));
            expect(r.center.dx, greaterThan(size.width / 2));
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
