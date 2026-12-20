import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:oshaberi_nikki/data/backup_data.dart';
import 'package:oshaberi_nikki/data/diary_store.dart';
import 'package:oshaberi_nikki/domain/models.dart';
import 'package:oshaberi_nikki/services/backup_service.dart';
import 'package:oshaberi_nikki/services/diary_prompts.dart';
import 'package:oshaberi_nikki/ui/app.dart';
import 'package:oshaberi_nikki/ui/backup_page.dart';

import 'editor_test.dart' show MemoryStore, NoAds;
import 'fixtures.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late CharacterCatalog catalog;
  setUpAll(() async {
    catalog = CharacterCatalog(
      jsonMap(
        jsonDecode(await rootBundle.loadString('assets/characters.json')),
      ),
    );
  });
  final draft = {
    'targetDate': '2026-12-17',
    'score': '0',
    'content': '📝',
    'phase': 'choice',
    'pendingInput': {
      'mode': 'voice',
      'text': '途中',
      'baseline': '前',
      'accepted': false,
    },
  };
  void progress(int step, String label) {}
  final password = List.generate(16, (i) => String.fromCharCode(97 + i)).join();
  group('local generations', () {
    late Directory tmp;
    late DiaryStore store;
    late BackupService service;
    late List<String> calls;
    late Uint8List saved;
    bool protect = true,
        hasSecret = true,
        vaultError = false,
        unreadable = false;
    bool cancel = false, fail = false, mutate = false, broken = false;
    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('oshaberi-backup-');
      store = DiaryStore(
        Directory('${tmp.path}/source'),
        FakeLegacy(oldFixture()),
      );
      await store.open();
      await store.saveDraft(draft);
      service = BackupService(store);
      calls = [];
      protect = hasSecret = true;
      vaultError = unreadable = false;
      cancel = fail = mutate = broken = false;
      messenger.setMockMethodCallHandler(backupChannel, (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'policy':
            if (vaultError) throw PlatformException(code: 'unavailable');
            return {'protected': protect, 'saved': hasSecret};
          case 'folder':
            return cancel ? null : 'test-folder';
          case 'seal':
            expect(call.arguments.containsKey('password'), false);
            if (unreadable) throw PlatformException(code: 'key');
            return Uint8List.fromList([
              79,
              83,
              72,
              78,
              1,
              1,
              0,
              0,
              ...List.filled(44, 0),
              ...call.arguments['data'] as Uint8List,
            ]);
          case 'open':
            final bytes = (call.arguments['data'] as Uint8List).sublist(52);
            if (broken) bytes[0] = 0;
            return bytes;
          case 'write':
            expect(call.arguments.containsKey('password'), false);
            if (fail) throw PlatformException(code: 'read-back failed');
            if (mutate) await store.saveDraft({...draft, 'content': '途中変更'});
            saved = call.arguments['data'] as Uint8List;
            return 'new.oshaberi';
          case 'read':
            return saved;
        }
        throw StateError('unexpected channel operation');
      });
    });
    tearDown(() async {
      messenger.setMockMethodCallHandler(backupChannel, null);
      await tmp.delete(recursive: true);
    });
    test(
      'only explicit OFF writes readable JSON with a verified checksum',
      () async {
        protect = false;
        hasSecret = false;
        await service.save(BackupMode.setup, progress);
        expect(calls, ['policy', 'folder', 'write']);
        expect(encryptedBackup(saved), false);
        final json = jsonDecode(utf8.decode(saved));
        expect(json['type'], 'oshaberi-plain-v1');
        expect(
          json['data']['entries'][0]['content'],
          store.state.entries.values.single.content,
        );
        expect(utf8.decode(saved), isNot(contains('test-folder')));
        expect(utf8.decode(saved), isNot(contains('unlockedCharacterIds')));
        protect = true;
        final preview = await service.inspect(saved, null, progress);
        expect(preview.duplicates, 2);
        expect(calls, isNot(contains('open')));
        final tampered = Uint8List.fromList(saved);
        tampered[30] ^= 1;
        await expectLater(
          service.inspect(tampered, null, progress),
          throwsFormatException,
        );
        await expectLater(
          service.inspect(saved.sublist(0, saved.length - 1), null, progress),
          throwsFormatException,
        );
      },
    );
    test(
      'a missing or unavailable password never falls back to a plain file',
      () async {
        hasSecret = false;
        await expectLater(
          service.save(BackupMode.manual, progress),
          throwsA(isA<PasswordUnavailable>()),
        );
        hasSecret = true;
        vaultError = true;
        await expectLater(
          service.save(BackupMode.setup, progress),
          throwsA(isA<PlatformException>()),
        );
        vaultError = false;
        unreadable = true;
        await expectLater(
          service.save(BackupMode.manual, progress),
          throwsA(isA<PlatformException>()),
        );
        expect(calls, isNot(contains('write')));
        expect(localBackup(store.state), isEmpty);
      },
    );
    test('saved encryption is reused and old protected files remain readable after OFF', () async {
      await service.save(BackupMode.setup, progress);
      expect(encryptedBackup(saved), true);
      await store.saveDraft({...draft, 'score': '77'});
      await service.save(BackupMode.automatic, progress);
      expect(calls.where((c) => c == 'seal').length, 2);
      expect(calls, isNot(contains('reveal')));
      protect = false;
      final preview = await service.inspect(saved, password, progress);
      expect(preview.duplicates, 2);
      final corrupt = Uint8List.fromList(saved)..[4] = 99;
      await expectLater(
        service.inspect(corrupt, password, progress),
        throwsFormatException,
      );
    });
    test(
      'interruption after readback retains the previous checkpoint for retry',
      () async {
        await service.save(BackupMode.setup, progress);
        final previous = localBackup(store.state)['last'];
        await store.saveDraft({...draft, 'content': '保存待ち'});
        await expectLater(
          service.save(BackupMode.automatic, (step, label) {
            if (step == 5) throw BackupCancelled();
          }),
          throwsA(isA<BackupCancelled>()),
        );
        final relaunch = await DiaryStore(
          store.directory,
          FakeLegacy({}),
        ).open();
        expect(backupDue(relaunch), true);
        expect(localBackup(relaunch)['last'], previous);
        expect(relaunch.drafts.values.single['content'], '保存待ち');
      },
    );
    test('restore of identical data without settings is a no-op', () async {
      final base = store.state;
      final restore = RestorePlan(base, BackupData.decode(backupBytes(base)));
      expect(restore.duplicates, 2);
      await store.restoreBackup(restore, preferences: false);
      expect(store.state.revision, base.revision);
    });
    test('automatic setup, unchanged restart, irrelevant writes, edits, retry and off', () async {
      expect(backupDue(store.state), false);
      expect(localBackup(store.state), isEmpty);
      await service.save(BackupMode.setup, progress);
      expect(calls, ['policy', 'folder', 'seal', 'open', 'write']);
      final meta = localBackup(store.state);
      expect(meta['last'], isNotNull);
      expect(meta['bytes'], saved.length);
      expect(backupDue(store.state), false);
      final reopen = DiaryStore(store.directory, FakeLegacy({}));
      await reopen.open();
      expect(backupDue(reopen.state), false);
      await reopen.updateSettings(
        (_) => {
          'unlockedCharacterIds': ['leon', 'serina'],
          'dailyReminder': true,
        },
      );
      expect(backupDue(reopen.state), false);
      await reopen.saveDraft({...draft, 'score': '25'});
      expect(backupDue(reopen.state), true);
      expect(estimate(reopen.state), contains('下書き1件'));
      fail = true;
      await expectLater(
        BackupService(reopen).save(BackupMode.automatic, progress),
        throwsA(isA<PlatformException>()),
      );
      expect(localBackup(reopen.state)['last'], meta['last']);
      expect(backupDue(reopen.state), true);
      fail = false;
      await BackupService(reopen).save(BackupMode.automatic, progress);
      expect(calls.where((e) => e == 'folder').length, 1);
      expect(backupDue(reopen.state), false);
      await reopen.disableBackup();
      expect(localBackup(reopen.state).containsKey('folder'), false);
    });
    test('cancel, readback error, modified output and concurrent changes never report success', () async {
      cancel = true;
      await expectLater(
        service.save(BackupMode.setup, progress),
        throwsA(isA<BackupCancelled>()),
      );
      expect(calls, ['policy', 'folder']);
      cancel = false;
      broken = true;
      await expectLater(
        service.save(BackupMode.setup, progress),
        throwsFormatException,
      );
      expect(calls, isNot(contains('write')));
      broken = false;
      fail = true;
      await expectLater(
        service.save(BackupMode.setup, progress),
        throwsA(isA<PlatformException>()),
      );
      fail = false;
      mutate = true;
      await expectLater(
        service.save(BackupMode.setup, progress),
        throwsA(isA<BackupChanged>()),
      );
      expect(localBackup(store.state), isEmpty);
      expect(store.state.drafts.values.single['content'], '途中変更');
    });
    test('manual roundtrip preserves diary, draft, selected preferences and destination rights', () async {
      await store.updateSettings(
        (_) => {
          'premiumTest': true,
          'auth': 'do-not-export',
          'adRewards': {'fake': true},
          'reminderMinute': 777,
          'dailyReminder': true,
          'uiTheme': {'version': 1, 'kind': 'blue', 'secret': 'do-not-export'},
        },
      );
      await service.save(BackupMode.manual, progress);
      expect(localBackup(store.state)['folder'], null);
      final text = utf8.decode(saved.sublist(52));
      for (final key in [
        'premiumTest',
        'do-not-export',
        'adRewards',
        'unlockedCharacterIds',
        'futureField',
        'dailyReminder',
        'legacyRaw',
        'migration',
        'test-folder',
        password,
      ]) {
        expect(text, isNot(contains(key)));
      }
      final dest = DiaryStore(Directory('${tmp.path}/target'), FakeLegacy({}));
      await dest.open();
      await dest.updateSettings(
        (_) => {
          'unlockedCharacterIds': ['hana'],
          'reward': 'retained',
          'dailyReminder': false,
        },
      );
      final importer = BackupService(dest);
      final plan = await importer.inspect(
        (await importer.pick())!,
        password,
        progress,
      );
      expect(dest.state.entries, isEmpty);
      expect(plan.additions.length, 1);
      expect(plan.newDrafts.length, 1);
      await dest.restoreBackup(plan, preferences: true);
      final reopened = await DiaryStore(dest.directory, FakeLegacy({})).open();
      expect(
        reopened.entries.values.single.content,
        store.state.entries.values.single.content,
      );
      expect(reopened.drafts.values.single, draft);
      expect(reopened.settings.fields['reward'], 'retained');
      expect(reopened.settings.unlocked, contains('hana'));
      expect(reopened.settings.unlocked, isNot(contains('serina')));
      expect(reopened.settings.fields['dailyReminder'], false);
      expect(reopened.settings.fields['reminderMinute'], 777);
      final same = RestorePlan(reopened, plan.source);
      expect(same.duplicates, 2);
      expect(same.additions, isEmpty);
      expect(same.newDrafts, isEmpty);
    });
    test('conflict aborts entire restore and concurrent updates invalidate preview', () async {
      final original = BackupData.decode(backupBytes(store.state));
      final dest = DiaryStore(Directory('${tmp.path}/target'), FakeLegacy({}));
      await dest.open();
      final preview = RestorePlan(dest.state, original);
      await dest.save(DiaryEntry(entryFields(text: 'local')));
      await expectLater(
        dest.restoreBackup(preview, preferences: true),
        throwsStateError,
      );
      final conflict = RestorePlan(dest.state, original);
      expect(conflict.conflicts, contains('2026-12-16'));
      await expectLater(
        dest.restoreBackup(conflict, preferences: false),
        throwsStateError,
      );
      expect(dest.state.drafts, isEmpty);
      expect(dest.state.entries.values.single.content, 'local');
    });
    test('failed restore publication preserves previous generation and permits retry', () async {
      final dest = DiaryStore(Directory('${tmp.path}/target'), FakeLegacy({}));
      await dest.open();
      final interrupted = DiaryStore(
        dest.directory,
        FakeLegacy({}),
        beforePublish: () async => throw const FileSystemException(),
      );
      await interrupted.open();
      final plan = RestorePlan(
        interrupted.state,
        BackupData.decode(backupBytes(store.state)),
      );
      await expectLater(
        interrupted.restoreBackup(plan, preferences: false),
        throwsA(isA<FileSystemException>()),
      );
      expect((await dest.open()).entries, isEmpty);
      expect(dest.state.drafts, isEmpty);
      await dest.restoreBackup(plan, preferences: false);
      expect(dest.state.entries.length, 1);
      expect(dest.state.drafts.length, 1);
    });
    test('unsupported versions, duplicate keys, invalid values and injected rights fail closed', () {
      for (final change in <void Function(Fields)>[
        (m) => m['version'] = 2,
        (m) => m['preferences']['unlockedCharacterIds'] = ['all'],
        (m) => m['entries'].add(m['entries'].first),
        (m) => m['entries'].first['score'] = 101,
        (m) => m['drafts'].first['pendingInput']['text'] = 3,
        (m) => m['drafts'].first['targetDate'] = '2026-02-31',
        (m) => m['entries'].first['auth'] = 'unexpected',
      ]) {
        final raw = portableData(store.state);
        change(raw);
        expect(
          () => BackupData.decode(utf8.encode(canonicalJson(raw))),
          throwsFormatException,
        );
      }
      final text = utf8
          .decode(backupBytes(store.state))
          .replaceFirst('"version":1', '"version":1,"version":1');
      expect(() => BackupData.decode(utf8.encode(text)), throwsFormatException);
    });
  });
  for (final (protected, saved) in [
    (true, false),
    (true, true),
    (false, true),
    (false, false),
  ]) {
    testWidgets(
      'backup warning at 320px and 160% text protected=$protected saved=$saved',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        messenger.setMockMethodCallHandler(
          backupChannel,
          (call) async => call.method == 'policy'
              ? {'protected': protected, 'saved': saved}
              : null,
        );
        addTearDown(
          () => messenger.setMockMethodCallHandler(backupChannel, null),
        );
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(320, 568),
                textScaler: TextScaler.linear(1.6),
              ),
              child: BackupPage(store: MemoryStore(), onRestore: () {}),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final warning = find.byKey(const ValueKey('backup-warning'));
        final button = find.byKey(const ValueKey('backup-set-password'));
        await tester.scrollUntilVisible(protected ? button : warning, 120);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: warning,
            matching: find.byIcon(Icons.warning_amber_rounded),
          ),
          findsOneWidget,
        );
        final label = tester.getSemantics(warning).getSemanticsData().label;
        expect(label, startsWith('注意。'));
        expect(find.bySemanticsLabel(label), findsOneWidget);
        if (protected) {
          expect(label, contains('機種変更や再インストールの前にパスワードを控えてください'));
          expect(label, contains('保存したパスワードを確認できません'));
          expect(
            find.descendant(
              of: button,
              matching: find.text(saved ? 'パスワードを変更' : 'パスワードを設定'),
            ),
            findsOneWidget,
          );
          expect(
            tester.getTopLeft(warning).dy - tester.getBottomLeft(button).dy,
            closeTo(0, 1),
          );
        } else {
          expect(label, contains('誰でも読めます'));
          expect(label, isNot(contains('機種変更')));
        }
        await tester.scrollUntilVisible(find.textContaining('保存当時のパスワード'), 150);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
  testWidgets('OFF requires a warning and deliberate confirmation', (
    tester,
  ) async {
    var protection = true;
    final methods = <String>[];
    messenger.setMockMethodCallHandler(backupChannel, (call) async {
      methods.add(call.method);
      if (call.method == 'setProtection') protection = call.arguments as bool;
      if (['policy', 'setProtection'].contains(call.method)) {
        return {'protected': protection, 'saved': true};
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(backupChannel, null));
    await tester.pumpWidget(
      MaterialApp(
        home: BackupPage(store: MemoryStore(), onRestore: () {}),
      ),
    );
    await tester.pumpAndSettle();
    final toggle = find.byKey(const ValueKey('backup-protected'));
    expect(tester.widget<SwitchListTile>(toggle).value, true);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.textContaining('ファイルを入手した人'), findsOneWidget);
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(methods, isNot(contains('setProtection')));
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    await tester.tap(find.text('保護をオフにする'));
    await tester.pumpAndSettle();
    expect(protection, false);
    expect(find.textContaining('誰でも読めます'), findsOneWidget);
    expect(methods, isNot(contains('reveal')));
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'stored secret stays masked until device authentication and hides on leave, timeout and lock failure',
    (tester) async {
      int reveals = 0;
      messenger.setMockMethodCallHandler(backupChannel, (call) async {
        if (call.method == 'policy') return {'protected': true, 'saved': true};
        if (call.method == 'reveal') {
          reveals++;
          if (reveals == 1) return null;
          if (reveals == 2) throw PlatformException(code: 'lock');
          return password;
        }
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(backupChannel, null),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: BackupPage(store: MemoryStore(), onRestore: () {}),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> reveal() async {
        final button = find.byTooltip('本人確認して表示');
        await tester.ensureVisible(button);
        await tester.tap(button);
        await tester.pumpAndSettle();
      }

      expect(find.text(password), findsNothing);
      await reveal();
      expect(find.text(password), findsNothing);
      await reveal();
      expect(find.text(password), findsNothing);
      await tester.scrollUntilVisible(find.textContaining('画面ロックが必要'), -120);
      expect(find.textContaining('画面ロックが必要'), findsOneWidget);
      await reveal();
      expect(find.text(password), findsOneWidget);
      await tester.tap(find.byTooltip('パスワードを隠す'));
      await tester.pumpAndSettle();
      expect(find.text(password), findsNothing);
      await reveal();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      expect(find.text(password), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text(password), findsNothing);
      await reveal();
      await tester.pump(const Duration(seconds: 21));
      await tester.pump();
      expect(find.text(password), findsNothing);
      await reveal();
      await tester.tap(find.text('パスワードを変更'));
      await tester.pumpAndSettle();
      expect(find.text(password), findsNothing);
      expect(find.textContaining('変更前のファイルには元の'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
  testWidgets('password confirmation, cancellation and small-screen settings', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(
      backupChannel,
      (call) async =>
          call.method == 'policy' ? {'protected': true, 'saved': false} : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(backupChannel, null));
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: BackupPage(store: MemoryStore(), onRestore: () {}),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<SwitchListTile>(find.byKey(const ValueKey('backup-auto')))
          .value,
      false,
    );
    await tester.tap(find.text('手動バックアップ'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNWidgets(2));
    expect(
      tester
          .widgetList<TextField>(find.byType(TextField))
          .every((f) => f.obscureText),
      true,
    );
    await tester.tap(find.byTooltip('入力を表示').first);
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField).first).obscureText,
      false,
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField).first).obscureText,
      true,
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, password);
    await tester.tap(find.text('次へ'));
    await tester.pumpAndSettle();
    expect(find.text('パスワードが一致しません。'), findsOneWidget);
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(find.text('手動バックアップ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final mode in ['first', 'due', 'unchanged']) {
    testWidgets('startup $mode never exports without confirmation', (
      tester,
    ) async {
      final actions = <String>[];
      messenger.setMockMethodCallHandler(backupChannel, (call) async {
        actions.add(call.method);
        return {'protected': false, 'saved': false};
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(backupChannel, null),
      );
      final store = MemoryStore()..firstLaunch = mode == 'first';
      store.current = DiaryState(
        revision: 1,
        settings: DiarySettings({
          if (mode != 'first')
            backupKey: {
              'folder': 'test',
              'saved': 'a',
              'current': mode == 'due' ? 'b' : 'a',
              'bytes': 1024,
            },
        }),
      );
      messenger.setMockMethodCallHandler(promptChannel, (call) async => false);
      addTearDown(
        () => messenger.setMockMethodCallHandler(promptChannel, null),
      );
      await tester.pumpWidget(
        DiaryApp(store: store, catalog: catalog, ads: NoAds()),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('日記を引き継ぎますか？'),
        mode == 'first' ? findsOneWidget : findsNothing,
      );
      expect(
        find.text('今回はしない'),
        mode == 'due' ? findsOneWidget : findsNothing,
      );
      expect(actions, mode == 'due' ? ['policy'] : isEmpty);
      if (mode == 'due') {
        expect(find.textContaining('パスワード保護はオフです'), findsOneWidget);
        await tester.tap(find.text('今回はしない'));
        await tester.pumpAndSettle();
        expect(backupDue(store.state), true);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
