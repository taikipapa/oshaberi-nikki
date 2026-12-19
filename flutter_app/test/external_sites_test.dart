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
  testWidgets('app info reflects installed iOS and Android builds', (t) async {
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    for (final value in ['1.0.3 (8)', '1.0.3 (18)', '1.2.0 (35)']) {
      messenger.setMockMethodCallHandler(channel, (call) async {
        expect(call.method, 'appVersion');
        return value;
      });
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(body: DiaryVersionLabel(key: ValueKey(value))),
        ),
      );
      await t.pumpAndSettle();
      expect(find.text('バージョン $value'), findsOneWidget);
    }
  });
  test('only the published pages are wired on both platforms', () {
    const home =
        'https://daitaina-games-website.daitaina-games-website.workers.dev/apps/oshaberi-nikki/';
    const privacy = '${home}privacy/';
    const contact = 'https://taikipapa.github.io/oshaberi-nikki/support.html';
    expect(DiarySite.contact.url, contact);
    expect(DiarySite.homepage.url, home);
    expect(DiarySite.privacy.url, privacy);
    for (final path in [
      'ios/Runner/AppDelegate.swift',
      'android/app/src/main/kotlin/com/daitaina/oshaberinikki/MainActivity.kt',
      '../tool/configure_native.py',
    ]) {
      final source = File(path).readAsStringSync();
      expect(source, isNot(contains('mailto:')), reason: path);
      final urls = RegExp(r'https://[^"\s]+')
          .allMatches(source)
          .map((m) => m[0])
          .where((url) => url!.contains('workers.dev/') || url == contact)
          .toSet();
      expect(urls, {home, privacy, contact}, reason: path);
    }
  });
  test('ad settings use public OS entry points and preserve Android fallback order', () {
    final ios = File('ios/Runner/AppDelegate.swift').readAsStringSync();
    expect(ios, contains('UIApplication.openSettingsURLString'));
    final android = File(
      'android/app/src/main/kotlin/com/daitaina/oshaberinikki/MainActivity.kt',
    ).readAsStringSync();
    final manifest = File('android/app/src/main/AndroidManifest.xml')
        .readAsStringSync();
    final actions = [
      'android.adservices.ui.SETTINGS',
      'android.provider.Settings.ACTION_PRIVACY_SETTINGS',
      'android.provider.Settings.ACTION_SETTINGS',
    ];
    var previous = -1;
    for (final action in actions) {
      final index = android.indexOf(action);
      expect(index, greaterThan(previous));
      previous = index;
      expect(
        manifest,
        contains(
          action.replaceFirst(
            'android.provider.Settings.ACTION_',
            'android.settings.',
          ),
        ),
      );
    }
    expect(android, contains('ApplicationInfo.FLAG_SYSTEM'));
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

  for (final entry in ['homepage', 'privacy', 'plan', 'contact']) {
    testWidgets(
      '$entry requires confirmation, cancel, outside and back never launch',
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
          expect(find.byTooltip('次のページ'), findsNothing);
          expect(find.text('プライバシーポリシー'), findsOneWidget);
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
        await t.tapAt(const Offset(4, 4));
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
        expect(calls.single.arguments, switch (entry) {
          'homepage' => DiarySite.homepage.url,
          'contact' => DiarySite.contact.url,
          _ => DiarySite.privacy.url,
        });
        expect(Uri.parse(calls.single.arguments as String).scheme, 'https');
        expect(find.text(message), findsNothing);
        expect(
          find.byType(entry == 'plan' ? PremiumPlanPage : DiarySettingsPage),
          findsOneWidget,
        );
      },
    );
  }
  testWidgets('web lock spans pending launch and failure including contact', (
    t,
  ) async {
    await mount(t);
    final done = Completer<bool>();
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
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
    await open(t, 'contact');
    await t.tap(find.text('移動'));
    await t.pumpAndSettle();
    expect(find.text('ブラウザを開けませんでした。'), findsOneWidget);
    await t.tap(find.text('閉じる'));
    await t.pumpAndSettle();
    expect(calls.last.method, 'openWeb');
    expect(calls.last.arguments, DiarySite.contact.url);
    expect(find.text(message), findsNothing);
  });
  for (final ios in [false, true]) {
    testWidgets(
      'OS settings require one explicit approval ios=$ios',
      (t) async {
        await mount(t);
        final prompt = ios ? '端末の設定に移動します。\nよろしいですか？' : '端末の設定に移動します。よろしいですか？';
        for (final stop in ['cancel', 'outside', 'back', 'open']) {
          await open(t, 'ad-privacy');
          expect(find.text(prompt), findsOneWidget);
          expect(
            ios ? find.text('トラッキング') : find.textContaining('検索'),
            findsOneWidget,
          );
          expect(
            find.byIcon(Icons.arrow_downward),
            ios ? findsOneWidget : findsNothing,
          );
          expect(calls, isEmpty);
          final cancel = find.widgetWithText(TextButton, 'キャンセル');
          final go = find.widgetWithText(TextButton, '移動');
          expect(t.getSize(cancel).width, t.getSize(go).width);
          switch (stop) {
            case 'cancel':
              await t.tap(cancel);
            case 'outside':
              await t.tapAt(const Offset(3, 3));
            case 'back':
              await t.binding.handlePopRoute();
            default:
              final at = t.getCenter(go);
              await t.tap(go);
              await t.tapAt(at);
          }
          await t.pumpAndSettle();
          expect(find.text(prompt), findsNothing);
        }
        expect(calls.single.method, 'openAdSettings');
        expect(calls.single.arguments, isNull);
        messenger.setMockMethodCallHandler(channel, (call) async => false);
        await open(t, 'ad-privacy');
        await t.tap(find.text('移動'));
        await t.pumpAndSettle();
        expect(find.textContaining('端末の設定を開けませんでした'), findsOneWidget);
        await t.tap(find.text('閉じる'));
        await t.pumpAndSettle();
      },
      variant: TargetPlatformVariant.only(
        ios ? TargetPlatform.iOS : TargetPlatform.android,
      ),
    );
  }
}
