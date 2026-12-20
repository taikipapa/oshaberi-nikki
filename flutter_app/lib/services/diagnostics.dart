import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart';

// Persisted ordinals are append-only. No user-provided data or messages.
enum Area {
  system,
  storage,
  voice,
  backup,
  purchase,
  restore,
  subscription,
  tracking,
  sdk,
  banner,
  interstitial,
  rewarded,
}

enum RouteTag {
  launch,
  home,
  calendar,
  characters,
  settings,
  editor,
  view,
  plan,
  backup,
  lifecycle,
}

enum Level { normal, caution, warning }

enum Signal {
  start,
  resume,
  pause,
  open,
  read,
  write,
  save,
  recover,
  request,
  ready,
  display,
  shown,
  close,
  earned,
  success,
  cancel,
  suppressed,
  authorized,
  denied,
  notApplicable,
  verify,
  active,
  free,
  expired(Level.caution),
  retry(Level.caution),
  unavailable(Level.caution),
  restricted(Level.caution),
  undetermined(Level.caution),
  pending(Level.caution),
  timeout(Level.warning),
  failed(Level.warning),
  showFailed(Level.warning),
  invalid(Level.warning),
  sdkError(Level.warning),
  unknown(Level.caution),
  noInventory(Level.caution),
  configured,
  loading;

  const Signal([this.level = Level.normal]);
  final Level level;
}

enum Fault {
  none(0, '正常または該当なし'),
  unavailable(101, '利用不可'),
  timeout(102, '応答期限超過'),
  failure(103, '処理失敗'),
  invalid(104, '設定またはデータ不正'),
  pending(105, '注文未解決'),
  noFill(106, '広告の在庫なし'),
  network(107, '通信失敗'),
  denied(108, '権限制限'),
  storage(109, '診断記録の読み書き失敗'),
  unknown(110, '分類外のエラー'),
  invalidRequest(111, '広告要求が無効'),
  internal(112, '広告SDK内部エラー');

  const Fault(this.number, this.meaning);
  final int number;
  final String meaning;
}

typedef Sample = ({
  Area area,
  Signal signal,
  RouteTag route,
  Fault fault,
  int nativeCode,
});
typedef Entry = ({int time, int operation, int count, Sample sample});
typedef DeviceState = ({
  Signal att,
  Signal sdk,
  Signal banner,
  Signal interstitial,
  Signal rewarded,
  Signal subscription,
});

const _channel = MethodChannel('com.daitaina.oshaberi/links');
const maxDiagnosticBytes = 1000000;
const _maxRows = 6000; // Compact numeric JSON rows are under 80 bytes.
const _day = Duration.millisecondsPerDay;
// Only small enum values from the ad and billing SDKs are accepted.
bool _safeCode(int value) => value >= -1 && value <= 43;

bool _alive(Entry row, int now) {
  final age = now - row.time;
  return age >= 0 &&
      age < (row.sample.signal.level == Level.normal ? _day : 14 * _day);
}

List<int> _encode(Entry row) => [
  row.time,
  row.operation,
  row.count,
  row.sample.area.index,
  row.sample.signal.index,
  row.sample.route.index,
  row.sample.fault.index,
  row.sample.nativeCode,
];
Entry _decode(Object? raw) {
  if (raw is! List || raw.length != 8 || !raw.every((v) => v is int)) {
    throw const FormatException();
  }
  final r = raw.cast<int>();
  if (r[0] < 0 ||
      r[0] > 9999999999999 ||
      r[1] < 1 ||
      r[1] > 999999999 ||
      r[2] < 1 ||
      r[2] > 999999 ||
      !_safeCode(r[7])) {
    throw const FormatException();
  }
  return (
    time: r[0],
    operation: r[1],
    count: r[2],
    sample: (
      area: Area.values[r[3]],
      signal: Signal.values[r[4]],
      route: RouteTag.values[r[5]],
      fault: Fault.values[r[6]],
      nativeCode: r[7],
    ),
  );
}

Future<List<Entry>> _read(String path) async {
  final file = File(path);
  if (!await file.exists()) return [];
  if (await file.length() > maxDiagnosticBytes) throw const FormatException();
  final root = jsonDecode(await file.readAsString());
  if (root is! List ||
      root.length != 2 ||
      root[0] != 1 ||
      root[1] is! List ||
      (root[1] as List).length > _maxRows) {
    throw const FormatException();
  }
  return (root[1] as List).map(_decode).toList();
}

Future<void> _write(String path, List<Entry> rows) async {
  final bytes = utf8.encode(jsonEncode([1, rows.map(_encode).toList()]));
  if (bytes.length > maxDiagnosticBytes) throw const FormatException();
  final temp = File('$path.tmp');
  try {
    await temp.writeAsBytes(bytes, flush: true);
    await temp.rename(path);
  } finally {
    if (await temp.exists()) await temp.delete();
  }
}

