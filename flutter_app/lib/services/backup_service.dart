import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../data/backup_data.dart';
import '../data/diary_store.dart';
import '../domain/models.dart';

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

class BackupService {
  BackupService(this.store, {this.channel = backupChannel});
  final DiaryStore store;
  final MethodChannel channel;
  Future<Uint8List> _transform(
    String method,
    Uint8List bytes,
    String password,
  ) async {
    if (!validPassword(password)) throw const FormatException();
    final result = await channel.invokeMethod<Uint8List>(method, {
      'data': bytes,
      'password': password,
    });
    if (result == null ||
        result.length > backupLimit ||
        result.length != bytes.length + (method == 'seal' ? 52 : -52)) {
      throw const FormatException();
    }
    return result;
  }

  Future<String> save(
    BackupMode mode,
    String password,
    Progress progress,
  ) async {
    final original = store.state;
    progress(0, '保存先を確認しています');
    final folder = mode == BackupMode.automatic
        ? localBackup(original)['folder']
        : await channel.invokeMethod<String>(
            'folder',
            mode == BackupMode.setup,
          );
    if (folder == null) throw BackupCancelled();
    if (folder is! String || folder.isEmpty) throw const FormatException();
    progress(1, '日記と下書きを確認しています');
    final clear = await compute(_prepare, original);
    final digest = fingerprint(clear);
    try {
      progress(2, '暗号化しています');
      final sealed = await _transform('seal', clear, password);
      progress(3, '暗号化した内容を検証しています');
      final verified = await _transform('open', sealed, password);
      try {
        if (!listEquals(verified, clear)) throw const FormatException();
      } finally {
        verified.fillRange(0, verified.length, 0);
      }
      if (store.state.revision != original.revision) throw BackupChanged();
      progress(4, '新しいファイルに保存し、読み直しています');
      // Both native providers return the created name only after closing the
      // output and comparing every byte read from the new destination.
      final name = await channel.invokeMethod<String>('write', {
        'folder': folder,
        'data': sealed,
      });
      if (name == null || !name.endsWith('.oshaberi')) {
        throw const FormatException();
      }
      progress(5, '保存結果を記録しています');
      try {
        await store.recordBackup(
          original.revision,
          digest,
          DateTime.now(),
          folder: mode == BackupMode.manual ? null : folder,
        );
      } on StateError {
        throw BackupChanged();
      }
      return name;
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
    String password,
    Progress progress,
  ) async {
    progress(1, 'パスワードとファイルを確認しています');
    final clear = await _transform('open', sealed, password);
    try {
      progress(3, '日記・下書き・設定を検証しています');
      final data = await compute(BackupData.decode, clear);
      return RestorePlan(store.state, data);
    } finally {
      clear.fillRange(0, clear.length, 0);
    }
  }
}
