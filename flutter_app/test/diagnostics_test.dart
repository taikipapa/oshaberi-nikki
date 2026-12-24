import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/services/diagnostic_digest.dart';
import 'package:oshaberi_nikki/services/diagnostics.dart';
import 'package:oshaberi_nikki/ui/diagnostic_dialog.dart';

const state = (
  att: Signal.denied,
  sdk: Signal.ready,
  banner: Signal.ready,
  interstitial: Signal.loading,
  rewarded: Signal.noInventory,
  subscription: Signal.free,
);
DiagnosticReport report() => DiagnosticReport(const [], state);

Future<void> launch(WidgetTester t, WidgetBuilder dialog) async {
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showDialog<void>(context: context, builder: dialog),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('open'));
  await t.pumpAndSettle();
}

Future<void> corner(
  WidgetTester t,
  int index, {
  int ms = 3000,
  bool move = false,
  bool cancel = false,
  bool multi = false,
}) async {
  final rect = t
      .getRect(find.byKey(const ValueKey('about-surface')))
      .deflate(12);
  final pos = [
    rect.topLeft,
    rect.bottomLeft,
    rect.bottomRight,
    rect.topRight,
  ][index];
  final g = await t.startGesture(pos);
  if (move) {
    await g.moveBy(const Offset(21, 0));
    await g.moveTo(pos);
  }
  if (multi) {
    final h = await t.startGesture(rect.center);
    await h.up();
  }
  await t.pump(Duration(milliseconds: ms));
  if (cancel) {
    await g.cancel();
  } else {
    await g.up();
  }
  await t.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('real artifact is digest only and comparison is exact', () {
    final random = Random.secure();
    final fixture = base64UrlEncode(
      List.generate(48, (_) => random.nextInt(256)),
    );
    final digest = sha256.convert(utf8.encode(fixture)).toString();
    expect(diagnosticDigest, matches(RegExp(r'^[a-f0-9]{64}$')));
    expect(matchesDiagnosticKey(fixture, digest), true);
    expect(matchesDiagnosticKey(fixture, diagnosticDigest), false);
    expect(matchesDiagnosticKey(' $fixture', digest), false);
    expect(matchesDiagnosticKey(fixture.substring(1), digest), false);
  });
  test(
    'only last 32 ad events in order, fresh instance never inherits them',
    () {
      final history = AdHistory();
      history.add(Area.sdk, Signal.failed);
      for (var i = 0; i < 10000; i++) {
        history.add(Area.banner, Signal.ready);
      }
      for (var i = 0; i < 32; i++) {
        history.add(Area.interstitial, Signal.sdkError, nativeCode: i);
      }
      final rows = history.snapshot();
      expect(rows.length, 32);
      expect(rows.map((r) => r.nativeCode), List.generate(32, (i) => i));
      expect(rows.every((r) => r.time.isUtc), true);
      history.add(Area.rewarded, Signal.shown);
      expect(rows.last.nativeCode, 31);
      expect(history.snapshot().first.nativeCode, 1);
      expect(AdHistory().snapshot(), isEmpty);
      expect(
        DiagnosticReport(history.snapshot(), state).count(Level.warning),
        31,
      );
    },
  );
  test('closed ad schema, safe error meanings without private values or time buckets', () {
    final h = AdHistory();
    h.add(
      Area.rewarded,
      Signal.sdkError,
      nativeCode: 987654321,
      fault: Fault.noFill,
    );
    h.add(Area.interstitial, Signal.retry, retrySeconds: 60);
    h.add(Area.banner, Signal.shown);
    final r = DiagnosticReport(h.snapshot(), state);
    final text = r.encode('1.0.3 (22)', '18.2');
    final v = jsonDecode(text);
    expect(v['build'], '22');
    expect(v['osVersion'], '18.2');
    expect(v['errors']['106'], contains('根本原因は不明'));
    expect(v['events'][1]['retrySeconds'], 60);
    expect(v['counts']['warning'], 1);
    expect(v['counts']['caution'], 1);
    expect(r.count(Level.warning, Area.rewarded), 1);
    for (final key in [
      '987654321',
      diagnosticDigest,
      'route',
      'operation',
      'backup',
      'voice',
      'diary',
      'score',
      'weekly',
      'dailySummary',
      'storageProblem',
      'restore',
      'purchase',
    ]) {
      expect(text, isNot(contains(key)));
    }
    expect(Area.values.map((e) => e.name), [
      'subscription',
      'tracking',
      'sdk',
      'banner',
      'interstitial',
      'rewarded',
    ]);
  });
  test('no persistence, lifecycle flushing or non-ad instrumentation', () {
    final service = File('lib/services/diagnostics.dart').readAsStringSync();
    for (final word in [
      'Timer(',
      'Timer.',
      'Isolate.',
      'File(',
      'Directory(',
      'flush(',
      'events-v1',
      'diagnosticDirectory',
      'appJournal',
    ]) {
      expect(service, isNot(contains(word)));
    }
    for (final file in [
      'lib/main.dart',
      'lib/services/voice_input.dart',
      'lib/services/backup_service.dart',
      'lib/data/diary_store.dart',
      'lib/services/subscription.dart',
      'lib/ui/app.dart',
    ]) {
      final source = File(file).readAsStringSync();
      expect(source, isNot(contains('diagnostics.dart')));
      expect(source, isNot(contains('appJournal')));
    }
    for (final file in [
      'ios/Runner/AppDelegate.swift',
      'android/app/src/main/kotlin/com/daitaina/oshaberinikki/MainActivity.kt',
      '../tool/configure_native.py',
    ]) {
      final source = File(file).readAsStringSync();
      expect(source, isNot(contains('diagnosticDirectory')));
      expect(source, isNot(contains('DiagnosticsV1')));
    }
  });
  testWidgets(
    'four corners require order, duration, one touch, idle and continuous contact',
    (t) async {
      await launch(t, (_) => const AboutDiary(report: report));
      expect(find.text('広告の診断'), findsNothing);
      for (final mode in [
        'wrong',
        'short',
        'move',
        'cancel',
        'multi',
        'idle',
        'exit',
        'background',
      ]) {
        await corner(
          t,
          0,
          ms: mode == 'short' ? 2999 : 3000,
          move: mode == 'move',
          cancel: mode == 'cancel',
          multi: mode == 'multi',
        );
        if (mode == 'wrong') await corner(t, 2);
        if (mode == 'idle') await t.pump(const Duration(seconds: 10));
        if (mode == 'exit') {
          await t.tap(find.text('閉じる'));
          await t.pumpAndSettle();
          await t.tap(find.text('open'));
          await t.pumpAndSettle();
        }
        if (mode == 'background') {
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        }
        for (final i in [1, 2, 3]) {
          await corner(t, i);
        }
        expect(find.byType(TextField), findsNothing, reason: mode);
      }
      for (final i in [0, 1, 2, 3]) {
        await corner(t, i);
      }
      expect(t.widget<TextField>(find.byType(TextField)).obscureText, true);
      await t.enterText(find.byType(TextField), 'incorrect');
      await t.tap(find.text('進む'));
      await t.pumpAndSettle();
      expect(find.byType(DiagnosticSummary), findsNothing);
      expect(find.byType(TextField), findsNothing);
      for (final i in [0, 1, 2, 3]) {
        await corner(t, i);
      }
      expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text,
        isEmpty,
      );
      await t.tap(find.text('キャンセル'));
      await t.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
    },
  );
  testWidgets(
    'only an investigation build opens diagnostics by corners alone',
    (t) async {
      expect(openDiagnostics, isFalse);
      expect(const AboutDiary(report: report).skipPassword, isFalse);
      await launch(
        t,
        (_) => const AboutDiary(report: report, skipPassword: true),
      );
      for (final i in [0, 1, 2]) {
        await corner(t, i);
      }
      expect(find.byType(DiagnosticSummary), findsNothing);
      await corner(t, 3);
      await t.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(DiagnosticSummary), findsOneWidget);
    },
  );
  testWidgets('masked prompt accepts valid paste and forgets it on close', (
    t,
  ) async {
    final key = base64UrlEncode(
      List.generate(48, (_) => Random.secure().nextInt(256)),
    );
    final digest = sha256.convert(utf8.encode(key)).toString();
    bool? accepted;
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                accepted = await showDialog<bool>(
                  context: context,
                  builder: (_) => DiagnosticPrompt(digest: digest),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    final field = find.byType(TextField);
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.getData') return {'text': key};
      if (call.method == 'Clipboard.hasStrings') return {'value': true};
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    await t.tap(field);
    await t.pump();
    await t
        .state<EditableTextState>(find.byType(EditableText))
        .pasteText(SelectionChangedCause.toolbar);
    await t.pump();
    await t.tap(find.text('進む'));
    await t.pumpAndSettle();
    expect(accepted, true);
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    expect(t.widget<TextField>(field).controller!.text, isEmpty);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });
  testWidgets('only explicit copy writes allowlisted diagnostic JSON', (
    t,
  ) async {
    final messenger = t.binding.defaultBinaryMessenger;
    const channel = MethodChannel('com.daitaina.oshaberi/links');
    final copied = <String>[];
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => 'SECRET voice ID diary',
    );
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add(call.arguments['text'] as String);
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
    await launch(t, (_) => DiagnosticSummary(report: report()));
    expect(copied, isEmpty);
    expect(find.text('合計'), findsOneWidget);
    await t.tap(find.byIcon(Icons.copy));
    await t.pumpAndSettle();
    expect(jsonDecode(copied.single)['schema'], 'oshaberi.codex.ads.v3');
    expect(copied.single, isNot(contains('SECRET')));
    expect(copied.single, isNot(contains(diagnosticDigest)));
    await t.tap(find.text('閉じる'));
    await t.pumpAndSettle();
    expect(find.byType(DiagnosticSummary), findsNothing);
  });
}
