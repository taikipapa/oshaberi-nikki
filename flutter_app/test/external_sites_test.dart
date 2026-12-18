import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/ui/settings_support.dart';
import 'package:oshaberi_nikki/ui/theme_settings.dart';

import 'theme_test.dart' show ThemeStore;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.daitaina.oshaberi/links');
  const message = 'サイトに移動します。よろしいですか？';
  final calls = <MethodCall>[];
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  test('only the two published pages are wired on both platforms', () {
    const home =
        'https://daitaina-games-website.daitaina-games-website.workers.dev/apps/oshaberi-nikki/';
    const privacy = '${home}privacy/';
    expect(DiarySite.homepage.url, home);
    expect(DiarySite.privacy.url, privacy);
    for (final path in [
      'ios/Runner/AppDelegate.swift',
      'android/app/src/main/kotlin/com/daitaina/oshaberinikki/MainActivity.kt',
      '../tool/configure_native.py',
    ]) {
      final source = File(path).readAsStringSync();
      final urls = RegExp(r'https://[^"\s]+')
          .allMatches(source)
          .map((m) => m[0])
          .where((url) => url!.contains('/oshaberi-nikki/'))
          .toSet();
      expect(urls, {home, privacy}, reason: path);
    }
  });
  setUp(() {
    calls.clear();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });
  });
  tearDown(() => messenger.setMockMethodCallHandler(channel, null));
  Future<void> mount(WidgetTester t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DiarySettingsPage(
            store: ThemeStore(),
            onChange: () => fail('settings changed'),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> open(WidgetTester t, String name) async {
    final row = find.byKey(ValueKey('setting-$name'));
    await t.ensureVisible(row);
    await t.pumpAndSettle();
    await t.tap(row);
    await t.pumpAndSettle();
  }

  for (final entry in ['homepage', 'privacy', 'plan']) {
    testWidgets(
      '$entry requires confirmation, cancellation and back never launch',
      (t) async {
        t.view.physicalSize = const Size(320, 568);
        t.view.devicePixelRatio = 1;
        t.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(t.view.resetPhysicalSize);
        addTearDown(t.view.resetDevicePixelRatio);
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        await mount(t);
        if (entry == 'plan') {
          await open(t, 'premium');
          expect(find.byType(PremiumPlanPage), findsOneWidget);
          for (
            var i = 0;
            i < 8 && find.text('プライバシーポリシー').evaluate().isEmpty;
            i++
          ) {
            await t.tap(find.byTooltip('次のページ'));
            await t.pumpAndSettle();
          }
        }
        Future<void> show() async {
          if (entry == 'plan') {
            await t.tap(find.text('プライバシーポリシー'));
            await t.pumpAndSettle();
          } else {
            await open(t, entry);
          }
          expect(find.text(message), findsOneWidget);
          expect(calls, isEmpty);
        }

        await show();
        final cancel = find.widgetWithText(TextButton, 'キャンセル');
        final go = find.widgetWithText(TextButton, '移動');
        expect(t.getSize(cancel).width, t.getSize(go).width);
        for (final button in [cancel, go]) {
          expect(
            t.widget<TextButton>(button).style!.side!.resolve({}),
            BorderSide.none,
          );
        }
        await t.tap(cancel);
        await t.pumpAndSettle();
        await show();
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        await show();
        final point = t.getCenter(go);
        await t.tap(go);
        await t.tapAt(point);
        await t.pumpAndSettle();
        expect(calls.single.method, 'openWeb');
        expect(
          calls.single.arguments,
          entry == 'homepage' ? DiarySite.homepage.url : DiarySite.privacy.url,
        );
        expect(Uri.parse(calls.single.arguments as String).scheme, 'https');
        expect(find.text(message), findsNothing);
        expect(
          find.byType(entry == 'plan' ? PremiumPlanPage : DiarySettingsPage),
          findsOneWidget,
        );
      },
    );
  }
  testWidgets(
    'web lock spans pending launch and failure; email stays separate',
    (t) async {
      await mount(t);
      final done = Completer<bool>();
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'support') return true;
        if (calls.length > 1) throw PlatformException(code: 'unavailable');
        return done.future;
      });
      final context = t.element(find.byType(DiarySettingsPage));
      unawaited(confirmSite(context, DiarySite.privacy));
      await confirmSite(context, DiarySite.homepage);
      await t.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
      await t.tap(find.text('移動'));
      await t.pumpAndSettle();
      await confirmSite(context, DiarySite.homepage);
      expect(calls.length, 1);
      done.complete(false);
      await t.pumpAndSettle();
      expect(find.text('ブラウザを開けませんでした。'), findsOneWidget);
      await t.tap(find.text('閉じる'));
      await t.pumpAndSettle();
      await open(t, 'homepage');
      await t.tap(find.text('移動'));
      await t.pumpAndSettle();
      expect(find.text('ブラウザを開けませんでした。'), findsOneWidget);
      await t.tap(find.text('閉じる'));
      await t.pumpAndSettle();
      await open(t, 'contact');
      expect(calls.last.method, 'support');
      expect(find.text(message), findsNothing);
    },
  );
}
