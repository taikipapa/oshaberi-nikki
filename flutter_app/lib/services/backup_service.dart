import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/backup_data.dart';
import '../data/diary_store.dart';
import '../domain/models.dart';

const backupFileName = 'おしゃべり日記.oshaberi';
const backupChannel = MethodChannel('com.daitaina.oshaberi/backup');

enum BackupMode { manual, setup, automatic }

typedef Progress = void Function(int step, String label);

class BackupCancelled implements Exception {}

class BackupChanged implements Exception {}

class BackupTooLarge implements Exception {}

bool validPassword(String s) =>
    s.runes.length >= 12 &&
    s.trim().runes.length >= 12 &&
    utf8.encode(s).length <= 1024;

String estimate(DiaryState s) {
  final bytes = localBackup(s)['bytes'];
  final n = bytes is int ? bytes : 0;
  final size = n >= 1048576
      ? '${(n / 1048576).toStringAsFixed(1)} MB'
      : '${(n / 1024).ceil()} KB';
  return '日記${s.entries.length}件・下書き${s.drafts.length}件\n約$size・目安${5 + (n / 1048576).ceil() * 2}秒\n保存先や通信状況により時間がかかることがあります';
}

Uint8List _prepare(DiaryState state) {
  final bytes = backupBytes(state);
  if (bytes.length > backupLimit - 52) throw BackupTooLarge();
  BackupData.decode(bytes);
  return bytes;
}

typedef BackupPolicy = ({bool protected, bool saved});

class PasswordUnavailable implements Exception {}

bool encryptedBackup(Uint8List bytes) {
  if (bytes.length <= 52 || bytes.length > backupLimit) {
    throw const FormatException();
  }
  if (bytes.first == 123) return false;
  if (!listEquals(bytes.sublist(0, 8), const [79, 83, 72, 78, 1, 1, 0, 0])) {
    throw const FormatException();
  }
  return true;
}

// Plain JSON is deliberately readable. Its checksum detects corruption,
// never authorship. No password or device preferences enter this envelope.
Uint8List wrapPlain(Uint8List payload) {
  final wrapped = utf8.encode(
    '{"data":${utf8.decode(payload)},"sha256":"${fingerprint(payload)}","type":"oshaberi-plain-v1"}',
  );
  if (wrapped.length > backupLimit) throw BackupTooLarge();
  return wrapped;
}

Uint8List unwrapPlain(Uint8List file) {
  if (encryptedBackup(file)) throw const FormatException();
  const prefix = '{"data":';
  const suffix = '","type":"oshaberi-plain-v1"}';
  const middle = ',"sha256":"';
  final end = file.length - suffix.length - 64 - middle.length;
  if (end <= prefix.length ||
      !listEquals(file.sublist(0, prefix.length), prefix.codeUnits)) {
    throw const FormatException();
  }
  final payload = file.sublist(prefix.length, end);
  final expected = '$middle${fingerprint(payload)}$suffix';
  if (!listEquals(file.sublist(end), expected.codeUnits)) {
    throw const FormatException();
  }
  return payload;
}

class BackupService {
  BackupService(this.store, {this.channel = backupChannel});
  final DiaryStore store;
  final MethodChannel channel;
  Future<BackupPolicy> policy([
    String method = 'policy',
    Object? argument,
  ]) async {
    final record = await channel.invokeMapMethod<String, bool>(
      method,
      argument,
    );
    if (record == null ||
        record['protected'] == null ||
        record['saved'] == null) {
      throw PasswordUnavailable();
    }
    return (protected: record['protected']!, saved: record['saved']!);
  }

