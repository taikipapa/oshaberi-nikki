import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'subscription.dart';

Future<bool> checkInternet() async {
  if (Platform.isAndroid) {
    return await const MethodChannel('com.daitaina.oshaberi/links')
            .invokeMethod<bool>('internetStatus') ??
        false;
  }
  return checkReachability(_request);
}

@visibleForTesting
Future<bool> checkReachability(Future<int> Function(Uri) request) async {
  for (final endpoint in [
    (Uri.https('www.apple.com', '/library/test/success.html'), 200),
    (Uri.https('connectivitycheck.gstatic.com', '/generate_204'), 204),
  ]) {
    try {
      final status = await request(endpoint.$1)
          .timeout(const Duration(seconds: 2));
      if (status == endpoint.$2) return true;
    } catch (_) {
      // A single unavailable host does not establish a network outage.
    }
  }
  return false;
}

Future<int> _request(Uri uri) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 2);
  try {
    return await (() async {
      final request = await client.getUrl(uri);
      request.followRedirects = false;
      request.headers.set('Cache-Control', 'no-cache, no-store');
      final response = await request.close();
      return response.statusCode;
    })().timeout(const Duration(seconds: 2));
  } finally {
    client.close(force: true);
  }
}

class DiaryConnection extends ChangeNotifier {
  DiaryConnection(this.probe, this.plan, {this.clock = DateTime.now}) {
    plan.addListener(_membership);
    unawaited(check());
  }
  final Future<bool> Function() probe;
  final Subscription plan;
  final DateTime Function() clock;
  Timer? _midnight;
  DateTime? _day;
  bool _foreground = true, _online = false, _grace = false, _editing = false;
  bool showing = false, checking = false;
  int _epoch = 0;
  bool get allowed => _online || (_grace && plan.active);
  bool get blocked => showing && !allowed && !_editing;

  void reveal() {
    if (showing) return;
    showing = true;
    notifyListeners();
  }

  void edit(bool value) {
    if (_editing == value) return;
    _editing = value;
    if (!value) notifyListeners();
  }

  void _membership() {
    if (_online || checking) return;
    if (!plan.active) {
      _grace = false;
      notifyListeners();
    } else if (!_grace) {
      unawaited(_verifyGrace(_epoch));
    }
  }

  Future<void> _verifyGrace(int token) async {
    final valid = await plan.offlineAccess().timeout(
      const Duration(seconds: 3),
      onTimeout: () => false,
    );
    if (token != _epoch || _online || checking) return;
    _grace = valid && plan.active;
    notifyListeners();
  }

  void foreground(bool value) {
    if (_foreground == value) return;
    _foreground = value;
    _midnight?.cancel();
    if (value) _checkDay();
  }

  DateTime _date(DateTime now) => DateTime(now.year, now.month, now.day);

  void _checkDay() {
    if (!_foreground) return;
    final now = clock();
    if (_date(now) != _day) {
      unawaited(check(force: true));
    } else {
      _schedule(now);
      notifyListeners();
    }
  }

  void _schedule(DateTime now) {
    _midnight?.cancel();
    final next = DateTime(now.year, now.month, now.day + 1);
    _midnight = Timer(next.difference(now), _checkDay);
  }

  Future<void> check({bool force = false}) async {
    if (!_foreground || checking && !force) return;
    final token = ++_epoch;
    final now = clock();
    _day = _date(now);
    _schedule(now);
    checking = true;
    notifyListeners();
    bool online = false;
    try {
      online = await probe().timeout(const Duration(seconds: 5));
    } catch (_) {
      // A failed probe still permits verified offline entitlement.
    }
    if (token != _epoch) return;
    final grace =
        !online &&
        await plan.offlineAccess().timeout(
          const Duration(seconds: 3),
          onTimeout: () => false,
        );
    if (token != _epoch) return;
    final reconnected = showing && !_online && online;
    _online = online;
    _grace = grace;
    checking = false;
    notifyListeners();
    if (reconnected && _foreground && !plan.busy && plan.configured) {
      unawaited(plan.refresh());
    }
  }

  @override
  void dispose() {
    _foreground = false;
    _epoch++;
    _midnight?.cancel();
    plan.removeListener(_membership);
    super.dispose();
  }
}
