import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:oshaberi_nikki/main.dart' as app;
import 'package:oshaberi_nikki/ui/app.dart';

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android native fixture editing and per-date draft restart', (
    tester,
  ) async {
    Future<void> settle() => tester.pumpAndSettle(
      const Duration(milliseconds: 100),
      EnginePhase.sendSemanticsUpdate,
      const Duration(seconds: 20),
    );
    Future<void> tap(String label) async {
      final target = find.text(label).last;
      await tester.ensureVisible(target);
      await tester.tap(target);
      await settle();
    }

    Future<void> reopenRoot() async {
      await tester.pumpWidget(const SizedBox());
      await app.main();
      await settle();
    }

    await app.main();
    await settle();
    expect(find.text('おしゃべり日記'), findsOneWidget);
    await binding.convertFlutterSurfaceToImage();
    await tester.pump();
    await tap('カレンダー');
    await tap('17');
    await tester.enterText(find.byType(TextField), '60');
    await tap('この点数で次へ');
    await tester.enterText(find.byType(TextField), '別の日の書きかけ😊');
    await tap('日記を確認する');
    final reaction = tester
        .widget<SpeechBubble>(find.byType(SpeechBubble))
        .text;
    await reopenRoot();
    await tap('続きを書く');
    expect(find.text('日記の確認'), findsOneWidget);
    expect(find.text('別の日の書きかけ😊'), findsOneWidget);
    expect(
      tester.widget<SpeechBubble>(find.byType(SpeechBubble)).text,
      reaction,
    );
    await reopenRoot();
    await tap('カレンダー');
    await tap('16');
    await tap('日記を編集する');
    await tester.enterText(find.byType(TextField), '82');
    await tap('この点数で次へ');
    const body = 'Androidで編集を確認しました😊';
    await tester.enterText(find.byType(TextField), body);
    await tap('日記を確認する');
    await binding.takeScreenshot('android-confirm');
    await tap('戻って修正する');
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      body,
    );
    await tap('日記を確認する');
    await tap('この内容で保存する');
    expect(find.text('保存できました'), findsOneWidget);
    await tap('ホームへ戻る');
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      0,
    );
    expect(find.text('おしゃべり日記'), findsOneWidget);
    await binding.takeScreenshot('android-home');
    final root = await getApplicationSupportDirectory();
    final files =
        Directory('${root.path}/OshaberiFlutterV1')
            .listSync()
            .whereType<File>()
            .where((f) => RegExp(r'/state-\d{12}\.json$').hasMatch(f.path))
            .toList()
          ..sort((a, b) => a.path.compareTo(b.path));
    final envelope = jsonDecode(files.last.readAsStringSync()) as Map;
    final state = jsonDecode(envelope['payload'] as String) as Map;
    final entries = state['entries'] as Map;
    expect(entries.length, 2);
    expect(entries['2026-12-16']['content'], body);
    expect(entries['2026-12-16']['score'], 82);
    expect(entries['2026-12-16']['id'], 'android-owned-2026-12-16');
    expect(entries['2026-12-16']['createdAt'], '2026-12-15T12:00:00.000Z');
    expect((state['drafts'] as Map).keys, contains('2026-12-17'));
    expect((state['drafts'] as Map).keys, isNot(contains('2026-12-16')));
    binding.reportData ??= <String, dynamic>{};
    binding.reportData!['diary'] = {
      'revision': state['revision'],
      'entries': entries.length,
      'drafts': (state['drafts'] as Map).keys.toList(),
      'homeSelected': true,
    };
  }, timeout: const Timeout(Duration(minutes: 3)));
}