  Future<Uint8List> _transform(
    String method,
    Uint8List bytes,
    String? password,
  ) async {
    if (password != null && !validPassword(password)) {
      throw const FormatException();
    }
    final result = await channel.invokeMethod<Uint8List>(method, {
      'data': bytes,
      'password': ?password,
    });
    if (result == null ||
        result.length > backupLimit ||
        result.length != bytes.length + (method == 'seal' ? 52 : -52)) {
      throw const FormatException();
    }
    // The engine can return a read-only view of a platform message. Only
    // wipe plaintext that we own, both on verification and during restore.
    return method == 'open' ? Uint8List.fromList(result) : result;
  }

  // All pages share the same destination, including the launch route.
  static bool _saving = false;
  static bool _publishing = false;
  Future<String> save(BackupMode mode, Progress progress) async {
    if (_saving || _publishing) throw PlatformException(code: 'busy');
    _saving = true;
    try {
      return await _save(mode, progress);
    } finally {
      _saving = false;
    }
  }

  Future<String> _save(BackupMode mode, Progress progress) async {
    final settings = await policy().timeout(const Duration(seconds: 8));
    if (settings.protected && !settings.saved) throw PasswordUnavailable();
    final original = store.state;
    progress(0, '保存先を確認しています');
    final folder = mode == BackupMode.automatic
        ? localBackup(original)['folder']
        : await channel.invokeMethod<String>(
            'folder',
            mode == BackupMode.setup,
          );
    if (folder == null) {
      if (mode == BackupMode.automatic) throw PlatformException(code: 'access');
      throw BackupCancelled();
    }
    if (folder is! String || folder.isEmpty) throw const FormatException();
    progress(1, '日記と下書きを確認しています');
    final clear = await compute(_prepare, original);
    final digest = fingerprint(clear);
    try {
      progress(2, settings.protected ? '暗号化しています' : 'パスワードなしのファイルを作成しています');
      final sealed = settings.protected
          ? await _transform('seal', clear, null)
          : await compute(wrapPlain, clear);
      progress(3, '内容を検証しています');
      final verified = settings.protected
          ? await _transform('open', sealed, null)
          : await compute(unwrapPlain, sealed);
      try {
        if (!listEquals(verified, clear)) throw const FormatException();
      } finally {
        verified.fillRange(0, verified.length, 0);
      }
      if (store.state.revision != original.revision) throw BackupChanged();
      progress(4, 'バックアップを保存して読み直しています');
      // Both native providers return the fixed name only after closing the
      // output and comparing every byte read from the new destination.
      // A stalled provider must not trap the launch page. A late completion
      // cannot record success or race a second write.
      _publishing = true;
      final name = await channel
          .invokeMethod<String>('write', {'folder': folder, 'data': sealed})
          .whenComplete(() => _publishing = false)
          .timeout(const Duration(minutes: 1));
      if (name != backupFileName) {
        throw PlatformException(code: 'verify');
      }
      progress(5, '保存結果を記録しています');
      try {
        await store.recordBackup(
          original.revision,
          digest,
          DateTime.now(),
          folder:
              mode == BackupMode.manual &&
                  localBackup(original)['folder'] != folder
              ? null
              : folder,
        );
      } on StateError {
        throw BackupChanged();
      }
      return backupFileName;
    } finally {
      clear.fillRange(0, clear.length, 0);
    }
  }

  Future<Uint8List?> pick() async {
    final bytes = await channel.invokeMethod<Uint8List>('read');
    if (bytes != null && (bytes.length <= 52 || bytes.length > backupLimit)) {
      throw const FormatException();
    }
    return bytes;
  }

  Future<RestorePlan> inspect(
    Uint8List sealed,
    String? password,
    Progress progress,
  ) async {
    progress(1, 'ファイルを確認しています');
    final clear = encryptedBackup(sealed)
        ? await _transform('open', sealed, password)
        : await compute(unwrapPlain, sealed);
    try {
      progress(3, '日記・下書き・設定を検証しています');
      final data = await compute(BackupData.decode, clear);
      return RestorePlan(store.state, data);
    } finally {
      clear.fillRange(0, clear.length, 0);
    }
  }
}