// Keep isolate captures independent of the journal's timers and callbacks.
Future<List<Entry>> _readOffThread(String path) =>
    Isolate.run(() => _read(path));
Future<void> _writeOffThread(String path, List<Entry> rows) =>
    Isolate.run(() => _write(path, rows));

final appJournal = DiagnosticJournal();

class DiagnosticJournal {
  DiagnosticJournal({this.clock = DateTime.now});
  final DateTime Function() clock;
  final _rows = <int, Entry>{};
  final _normal = Queue<int>();
  final _operations = <Area, int>{};
  int _serial = 0, _key = 0;
  RouteTag route = RouteTag.launch;
  String? _path;
  Timer? _timer, _expiry;
  Future<void>? _writing;
  bool _dirty = false, _closed = false;
  bool storageProblem = false;
  int get _now => clock().millisecondsSinceEpoch;
  int _next() => _serial = _serial % 999999999 + 1;

  Future<void> start() async {
    try {
      final directory = await _channel
          .invokeMethod<String>('diagnosticDirectory')
          .timeout(const Duration(seconds: 3));
      if (directory == null || !directory.startsWith('/')) {
        storageProblem = true;
        return;
      }
      await attach(File('$directory/events-v1.json'));
    } catch (_) {
      storageProblem = true;
    }
  }

  Future<void> attach(File file) async {
    final path = file.path;
    List<Entry> old = [];
    try {
      old = await _readOffThread(path);
    } catch (_) {
      storageProblem = true;
    }
    if (_closed) return;
    final early = _rows.values.toList();
    _rows.clear();
    _normal.clear();
    final now = _now;
    for (final row in old) {
      if (row.operation > _serial) _serial = row.operation;
      if (_alive(row, now)) _append(row);
    }
    final shift = _serial;
    for (final row in early) {
      final op = (row.operation + shift - 1) % 999999999 + 1;
      _append((
        time: row.time,
        operation: op,
        count: row.count,
        sample: row.sample,
      ));
      _operations[row.sample.area] = op;
      if (op > _serial) _serial = op;
    }
    _path = path;

    _schedule();
    _expiry = Timer.periodic(const Duration(minutes: 10), (_) {
      _prune();
    });
  }

  void _append(Entry row) {
    final key = ++_key;
    _rows[key] = row;
    if (row.sample.signal.level == Level.normal) _normal.add(key);
    if (_rows.length > _maxRows) {
      _rows.remove(_normal.isEmpty ? _rows.keys.first : _normal.removeFirst());
    }
  }

  void _prune() {
    final now = _now;
    final before = _rows.length;
    _rows.removeWhere((_, row) => !_alive(row, now));
    if (before != _rows.length) {
      _normal.removeWhere((k) => !_rows.containsKey(k));
      _schedule();
    }
  }

  void add(
    Area area,
    Signal signal, {
    Fault? fault,
    int nativeCode = -1,
    RouteTag? via,
  }) {
    if (_closed) return;
    try {
      final now = _now;
      final sample = (
        area: area,
        signal: signal,
        route: via ?? route,
        nativeCode: _safeCode(nativeCode) ? nativeCode : -1,
        fault:
            fault ??
            switch (signal) {
              Signal.timeout => Fault.timeout,
              Signal.invalid => Fault.invalid,
              Signal.failed || Signal.showFailed => Fault.failure,
              Signal.unavailable => Fault.unavailable,
              Signal.pending => Fault.pending,
              Signal.noInventory => Fault.noFill,
              Signal.restricted => Fault.denied,
              Signal.sdkError || Signal.unknown => Fault.unknown,
              _ => Fault.none,
            },
      );
      final last = _rows[_key];
      if (last != null &&
          last.sample == sample &&
          last.count < 999999 &&
          _alive(last, now) &&
          now - last.time < 60000) {
        _rows[_key] = (
          time: last.time,
          operation: last.operation,
          count: last.count + 1,
          sample: sample,
        );
      } else {
        if ({
          Signal.start,
          Signal.request,
          Signal.open,
          Signal.read,
          Signal.write,
          Signal.recover,
          Signal.save,
        }.contains(signal)) {
          _operations[area] = _next();
        }
        final op = _operations[area] ??= _next();
        _append((time: now, operation: op, count: 1, sample: sample));
      }
      _schedule();
    } catch (_) {
      storageProblem = true;
    }
  }

