import 'dart:collection';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';

import 'trial_snapshot.dart';

// Only the ad gateway owns this buffer. No routes, raw SDK strings or identifiers.
enum Area { subscription, tracking, sdk, banner, interstitial, rewarded }

enum Level { normal, caution, warning }

enum Signal {
  start('初期化開始'),
  ready('準備済み'),
  request('読み込み要求'),
  display('表示要求'),
  shown('表示確認'),
  close('表示終了'),
  earned('報酬獲得'),
  expired('在庫の使用期限終了'),
  loading('読み込み中'),
  active('加入中のため広告停止'),
  free('無料確認済み'),
  sample('テスト広告のみ許可'),
  verify('購読の確認中は広告停止'),
  authorized('ATT許可'),
  denied('ATT拒否・限定広告'),
  notApplicable('対象外'),
  background('アプリ非アクティブ'),
  busy('別の表示処理中'),
  obscured('画面またはキーボードにより非表示'),
  notVisible('表示先が無効または条件変更'),
  dailyLimit('当日の表示上限'),
  narrow('バナーの表示幅不足'),
  unavailable('未準備または利用不可', Level.caution),
  retry('再試行待ち', Level.caution),
  restricted('ATT制限で広告停止', Level.caution),
  undetermined('ATT未決定で広告停止', Level.caution),
  changed('ATT再確認が必要', Level.caution),
  pending('注文保留のため広告停止', Level.caution),
  unknown('未確認', Level.caution),
  offline('オフラインのため購読未確認', Level.caution),
  noInventory('表示できる在庫なし', Level.caution),
  timeout('応答時間超過', Level.warning),
  failed('処理失敗', Level.warning),
  showFailed('表示失敗', Level.warning),
  invalid('広告設定を確認できない', Level.warning),
  sdkError('広告SDKエラー', Level.warning);

  const Signal(this.meaning, [this.level = Level.normal]);
  final String meaning;
  final Level level;
}

enum Fault {
  none(0, 'エラー番号なし'),
  unavailable(101, '利用不可'),
  timeout(102, '応答期限超過'),
  failure(103, '処理失敗・詳細不明'),
  invalid(104, '広告設定の不一致または取得失敗'),
  pending(105, '購読の判定保留'),
  noFill(106, 'No Fill・この要求に配信可能な広告なし。根本原因は不明'),
  network(107, 'SDKが通信エラーを通知'),
  restricted(108, 'ATT制限'),
  unknown(110, '分類外のSDKエラー'),
  invalidRequest(111, 'SDKが無効な広告要求を通知'),
  internal(112, '広告SDK内部エラー'),
  noStock(113, '端末に表示可能な広告在庫なし。No Fillとは限らない'),
  presentation(114, '広告の表示に失敗。読み込みエラーとは別');

  const Fault(this.number, this.meaning);
  final int number;
  final String meaning;
}

typedef DeviceState = ({
  Signal att,
  Signal sdk,
  Signal banner,
  Signal interstitial,
  Signal rewarded,
  Signal subscription,
});
typedef AdEvent = ({
  DateTime time,
  Area area,
  Signal signal,
  Fault fault,
  int? nativeCode,
  int? retrySeconds,
});

class AdHistory {
  static const capacity = 32;
  final _events = ListQueue<AdEvent>(capacity);
  List<AdEvent> snapshot() => List.unmodifiable(_events);
  void add(
    Area area,
    Signal signal, {
    Fault? fault,
    int? nativeCode,
    int? retrySeconds,
  }) {
    final reason =
        fault ??
        switch (signal) {
          Signal.timeout => Fault.timeout,
          Signal.invalid => Fault.invalid,
          Signal.failed => Fault.failure,
          Signal.showFailed => Fault.presentation,
          Signal.unavailable => Fault.unavailable,
          Signal.pending => Fault.pending,
          Signal.noInventory => Fault.noStock,
          Signal.restricted => Fault.restricted,
          Signal.sdkError => Fault.unknown,
          _ => Fault.none,
        };
    if (_events.length == capacity) _events.removeFirst();
    _events.add((
      time: DateTime.now().toUtc(),
      area: area,
      signal: signal,
      fault: reason,
      nativeCode: nativeCode != null && nativeCode >= 0 && nativeCode <= 43
          ? nativeCode
          : null,
      retrySeconds: const {30, 60, 120, 240, 300}.contains(retrySeconds)
          ? retrySeconds
          : null,
    ));
  }
}

const _channel = MethodChannel('com.daitaina.oshaberi/links');

class DiagnosticReport {
  DiagnosticReport(
    this.rows,
    this.state, {
    this.trial = const TrialSnapshot(PeriodState.notFetched),
    this.checkTrial,
  });
  final TrialSnapshot trial;
  final Future<TrialSnapshot> Function()? checkTrial;
  DiagnosticReport withTrial(TrialSnapshot result) =>
      DiagnosticReport(rows, state, trial: result, checkTrial: checkTrial);
  final List<AdEvent> rows;
  final DeviceState state;
  int count(Level level, [Area? area]) => rows
      .where((r) => r.signal.level == level && (area == null || area == r.area))
      .length;

  Future<String> export() async {
    String? version, os;
    Signal? current;
    try {
      version = await _channel.invokeMethod<String>('appVersion');
      os = await _channel.invokeMethod<String>('diagnosticOS');
      if (Platform.isIOS) {
        // Read-only OS query. Never resolve ATT or initialize an SDK for a report.
        current = switch (await _channel.invokeMethod<String>(
          'diagnosticATT',
        )) {
          'authorized' => Signal.authorized,
          'denied' => Signal.denied,
          'restricted' => Signal.restricted,
          'notDetermined' => Signal.undetermined,
          _ => Signal.unknown,
        };
      }
    } catch (_) {}
    return encode(version, os, att: current);
  }

  String encode(String? version, String? os, {Signal? att}) {
    final app = RegExp(r'^(\d{1,4}\.\d{1,4}\.\d{1,4}) \((\d{1,10})\)$')
        .firstMatch(version ?? '');
    return jsonEncode({
      'schema': 'oshaberi.codex.ads.v3',
      'freeTrial': trial.toJson(),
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
      'adEligibility': state.subscription.name,
      'att': (att ?? state.att).name,
      'lastAdATT': state.att.name,
      'sdk': state.sdk.name,
      'stock': {
        'banner': state.banner.name,
        'interstitial': state.interstitial.name,
        'rewarded': state.rewarded.name,
      },
      'capacity': AdHistory.capacity,
      'counts': {for (final l in Level.values) l.name: count(l)},
      'meanings': {
        for (final s in {
          state.subscription,
          state.att,
          ?att,
          state.sdk,
          state.banner,
          state.interstitial,
          state.rewarded,
          ...rows.map((r) => r.signal),
        })
          s.name: s.meaning,
      },
      'errors': {
        for (final f in rows.map((r) => r.fault).toSet())
          '${f.number}': f.meaning,
      },
      'events': [
        for (final r in rows)
          {
            'utc': r.time.toIso8601String(),
            'area': r.area.name,
            'result': r.signal.name,
            'level': r.signal.level.name,
            'error': r.fault.number,
            if (r.nativeCode != null) 'sdkCode': r.nativeCode,
            if (r.retrySeconds != null) 'retrySeconds': r.retrySeconds,
          },
      ],
    });
  }
}
