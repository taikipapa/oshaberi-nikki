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
DiagnosticReport report() => DiagnosticReport(appJournal.snapshot(), state);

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
    await g.moveBy(const Offset(8, 0));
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
  late Directory dir;
  late File file;
  setUp(() async {
    dir = await Directory('.dart_tool').createTemp('diagnostic-test-');
    file = File('${dir.path}/journal');
  });
  tearDown(() async {
    await dir.delete(recursive: true);
  });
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
    'restart, consecutive grouping and exact UTC retention boundaries',
    () async {
      var now = DateTime.utc(2026, 12, 1);
      final j = DiagnosticJournal(clock: () => now);
      await j.attach(file);
      j.add(Area.voice, Signal.start);
      for (var n = 0; n < 100; n++) {
        j.add(Area.voice, Signal.failed);
      }
      j.add(Area.purchase, Signal.pending);
      await j.flush();
      j.close();
      final k = DiagnosticJournal(clock: () => now);
      addTearDown(k.close);
      k.add(Area.system, Signal.open);
      await k.attach(file);
      expect(k.snapshot().length, 4);
      expect(k.snapshot()[1].count, 100);
      expect(k.snapshot()[0].operation, k.snapshot()[1].operation);
      now = now.add(const Duration(hours: 24));
      expect(k.snapshot().length, 2);
      now = now.add(const Duration(days: 13));
      expect(k.snapshot(), isEmpty);
      await k.flush();
      expect(jsonDecode(await file.readAsString())[1], isEmpty);
    },
  );
  test('bounded burst evicts normal first and keeps newest warnings', () async {
    final j = DiagnosticJournal();
    addTearDown(j.close);
    await j.attach(file);
    j.add(Area.storage, Signal.failed);
    for (var i = 0; i < 35000; i++) {
      j.add(Area.system, i.isEven ? Signal.start : Signal.pause);
    }
    expect(j.snapshot().first.sample.area, Area.storage);
    expect(j.snapshot().length, lessThan(35000));
    for (var i = 0; i < 12000; i++) {
      j.add(Area.voice, i.isEven ? Signal.failed : Signal.timeout);
    }
    j.add(Area.system, Signal.start);
    expect(j.snapshot().every((r) => r.sample.area == Area.voice), true);
    await j.flush();
    expect(await file.length(), lessThanOrEqualTo(maxDiagnosticBytes));
    expect(await File('${file.path}.tmp').exists(), false);
  });
  test(
    'invalid payload, oversized cache and failed writes cannot affect work',
    () async {
      for (final content in [
        'broken',
        '[1,[[1,2,3,4,5,6,7,"SECRET"]]]',
        'x' * (maxDiagnosticBytes + 1),
      ]) {
        await file.writeAsString(content);
        final j = DiagnosticJournal();
        await j.attach(file);
        expect(j.storageProblem, true);
        expect(
          DiagnosticReport(j.snapshot(), state).encode(null, null),
          isNot(contains('SECRET')),
        );
        await j.flush();
        j.close();
      }
      final j = DiagnosticJournal();
      addTearDown(j.close);
      await j.attach(File('${file.path}/not-a-directory'));
      expect(await j.observe(Area.backup, Signal.save, () async => true), true);
      await j.flush();
      expect(j.storageProblem, true);
      final error = StateError('SECRET');
      await expectLater(
        j.observe(Area.backup, Signal.read, () async => throw error),
        throwsA(same(error)),
      );
      final json = DiagnosticReport(
        j.snapshot(),
        state,
      ).encode('SECRET', 'SECRET');
      expect(json, isNot(contains('SECRET')));
    },
  );
  test(
    'atomic replacement failure protects prior generation and recovers',
    () async {
      final j = DiagnosticJournal();
      addTearDown(j.close);
      await j.attach(file);
      j.add(Area.system, Signal.start);
      await j.flush();
      final before = await file.readAsBytes();
      final conflict = Directory('${file.path}.tmp');
      await conflict.create();
      j.add(Area.storage, Signal.failed);
      await j.flush();
      expect(j.storageProblem, true);
      expect(await file.readAsBytes(), before);
      await conflict.delete();
      j.add(Area.storage, Signal.success);
      await j.flush();
      expect((jsonDecode(await file.readAsString())[1] as List).length, 3);
    },
  );
  test('report uses closed schema and only approved numeric codes', () {
    final j = DiagnosticJournal();
    j.add(
      Area.rewarded,
      Signal.sdkError,
      nativeCode: 987654321,
      fault: Fault.noFill,
    );
    j.add(Area.interstitial, Signal.retry);
    j.add(Area.banner, Signal.shown);
    final r = DiagnosticReport(j.snapshot(), state);
    final text = r.encode('1.0.3 (22)', '18.2');
    expect(text, isNot(contains('987654321')));
    expect(text, isNot(contains(diagnosticDigest)));
    final v = jsonDecode(text);
    expect(v['build'], '22');
    expect(v['osVersion'], '18.2');
    expect(v['summary']['rewarded']['sdkError'], 1);
    expect(v['events'][0].last, isNull);
    expect(v['counts']['warning'], 1);
    expect(v['counts']['caution'], 1);
    expect(r.count(Level.warning, Area.rewarded), 1);
    expect(v['errors']['106'], isNotEmpty);
    j.close();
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
    expect(
      jsonDecode(copied.single)['schema'],
      'oshaberi.codex.diagnostics.v1',
    );
    expect(copied.single, isNot(contains('SECRET')));
    expect(copied.single, isNot(contains(diagnosticDigest)));
    await t.tap(find.text('閉じる'));
    await t.pumpAndSettle();
    expect(find.byType(DiagnosticSummary), findsNothing);
  });
}