  Future<T> observe<T>(
    Area area,
    Signal signal,
    Future<T> Function() action, {
    bool Function(Object)? cancelled,
  }) async {
    final via = area == Area.backup ? RouteTag.backup : route;
    add(area, signal, via: via);
    try {
      final result = await action();
      add(area, Signal.success, via: via);
      return result;
    } catch (e) {
      add(
        area,
        cancelled?.call(e) == true ? Signal.cancel : Signal.failed,
        via: via,
      );
      rethrow;
    }
  }

  void _schedule() {
    _dirty = true;
    if (_path == null || _closed || _writing != null) return;
    _timer ??= Timer(const Duration(seconds: 3), () {
      _timer = null;
      unawaited(flush());
    });
  }

  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    final path = _path;
    if (path == null || _closed) return;
    if (_writing != null) {
      await _writing;
      if (_dirty) await flush();
      return;
    }
    _prune();
    if (!_dirty) return;
    _dirty = false;
    final rows = _rows.values.toList();
    try {
      await (_writing = _writeOffThread(path, rows).catchError((Object _) {
        storageProblem = true;
      }));
    } catch (_) {
      storageProblem = true;
    } finally {
      _writing = null;
      if (_dirty) _schedule();
    }
  }

  List<Entry> snapshot() {
    _prune();
    return _rows.values.toList(growable: false);
  }

  void close() {
    _closed = true;
    _timer?.cancel();
    _expiry?.cancel();
  }
}

class DiagnosticReport {
  DiagnosticReport(this.rows, this.state, {this.storageProblem = false});
  final List<Entry> rows;
  final DeviceState state;
  final bool storageProblem;
  int count(Level level, [Area? area]) => rows
      .where(
        (r) =>
            r.sample.signal.level == level &&
            (area == null || r.sample.area == area),
      )
      .fold<int>(
        storageProblem &&
                level == Level.warning &&
                (area == null || area == Area.system)
            ? 1
            : 0,
        (n, r) => n + r.count,
      );

  Future<String> export() async {
    String? version, os;
    try {
      version = await _channel
          .invokeMethod<String>('appVersion')
          .timeout(const Duration(seconds: 2));
      os = await _channel
          .invokeMethod<String>('diagnosticOS')
          .timeout(const Duration(seconds: 2));
    } catch (_) {}
    Signal? current;
    if (Platform.isIOS) {
      try {
        current = switch (await _channel
            .invokeMethod<String>('diagnosticATT')
            .timeout(const Duration(seconds: 2))) {
          'authorized' => Signal.authorized,
          'denied' => Signal.denied,
          'restricted' => Signal.restricted,
          'notDetermined' => Signal.undetermined,
          _ => Signal.unknown,
        };
      } catch (_) {}
    }
    return encode(version, os, att: current);
  }

  String encode(String? version, String? os, {Signal? att}) {
    final totals = {for (final a in Area.values) a.name: <String, int>{}};
    for (final row in rows) {
      final counts = totals[row.sample.area.name]!;
      counts.update(
        row.sample.signal.name,
        (n) => n + row.count,
        ifAbsent: () => row.count,
      );
    }
    final app = RegExp(r'^(\d{1,4}\.\d{1,4}\.\d{1,4}) \((\d{1,10})\)$')
        .firstMatch(version ?? '');
    return jsonEncode({
      'schema': 'oshaberi.codex.diagnostics.v1',
      'generatedUTC': DateTime.now().toUtc().toIso8601String(),
      'app': app?.group(1) ?? 'unknown',
      'build': app?.group(2) ?? 'unknown',
      'os': Platform.isIOS
          ? 'iOS'
          : Platform.isAndroid
          ? 'Android'
          : 'test',
      'osVersion': RegExp(r'^\d{1,3}(\.\d{1,3}){0,3}$').hasMatch(os ?? '')
          ? os
          : 'unknown',
      'subscription': state.subscription.name,
      'att': (att ?? state.att).name,
      'sdk': state.sdk.name,
      'stock': {
        'banner': state.banner.name,
        'interstitial': state.interstitial.name,
        'rewarded': state.rewarded.name,
      },
      'storageProblem': storageProblem,
      'counts': {for (final l in Level.values) l.name: count(l)},
      'summary': totals,
      'errors': {for (final f in Fault.values) '${f.number}': f.meaning},
      'columns': [
        'utc',
        'operation',
        'route',
        'area',
        'result',
        'level',
        'count',
        'error',
        'sdkCode',
      ],
      'events': [
        for (final r in rows)
          [
            DateTime.fromMillisecondsSinceEpoch(
              r.time,
              isUtc: true,
            ).toIso8601String(),
            r.operation,
            r.sample.route.name,
            r.sample.area.name,
            r.sample.signal.name,
            r.sample.signal.level.name,
            r.count,
            r.sample.fault.number,
            if (r.sample.nativeCode >= 0) r.sample.nativeCode else null,
          ],
      ],
    });
  }
}
