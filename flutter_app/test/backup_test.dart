import 'dart:async';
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
import 'package:oshaberi_nikki/ui/settings_support.dart';

import 'editor_test.dart' show MemoryStore, NoAds;
import 'fixtures.dart';

class _ReadOnlyChannel extends MethodChannel {
  const _ReadOnlyChannel() : super('com.daitaina.oshaberi/backup');
  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    final result = await super.invokeMethod<T>(method, arguments);
    if (result is Uint8List) return result.asUnmodifiableView() as T;
    return result;
  }
}

void main() {
  test(
    'backup messages separate manual failure from automatic destination advice',
    () {
      const manual = 'バックアップの完了を確認できませんでした\n空き容量と保存先を確認してください';
      expect(backupFailureMessage(BackupMode.manual), manual);
      for (final m in [BackupMode.setup, BackupMode.automatic]) {
        expect(backupFailureMessage(m), '$manual\n自動保存先は選び直してください');
      }
      for (final mode in BackupMode.values) {
        for (final code in [
          'space',
          'access',
          'unsupported',
          'interrupted',
          'verify',
          'conflict',
          'busy',
          'timeout',
        ]) {
          final warning = backupFailureMessage(mode, code);
          expect(warning, contains('\n'));
          expect(warning, isNot(backupFailureMessage(mode)));
        }
        expect(
          backupFailureMessage(mode, 'unknown'),
          backupFailureMessage(mode),
        );
      }
      for (final p in [
        'lib/ui/backup_page.dart',
        'lib/services/backup_service.dart',
        'lib/ui/reminder_settings.dart',
        'lib/ui/terms.dart',
      ]) {
        expect(
          File(p).readAsStringSync(),
          isNot(matches(RegExp('[、。]'))),
          reason: p,
        );
      }
    },
  );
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
    final decisions = <bool>[];
    bool offline = false;
    Completer<String>? delayed;

    bool protect = true,
        hasSecret = true,
        vaultError = false,
        unreadable = false;
    bool cancel = false, fail = false, mutate = false, broken = false;
    String returnedName = backupFileName;
    String destination = 'test-folder';
    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('oshaberi-backup-');
      store = DiaryStore(
        Directory('${tmp.path}/source'),
        FakeLegacy(oldFixture()),
      );
      await store.open();
      await store.updateSettings((_) => {'reminderMinute': 720});
      service = BackupService(store, channel: const _ReadOnlyChannel());
      calls = [];
      decisions.clear();
      offline = false;
      delayed = null;
      returnedName = backupFileName;
      destination = 'test-folder';
      protect = hasSecret = true;
      vaultError = unreadable = false;
      cancel = fail = mutate = broken = false;
      messenger.setMockMethodCallHandler(backupChannel, (call) async {
        calls.add(call.method);
        switch (call.method) {
          case 'setProtection':
            protect = call.arguments as bool;
            return {'protected': protect, 'saved': true};
          case 'setPassword':
            protect = true;
            return {'protected': true, 'saved': true};
          case 'policy':
            if (vaultError) throw PlatformException(code: 'unavailable');
            return {'protected': protect, 'saved': hasSecret};
          case 'folder':
            return cancel ? null : destination;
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
          case 'settle':
            if (offline) throw PlatformException(code: 'access');
            decisions.add(call.arguments['committed'] as bool);
            return backupFileName;
          case 'write':
            expect(call.arguments.containsKey('password'), false);
            if (fail) throw PlatformException(code: 'read-back failed');
            if (mutate) {
              await store.updateSettings((_) => {'reminderMinute': 725});
            }
            saved = call.arguments['data'] as Uint8List;
            if (delayed != null) return delayed!.future;
            return returnedName;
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
        expect(calls, ['policy', 'folder', 'write', 'settle']);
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
        expect(preview.duplicates, 1);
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
      await store.updateSettings((_) => {'reminderMinute': 721});
      await service.save(BackupMode.automatic, progress);
      expect(calls.where((c) => c == 'seal').length, 2);
      expect(calls, isNot(contains('reveal')));
      protect = false;
      final preview = await service.inspect(saved, password, progress);
      expect(preview.duplicates, 1);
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
        await store.updateSettings((_) => {'reminderMinute': 722});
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
        expect(relaunch.settings.fields['reminderMinute'], 722);
      },
    );
    test('policy-only changes survive restart until the automatic folder is updated', () async {
      await service.save(BackupMode.setup, progress);
      for (final method in ['setProtection', 'setPassword']) {
        await service.policy(
          method,
          method == 'setProtection' ? false : password,
        );
        expect(backupDue(store.state), isTrue);
        final restart = DiaryStore(store.directory, FakeLegacy({}));
        await restart.open();
        expect(backupDue(restart.state), isTrue);
        destination = 'elsewhere';
        await service.save(BackupMode.manual, progress);
        expect(backupDue(store.state), isTrue);
        await service.save(BackupMode.automatic, progress);
        expect(backupDue(store.state), isFalse);
        expect(encryptedBackup(saved), protect);
      }
    });
    test(
      'restart resolves the durable decision after lost native acknowledgement',
      () async {
        for (final commit in [false, true]) {
          offline = true;
          mutate = !commit;
          await expectLater(
            service.save(BackupMode.setup, progress),
            throwsA(isA<PlatformException>()),
          );
          final restart = DiaryStore(store.directory, FakeLegacy({}));
          await restart.open();
          expect(
            localBackup(restart.state)['transaction']['committed'],
            commit,
          );
          offline = false;
          await BackupService(restart).reconcile();
          expect(decisions.last, commit);
          expect(localBackup(restart.state)['transaction'], isNull);
          await store.open();
        }
      },
    );
    test('unreachable folder does not block a different destination', () async {
      offline = true;
      await expectLater(
        service.save(BackupMode.setup, progress),
        throwsA(isA<PlatformException>()),
      );
      destination = 'different';
      offline = false;
      await service.save(BackupMode.setup, progress);
      expect(localBackup(store.state)['folder'], 'different');
      expect(backupTransactions(store.state).single['folder'], 'test-folder');
      await service.reconcile();
      expect(backupTransactions(store.state), isEmpty);
    });
    test(
      'record failure before and after rename follows the on-disk generation',
      () async {
        for (final renamed in [false, true]) {
          var count = 0;
          Future<void> fault() async {
            if (++count == 2) throw const FileSystemException('fault');
          }

          final target = DiaryStore(
            store.directory,
            FakeLegacy({}),
            beforePublish: renamed ? null : fault,
            afterRename: renamed ? fault : null,
          );
          await target.open();
          final save = BackupService(target).save(BackupMode.setup, progress);
          if (renamed) {
            await save;
          } else {
            await expectLater(save, throwsA(isA<FileSystemException>()));
          }
          expect(decisions.last, renamed);
          expect(localBackup(target.state)['last'] != null, renamed);
        }
      },
    );
    test('write timeout rolls back and a late result cannot commit', () async {
      delayed = Completer<String>();
      final bounded = BackupService(
        store,
        writeLimit: const Duration(milliseconds: 25),
      );
      await expectLater(
        bounded.save(BackupMode.setup, progress),
        throwsA(isA<TimeoutException>()),
      );
      expect(decisions, [false]);
      delayed!.complete(backupFileName);
      delayed = null;
      await Future<void>.delayed(Duration.zero);
      expect(localBackup(store.state)['last'], isNull);
      await service.save(BackupMode.setup, progress);
      expect(decisions, [false, true]);
    });
    test('damaged recovery preserves all original generations and rejects stale preview', () async {
      final source = BackupData.decode(backupBytes(store.state));
      final plan = RestorePlan(DiaryState(), source);
      await expectLater(store.damagedGeneration(), throwsStateError);
      final files = await store.directory
          .list()
          .where((f) => f.path.contains('/state-'))
          .cast<File>()
          .toList();
      files.sort((a, b) => a.path.compareTo(b.path));
      await files.last.writeAsString('damaged');
      final target = DiaryStore(store.directory, FakeLegacy({}));
      await expectLater(target.open(), throwsFormatException);
      final old = await target.damagedGeneration();
      await files.last.writeAsString('changed');
      await expectLater(
        target.recoverDamaged(old, plan, preferences: true),
        throwsStateError,
      );
      final original = {
        for (final file in files) file.path: await file.readAsString(),
      };
      await target.recoverDamaged(
        await target.damagedGeneration(),
        plan,
        preferences: true,
      );
      await target.updateSettings((_) => {'reminderMinute': 750});
      await target.updateSettings((_) => {'reminderMinute': 751});
      final reopened = await DiaryStore(store.directory, FakeLegacy({})).open();
      expect(reopened.entries.keys, source.entries.keys);
      expect(reopened.drafts, isEmpty);
      for (final file in files) {
        expect(await file.readAsString(), original[file.path]);
      }
    });
    test('restore of identical data without settings is a no-op', () async {
      final base = store.state;
      final restore = RestorePlan(base, BackupData.decode(backupBytes(base)));
      expect(restore.duplicates, 1);
      await store.restoreBackup(restore, preferences: false);
      expect(store.state.revision, base.revision);
    });
    test('backup advice counts distinct surviving saved dates, restart, retry and both resets', () async {
      const notice = 'バックアップをお勧めします';
      expect(backupNotice(store.state), 'アプリを削除するとデータも消えます');
      await service.save(BackupMode.setup, progress);
      String day(int i) => '2024-01-0$i';
      Future<void> write(int i) async {
        final d = day(i), old = store.state.entries[day(i)];
        await store.save(
          DiaryEntry({
            ...entryFields(date: d, score: 0, text: ''),
            'id': d,
            'updatedAt': DateTime.now().toUtc().toIso8601String(),
          }),
          expectedUpdatedAt: old?.updatedAt,
        );
      }

      for (var i = 1; i <= 6; i++) {
        await write(i);
      }
      await write(2);
      expect(backupNotice(store.state.copy(draft: draft)), isNull);
      expect(unbackedDates(store.state), hasLength(6));
      expect(backupNotice(store.state), isNull);
      await write(7);
      expect(backupNotice(store.state), notice);
      final reopen = DiaryStore(store.directory, FakeLegacy({}));
      await reopen.open();
      expect(backupNotice(reopen.state), notice);
      await store.delete(day(1), store.state.entries[day(1)]!.updatedAt);
      expect(backupNotice(store.state), isNull);
      await write(1);
      cancel = true;
      await expectLater(
        service.save(BackupMode.manual, progress),
        throwsA(isA<BackupCancelled>()),
      );
      expect(backupNotice(store.state), notice);
      cancel = false;
      fail = true;
      await expectLater(
        service.save(BackupMode.automatic, progress),
        throwsA(isA<PlatformException>()),
      );
      expect(backupNotice(store.state), notice);
      fail = false;
      await service.save(BackupMode.automatic, progress);
      expect(unbackedDates(store.state), isEmpty);
      for (var i = 1; i <= 7; i++) {
        await write(i);
      }
      expect(backupNotice(store.state), notice);
      await service.save(BackupMode.manual, progress);
      expect(unbackedDates(store.state), isEmpty);
      expect(
        utf8.decode(backupBytes(store.state)),
        isNot(contains('pendingDates')),
      );
    });
    test(
      'fixed name, concurrent callers and duplicate provider names',
      () async {
        final first = service.save(BackupMode.setup, progress);
        await expectLater(
          BackupService(store).save(BackupMode.manual, progress),
          throwsA(
            isA<PlatformException>().having((e) => e.code, 'code', 'busy'),
          ),
        );
        expect(await first, 'おしゃべり日記.oshaberi');
        expect(calls.where((e) => e == 'write'), hasLength(1));
        final last = localBackup(store.state)['last'];
        await store.updateSettings((_) => {'reminderMinute': 723});
        returnedName = 'おしゃべり日記 (1).oshaberi';
        await expectLater(
          service.save(BackupMode.automatic, progress),
          throwsA(
            isA<PlatformException>().having((e) => e.code, 'code', 'verify'),
          ),
        );
        expect(localBackup(store.state)['last'], last);
        expect(backupDue(store.state), isTrue);
        returnedName = backupFileName;
        destination = 'another-folder';
        expect(await service.save(BackupMode.manual, progress), backupFileName);
        expect(backupDue(store.state), isTrue);
        destination = 'test-folder';
        expect(await service.save(BackupMode.manual, progress), backupFileName);
        expect(backupDue(store.state), isFalse);
        expect(
          await service.save(BackupMode.automatic, progress),
          backupFileName,
        );
      },
    );

    test(
      'old clean checkpoints ignore selection but never hide older edits',
      () {
        final digest = fingerprint(backupBytes(store.state));
        DiaryState legacy(String current) => store.state.copy(
          settings: DiarySettings({
            ...store.state.settings.fields,
            backupKey: {'folder': 'old', 'saved': digest, 'current': current},
          }),
        );
        DiaryState select(DiaryState prior) => trackBackup(
          prior.copy(
            settings: DiarySettings({
              ...prior.settings.fields,
              'selectedCharacterId': 'miria',
            }),
          ),
          previous: prior,
        );
        expect(backupDue(select(legacy(digest))), isFalse);
        expect(backupDue(select(legacy('unverified'))), isTrue);
      },
    );

    test(
      'character-only changes wait for a diary save or manual export',
      () async {
        await service.save(BackupMode.setup, progress);
        final baseline = localBackup(store.state)['saved'];
        await store.updateSettings(
          (_) => {
            'selectedCharacterId': 'miria',
            'characterUsageV1': {
              'miria': {'days': 4, 'lastDay': '2026-12-23'},
            },
            'unlockedCharacterIds': ['miria', 'leon'],
          },
        );
        final reopened = DiaryStore(store.directory, FakeLegacy({}));
        await reopened.open();
        expect(backupDue(reopened.state), isFalse);
        expect(localBackup(reopened.state)['current'], isNot(baseline));
        expect(localBackup(reopened.state)['saved'], baseline);
        final entry = DiaryEntry({
          ...entryFields(date: '2026-12-20', text: '', score: 0),
          'id': 'zero',
        });
        await store.save(entry);
        expect(backupNotice(store.state), isNull);
        expect(backupDue(await reopened.open()), isTrue);
        await store.updateSettings((_) => {'selectedCharacterId': 'leon'});
        expect(backupDue(store.state), isTrue);
        await service.save(BackupMode.automatic, progress);
        expect(
          BackupData.decode(saved.sublist(52))
              .preferences['selectedCharacterId'],
          'leon',
        );
        expect(backupDue(store.state), isFalse);
        await store.updateSettings((_) => {'selectedCharacterId': 'miria'});
        expect(backupDue(store.state), isFalse);
        await service.save(BackupMode.manual, progress);
        expect(
          BackupData.decode(saved.sublist(52))
              .preferences['selectedCharacterId'],
          'miria',
        );
        await store.delete(entry.date, entry.updatedAt);
        expect(backupDue(store.state), isTrue);
        await store.updateSettings((_) => {'selectedCharacterId': 'leon'});
        expect(backupDue(store.state), isTrue);
      },
    );

    test('automatic setup, unchanged restart, irrelevant writes, edits, retry and off', () async {
      expect(backupDue(store.state), false);
      expect(localBackup(store.state), isEmpty);
      await service.save(BackupMode.setup, progress);
      expect(calls, ['policy', 'folder', 'seal', 'open', 'write', 'settle']);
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
      final withDraft = reopen.state.copy(draft: draft);
      expect(
        backupDue(trackBackup(withDraft, previous: reopen.state)),
        isFalse,
      );
      await reopen.updateSettings((_) => {'reminderMinute': 724});
      expect(backupDue(reopen.state), true);
      expect(reopen.state.drafts, isEmpty);
      final kb = ((backupBytes(reopen.state).length + 52) / 1024).ceil();
      expect(
        estimate(reopen.state),
        '日記${reopen.state.entries.length}件　約${kb}KB',
      );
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
      expect(store.state.settings.fields['reminderMinute'], 725);
    });
    test('manual roundtrip preserves diary, selected preferences and destination rights', () async {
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
      await dest.restoreBackup(plan, preferences: true);
      final reopened = await DiaryStore(dest.directory, FakeLegacy({})).open();
      expect(
        reopened.entries.values.single.content,
        store.state.entries.values.single.content,
      );
      expect(reopened.drafts, isEmpty);
      expect(reopened.settings.fields['reward'], 'retained');
      expect(reopened.settings.unlocked, contains('hana'));
      expect(reopened.settings.unlocked, isNot(contains('serina')));
      expect(reopened.settings.fields['dailyReminder'], false);
      expect(reopened.settings.fields['reminderMinute'], 777);
      final same = RestorePlan(reopened, plan.source);
      expect(same.duplicates, 1);
      expect(same.additions, isEmpty);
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
      // After the preview names the differing days, the rest is restored and
      // this device keeps its own version of those days.
      final other = {
        ...entryFields(date: '2026-12-10', text: 'other'),
        'id': 'other-day',
      };
      final mixed = RestorePlan(
        dest.state,
        BackupData.decode(
          backupBytes(
            store.state.copy(
              entries: {
                ...store.state.entries,
                '2026-12-10': DiaryEntry(other),
              },
            ),
          ),
        ),
      );
      expect(mixed.conflicts, {'2026-12-16'});
      mixed.keepCurrent = true;
      await dest.restoreBackup(mixed, preferences: false);
      expect(dest.state.entries['2026-12-16']!.content, 'local');
      expect(dest.state.entries['2026-12-10']!.content, 'other');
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
      expect(dest.state.drafts, isEmpty);
    });
    test('legacy drafts stay local and never block a saved entry', () {
      final state = store.state.copy(draft: draft);
      expect(backupBytes(state), backupBytes(store.state));
      final legacy = portableData(state)..['drafts'] = [draft];
      final bytes = utf8.encode(canonicalJson(legacy));
      final incoming = BackupData.decode(bytes);
      final entry = state.entries.values.single;
      final local = DiaryState(
        draft: {...draft, 'targetDate': entry.date, 'content': '端末の原本'},
      );
      final plan = RestorePlan(local, incoming);
      expect(plan.conflicts, isEmpty);
      final restored = plan.apply(local, preferences: true);
      expect(restored.entries.keys, [entry.date]);
      expect(restored.drafts, local.drafts);
      expect(backupBytes(restored), backupBytes(store.state));
      final hash = fingerprint(bytes);
      final old = state.copy(
        settings: DiarySettings({
          ...state.settings.fields,
          backupKey: {'folder': 'old', 'saved': hash, 'current': hash},
        }),
      );
      final draftOnly = state.copy(
        settings: DiarySettings({
          ...state.settings.fields,
          backupKey: {
            'folder': 'old',
            'saved': fingerprint(backupBytes(store.state)),
            'current': hash,
          },
        }),
      );
      expect(backupDue(draftOnly), isFalse);
      expect(backupDue(draftOnly.copy(entries: {})), isTrue);
      final normalized = trackBackup(old, previous: old);
      expect(backupDue(normalized), isFalse);
      final changed = old.copy(entries: {});
      expect(backupDue(trackBackup(changed, previous: old)), isTrue);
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
        final raw = portableData(store.state)
          ..['drafts'] = [jsonDecode(jsonEncode(draft))];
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
        final button = find.byKey(
          ValueKey(saved ? 'backup-change-password' : 'backup-set-password'),
        );
        await tester.scrollUntilVisible(protected ? button : warning, 120);
        await tester.pumpAndSettle();
        expect(
          find.descendant(
            of: warning,
            matching: find.byIcon(Icons.warning_amber_rounded),
          ),
          findsOneWidget,
        );
        expect(find.textContaining('保存当時のパスワード'), findsNothing);
        expect(find.textContaining(RegExp('日記[0-9]+件・下書き')), findsNothing);
        final label = tester.getSemantics(warning).getSemanticsData().label;
        expect(label, startsWith('注意\n'));
        expect(find.bySemanticsLabel(label), findsOneWidget);
        if (protected) {
          expect(label, contains('機種変更や再インストールの前に\nパスワードを控えてください'));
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
          expect(label, contains('誰でも読めてしまいます'));
          expect(label, isNot(contains('機種変更')));
        }
        await tester.scrollUntilVisible(find.text('バックアップから復元'), 150);
        await tester.pumpAndSettle();
        expect(find.textContaining('購入や広告の利用権'), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
  for (final dark in [false, true]) {
    testWidgets(
      'unbacked warning, saved timestamp and exact notices dark=$dark',
      (t) async {
        messenger.setMockMethodCallHandler(
          backupChannel,
          (call) async => call.method == 'policy'
              ? {'protected': true, 'saved': false}
              : null,
        );
        addTearDown(
          () => messenger.setMockMethodCallHandler(backupChannel, null),
        );
        t.view.physicalSize = const Size(393, 1200);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        for (final backed in [false, true]) {
          final store = MemoryStore();
          if (backed) {
            store.current = store.current.copy(
              settings: DiarySettings({
                ...store.state.settings.stored,
                backupKey: {'last': '2026-12-20T11:30:00'},
              }),
            );
          }
          await t.pumpWidget(
            MaterialApp(
              theme: dark ? ThemeData.dark() : ThemeData.light(),
              home: BackupPage(store: store, onRestore: () {}),
            ),
          );
          await t.pumpAndSettle();
          expect(
            find.byIcon(Icons.warning_rounded),
            backed ? findsNothing : findsOneWidget,
          );
          expect(
            find.text('まだバックアップしていません'),
            backed ? findsNothing : findsOneWidget,
          );
          expect(
            find.text('最終保存　2026-12-20 11:30'),
            backed ? findsOneWidget : findsNothing,
          );
          expect(find.textContaining(RegExp('日記[0-9]+件')), findsNothing);
          expect(
            find.text('手動と自動で同じフォルダを選ぶと\nおしゃべり日記.oshaberi を更新します'),
            findsOneWidget,
          );
          expect(find.text('最初に保存先を選び\n変更後の起動時に確認して更新します'), findsOneWidget);
          expect(
            t
                .widget<SwitchListTile>(
                  find.byKey(const ValueKey('backup-protected')),
                )
                .value,
            isTrue,
          );
          expect(find.textContaining('保存当時のパスワード'), findsNothing);
          expect(find.textContaining('購入や広告の利用権'), findsNothing);
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox());
        }
      },
    );
  }
  testWidgets('recovery requires device authentication before picking a file', (
    t,
  ) async {
    final store = _DamagedStore();
    final actions = <String>[];
    var allow = false;
    messenger.setMockMethodCallHandler(backupChannel, (call) async {
      actions.add(call.method);
      if (call.method == 'authenticateRecovery') return allow;
      if (call.method == 'policy') return {'protected': false, 'saved': false};
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(backupChannel, null));
    await t.pumpWidget(
      DiaryApp(
        clock: eveningClock,
        store: store,
        catalog: catalog,
        ads: NoAds(),
      ),
    );
    await t.pumpAndSettle();
    final entry = find.text('本人確認してバックアップから復元');
    await t.tap(entry);
    await t.pumpAndSettle();
    expect(actions, contains('authenticateRecovery'));
    expect(actions, isNot(contains('read')));
    allow = true;
    await t.tap(entry);
    await t.pumpAndSettle();
    expect(actions, contains('read'));
    expect(find.text('手動バックアップ'), findsNothing);
    expect(find.text('バックアップから復元'), findsOneWidget);
    await t.pumpWidget(const SizedBox());
  });

  for (final timeout in [false, true]) {
    testWidgets(
      'stalled restore can retry and late result is ignored timeout=$timeout',
      (t) async {
        final stalled = Completer<Uint8List?>();
        var reads = 0;
        messenger.setMockMethodCallHandler(backupChannel, (call) async {
          if (call.method == 'policy') {
            return {'protected': false, 'saved': false};
          }
          if (call.method == 'read' && ++reads == 1) return stalled.future;
          return null;
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(backupChannel, null),
        );
        await t.pumpWidget(
          MaterialApp(
            home: BackupPage(
              store: MemoryStore(),
              onRestore: () => fail('late restore'),
              start: BackupStart.restore,
            ),
          ),
        );
        await t.pumpAndSettle();
        if (timeout) {
          await t.pump(const Duration(seconds: 61));
        } else {
          await t.tap(find.text('中断する'));
        }
        await t.pumpAndSettle();
        expect(
          find.textContaining(timeout ? '読み込みに時間' : '読み込みを中断'),
          findsOneWidget,
        );
        final retry = find.text('バックアップから復元');
        await t.scrollUntilVisible(retry.hitTestable(), 250);
        await t.pumpAndSettle();
        await t.tap(retry);
        await t.pumpAndSettle();
        expect(reads, 2);
        stalled.complete(wrapPlain(backupBytes(DiaryState())));
        await t.pumpAndSettle();
        expect(find.text('復元内容の確認'), findsNothing);
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('restore names differing days and keeps this device', (t) async {
    final store = MemoryStore();
    final local = store.state.entries.values.single;
    final source = store.state.copy(
      entries: {
        local.date: DiaryEntry({...local.fields, 'content': '別の本文'}),
        '2026-12-10': DiaryEntry({
          ...entryFields(date: '2026-12-10'),
          'id': 'other-day',
        }),
      },
    );
    messenger.setMockMethodCallHandler(
      backupChannel,
      (call) async => switch (call.method) {
        'policy' => {'protected': false, 'saved': false},
        'read' => wrapPlain(backupBytes(source)),
        _ => null,
      },
    );
    addTearDown(() => messenger.setMockMethodCallHandler(backupChannel, null));
    await t.pumpWidget(
      MaterialApp(
        home: BackupPage(
          store: store,
          onRestore: () {},
          start: BackupStart.restore,
        ),
      ),
    );
    // Decoding runs in a real isolate.
    for (var i = 0; i < 50; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await t.pump();
      if (find.text('復元内容の確認').evaluate().isNotEmpty) break;
    }
    await t.pumpAndSettle();
    expect(find.text('復元内容の確認'), findsOneWidget);
    expect(find.textContaining('追加する日記 1件'), findsOneWidget);
    expect(find.text('内容が違う日記 1件\n2026年12月16日\nこの端末の日記を残します'), findsOneWidget);
    await t.tap(find.text('キャンセル'));
    await t.pumpAndSettle();
    expect(store.state.entries.values.single.content, local.content);
    await t.pumpWidget(const SizedBox());
  });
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
    expect(find.textContaining('誰でも読めてしまいます'), findsOneWidget);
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
  testWidgets(
    'late Face ID waits for foreground and never reappears after leaving',
    (t) async {
      late Completer<String> result;
      messenger.setMockMethodCallHandler(backupChannel, (call) async {
        if (call.method == 'policy') return {'protected': true, 'saved': true};
        if (call.method == 'reveal') return result.future;
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(backupChannel, null),
      );
      await t.pumpWidget(
        MaterialApp(
          home: BackupPage(store: MemoryStore(), onRestore: () {}),
        ),
      );
      await t.pumpAndSettle();
      Future<void> start() async {
        result = Completer<String>();
        await t.tap(find.byTooltip('本人確認して表示'));
        await t.pump();
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        await t.pump();
      }

      await start();
      result.complete(password);
      await t.pump();
      await t.pump(const Duration(seconds: 3));
      expect(find.byTooltip('パスワードを隠す'), findsNothing);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.byTooltip('パスワードを隠す'), findsOneWidget);
      await t.pump(const Duration(seconds: 20));
      await t.pump();
      expect(find.byTooltip('パスワードを隠す'), findsNothing);
      await start();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      result.complete(password);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      expect(find.byTooltip('パスワードを隠す'), findsNothing);
      await t.pumpWidget(const SizedBox.shrink());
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
    // Plain guidance: too short, only spaces, then too long.
    for (final (value, message) in [
      ('short', '12文字以上で入力してください'),
      (' ' * 20, '12文字以上で入力してください'),
      ('あ' * 400, 'パスワードが長すぎます\n短くしてください'),
    ]) {
      await tester.enterText(find.byType(TextField).first, value);
      await tester.tap(find.text('次へ'));
      await tester.pumpAndSettle();
      expect(find.text(message), findsOneWidget);
    }
    await tester.enterText(find.byType(TextField).first, password);
    await tester.tap(find.text('次へ'));
    await tester.pumpAndSettle();
    expect(find.text('パスワードが一致しません'), findsOneWidget);
    await tester.tap(find.text('キャンセル'));
    await tester.pumpAndSettle();
    expect(find.text('手動バックアップ'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  for (final dark in [false, true]) {
    testWidgets(
      'settings notice follows surviving dates and aligns descriptions in enlarged text dark=$dark',
      (t) async {
        final store = MemoryStore();
        t.view.physicalSize = const Size(375, 810);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        for (final n in [-1, 6, 7, 0]) {
          final entries = <String, DiaryEntry>{};
          for (var i = 1; i <= n; i++) {
            final d = '2026-01-0$i';
            entries[d] = DiaryEntry({...entryFields(date: d), 'id': d});
          }
          store.current = DiaryState(
            entries: entries,
            settings: DiarySettings({
              if (n >= 0)
                backupKey: {
                  'last': '2026-01-01',
                  'pendingDates': entries.keys.toList(),
                },
            }),
          );
          await t.pumpWidget(
            MaterialApp(
              theme: dark ? ThemeData.dark() : ThemeData.light(),
              home: MediaQuery(
                data: const MediaQueryData(textScaler: TextScaler.linear(1.6)),
                child: Scaffold(
                  body: DiarySettingsPage(store: store, onChange: () {}),
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          expect(
            find.text('アプリを削除するとデータも消えます'),
            n < 0 ? findsOneWidget : findsNothing,
          );
          expect(
            find.text('バックアップをお勧めします'),
            n == 7 ? findsOneWidget : findsNothing,
          );
          expect(find.textContaining('日記と設定はこの端末'), findsNothing);
          for (final id in ['premium', 'theme', 'contact', 'backup']) {
            final tile = find.byKey(ValueKey('setting-$id'));
            final icon = find.descendant(
              of: tile,
              matching: find.byType(SettingsLeadingIcon),
            );
            final text = find.descendant(of: tile, matching: find.byType(Text));
            expect(
              t.getCenter(icon).dy,
              closeTo(t.getCenter(text.first).dy, .01),
            );
            if (text.evaluate().length > 1) {
              expect(t.getTopLeft(text.first).dx, t.getTopLeft(text.last).dx);
            }
          }
          expect(t.takeException(), isNull);
        }
        await t.pumpWidget(const SizedBox());
      },
    );
  }
  testWidgets('automatic save completes on a plain surface before home', (
    t,
  ) async {
    late Directory tmp;
    late DiaryStore store;
    await t.runAsync(() async {
      tmp = await Directory.systemTemp.createTemp('oshaberi-auto-ui-');
      store = DiaryStore(Directory('${tmp.path}/diary'), FakeLegacy({}));
      await store.open();
      await store.recordBackup(
        store.state.revision,
        fingerprint(backupBytes(store.state)),
        DateTime.now(),
        folder: 'demo',
      );
      await store.save(DiaryEntry(entryFields(text: '', score: 0)));
    });
    addTearDown(() async => tmp.delete(recursive: true));
    var writes = 0;
    var returned = false;
    var settled = false;
    messenger.setMockMethodCallHandler(backupChannel, (call) async {
      if (call.method == 'policy') return {'protected': false, 'saved': false};
      if (call.method == 'write') {
        writes++;
        expect(call.arguments['folder'], 'demo');
        return backupFileName;
      }
      if (call.method == 'settle') {
        expect(call.arguments['committed'], isTrue);
        settled = true;
        return backupFileName;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(backupChannel, null));
    final key = GlobalKey<BackupPageState>();
    await t.pumpWidget(
      MaterialApp(
        home: BackupPage(
          key: key,
          store: store,
          start: BackupStart.save,
          onStartFresh: () => returned = true,
          onRestore: () => fail('unexpected restore'),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(writes, 0);
    expect(find.text('今回はしない'), findsOneWidget);
    final save = t.widget<FilledButton>(find.byType(FilledButton));
    await t.runAsync(() async {
      save.onPressed!();
      expect(key.currentState!.blocked, isTrue);
    });
    for (var i = 0; i < 200 && key.currentState!.blocked; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }
    await t.pumpAndSettle();
    expect(
      settled,
      isTrue,
      reason: key.currentState!.message ?? key.currentState!.stage,
    );
    expect(writes, 1);
    expect(backupDue(store.state), isFalse);
    expect(find.textContaining('バックアップが完了しました'), findsOneWidget);
    expect(returned, isFalse);
    await t.tap(find.text('ホームへ'));
    expect(returned, isTrue);
    await t.pumpWidget(const SizedBox());
  });

  for (final automatic in [true, false]) {
    testWidgets(
      'visible backup failure and return to diary automatic=$automatic',
      (t) async {
        final store = MemoryStore();
        store.current = store.current.copy(
          settings: DiarySettings({
            backupKey: {
              'folder': 'test',
              'current': 'b',
              'saved': automatic ? 'a' : 'b',
              'last': '2026-12-20T11:30:00',
            },
          }),
        );
        final code = automatic ? 'access' : 'space';
        messenger.setMockMethodCallHandler(backupChannel, (call) async {
          if (call.method == 'policy') {
            return {'protected': false, 'saved': false};
          }
          if (call.method == 'folder') throw PlatformException(code: code);
          return null;
        });
        messenger.setMockMethodCallHandler(
          promptChannel,
          (call) async => false,
        );
        addTearDown(() {
          messenger.setMockMethodCallHandler(backupChannel, null);
          messenger.setMockMethodCallHandler(promptChannel, null);
        });
        if (automatic) {
          var reads = 0;
          messenger.setMockMethodCallHandler(backupChannel, (call) async {
            if (call.method == 'policy') {
              if (++reads >= 3) throw PlatformException(code: code);
              return {'protected': false, 'saved': false};
            }
            return null;
          });
          await t.pumpWidget(
            DiaryApp(
              clock: eveningClock,
              store: store,
              catalog: catalog,
              ads: NoAds(),
            ),
          );
          await t.pumpAndSettle();
          await t.tap(find.text('バックアップする'));
        } else {
          await t.pumpWidget(
            MaterialApp(
              home: BackupPage(store: store, onRestore: () {}),
            ),
          );
          await t.pumpAndSettle();
          await t.tap(find.text('手動バックアップ'));
        }
        await t.pumpAndSettle();
        expect(
          find.textContaining(
            backupFailureMessage(
              automatic ? BackupMode.automatic : BackupMode.manual,
              code,
            ),
          ),
          findsOneWidget,
        );
        expect(localBackup(store.state)['last'], '2026-12-20T11:30:00');
        if (automatic) {
          expect(
            find.byKey(const ValueKey('home-write'), skipOffstage: false),
            findsNothing,
          );
          await t.tap(find.text('再試行'));
          await t.pumpAndSettle();
          expect(backupDue(store.state), isTrue);
          await t.binding.handlePopRoute();
          await t.pump();
          await t.pump(const Duration(milliseconds: 900));
          await t.pumpAndSettle();
          expect(find.byType(BackupPage), findsNothing);
          expect(
            find.byKey(const ValueKey('home-write')).hitTestable(),
            findsOneWidget,
          );
        }
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  for (final mode in ['first', 'due', 'unchanged']) {
    testWidgets('startup $mode never exports without confirmation', (
      tester,
    ) async {
      final actions = <String>[];
      messenger.setMockMethodCallHandler(backupChannel, (call) async {
        actions.add(call.method);
        if (call.method == 'read') return null;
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
        DiaryApp(
          clock: eveningClock,
          store: store,
          catalog: catalog,
          ads: NoAds(),
        ),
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
      expect(
        actions.where((a) => a != 'secureWindow'),
        mode == 'due' ? ['policy'] : isEmpty,
      );
      if (mode == 'first') {
        await tester.tap(find.text('引き継ぐ'));
        await tester.pumpAndSettle();
        expect(actions, contains('read'));
        expect(find.byType(BackupPage), findsOneWidget);
        expect(find.byType(NavigationBar), findsNothing);
        await tester.binding.handlePopRoute();
        await tester.pumpAndSettle();
        expect(find.text('引き継ぐ'), findsOneWidget);
        await tester.tap(find.text('新しく始める'));
        await tester.pumpAndSettle();
        expect(find.byType(BackupPage), findsNothing);
      }
      if (mode == 'due') {
        expect(find.textContaining('パスワード保護はオフです'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('home-write'), skipOffstage: false),
          findsNothing,
        );
        expect(find.byType(NavigationBar, skipOffstage: false), findsNothing);
        await tester.tap(find.text('今回はしない'));
        await tester.pumpAndSettle();
        expect(backupDue(store.state), true);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

class _DamagedStore extends MemoryStore {
  @override
  Future<DiaryState> open() async {
    openStage = 'D11';
    throw const FormatException();
  }

  @override
  Future<({int revision, String hash})> damagedGeneration() async =>
      (revision: 2, hash: 'test');
}
