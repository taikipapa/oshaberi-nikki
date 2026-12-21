import 'dart:convert';

import 'package:oshaberi_nikki/services/diary_prompts.dart';
import 'package:oshaberi_nikki/data/backup_data.dart';

import 'fixtures.dart';

import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/ui/app.dart';

import 'theme_test.dart' show ThemeStore, PreviewAds;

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
      final bytes = ByteData.sublistView(await File(font.path).readAsBytes());
      for (final family in [
        'Roboto',
        'Ahem',
        'CupertinoSystemText',
        'CupertinoSystemDisplay',
        '.SF UI Text',
        '.SF UI Display',
      ]) {
        await (FontLoader(family)..addFont(Future.value(bytes))).load();
      }
    }
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  const copy = '今日の日記をまだ書いていないときに\nキャラクターがお知らせします';
  for (final small in [false, true]) {
    for (final enabled in [false, true]) {
      testWidgets(
        'measured iPhone 16 reminder preview small=$small enabled=$enabled',
        (t) async {
          debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
          addTearDown(() => debugDefaultTargetPlatformOverride = null);
          t.view.physicalSize = small
              ? const Size(960, 1704)
              : const Size(1179, 2556);
          t.view.devicePixelRatio = 3;
          t.view.padding = t.view.viewPadding = small
              ? const FakeViewPadding(top: 60)
              : const FakeViewPadding(top: 177, bottom: 102);
          addTearDown(t.view.reset);
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(
            promptChannel,
            (call) async => call.method != 'ready',
          );
          addTearDown(
            () => messenger.setMockMethodCallHandler(promptChannel, null),
          );
          final store = ThemeStore();
          await store.updateSettings((_) => {'dailyReminder': enabled});
          if (enabled && !small) {
            final entries = <String, DiaryEntry>{
              for (var i = 1; i <= 7; i++)
                '2026-12-0$i': DiaryEntry({
                  ...entryFields(date: '2026-12-0$i'),
                  'id': 'preview-$i',
                }),
            };
            store.current = store.current.copy(entries: entries);
            await store.updateSettings(
              (_) => {
                backupKey: {
                  'last': '2026-12-01',
                  'pendingDates': entries.keys.toList(),
                },
              },
            );
          }
          final out = Directory(Platform.environment['REMINDER_QA']!);
          await t.pumpWidget(
            RepaintBoundary(
              key: const ValueKey('capture'),
              child: DiaryApp(
                store: store,
                catalog: catalog,
                ads: PreviewAds(store),
              ),
            ),
          );
          await t.pumpAndSettle();
          await t.tap(find.text('設定').last);
          await t.pumpAndSettle();
          final nav = t.getRect(find.byType(NavigationBar));
          final slot = find.byKey(const ValueKey('diary-banner-slot'));
          final ad = t.getRect(slot);
          Future<void> capture(String kind) async {
            expect(t.getRect(find.byType(NavigationBar)), nav);
            expect(t.getRect(slot), ad);
            expect(t.takeException(), isNull);
            final boundary = t.renderObject<RenderRepaintBoundary>(
              find.byKey(const ValueKey('capture')),
            );
            await t.runAsync(() async {
              final image = await boundary.toImage(pixelRatio: 3);
              final data = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              await File('${out.path}/$kind-${enabled ? 'on' : 'off'}.png')
                  .writeAsBytes(data!.buffer.asUint8List());
              image.dispose();
            });
          }

          if (!small) await capture(enabled ? 'settings-seven' : 'settings');
          final row = find.byKey(const ValueKey('setting-notifications'));
          await t.ensureVisible(row);
          await t.pumpAndSettle();
          await t.tap(row);
          await t.pumpAndSettle();
          expect(
            t.getCenter(find.byKey(const ValueKey('bell'))).dy,
            closeTo(t.getCenter(find.text('日記の通知')).dy, .01),
          );
          expect(find.text(copy), findsOneWidget);
          expect(find.text('通知時刻'), findsOneWidget);
          expect(find.text('時間の選択'), findsNothing);
          expect(
            t.getBottomLeft(find.byKey(const ValueKey('reminder-time'))).dy,
            lessThanOrEqualTo(nav.top + .1),
          );
          await capture(small ? 'small' : 'inline');
          await t.pumpWidget(const SizedBox());
        },
      );
    }
  }
}
