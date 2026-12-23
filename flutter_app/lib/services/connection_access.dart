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
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  try {
    return await (() async {
      final request = await client.getUrl(
        Uri.https('www.apple.com', '/library/test/success.html'),
      );
      request.followRedirects = false;
      request.headers.set('Cache-Control', 'no-cache, no-store');
      final response = await request.close();
      return response.statusCode == 200;
    })().timeout(const Duration(milliseconds: 4500));
  } finally {
    client.close(force: true);
  }
}

class DiaryConnection extends ChangeNotifier {
  DiaryConnection(this.probe, this.plan) {
    plan.addListener(_membership);
    unawaited(check());
  }
  final Future<bool> Function() probe;
  final Subscription plan;
  Timer? _pulse;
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
    if (!value) {
      notifyListeners();
      unawaited(check(force: true));
    }
  }

  void _membership() {
    if (!_foreground || _online) return;
    if (!plan.active && _grace) {
      _grace = false;
      notifyListeners();
    }
    if (plan.active && !_grace && !checking) unawaited(check());
  }

  void foreground(bool value) {
    if (_foreground == value) return;
    _foreground = value;
    _epoch++;
    _pulse?.cancel();
    checking = false;
    _online = _grace = false;
    if (value) unawaited(check());
  }

  Future<void> check({bool force = false}) async {
    if (!_foreground || checking && !force) return;
    final token = ++_epoch;
    _pulse?.cancel();
    checking = true;
    notifyListeners();
    bool online = false;
    for (int attempt = 0; attempt < 2; attempt++) {
      try {
        online = await probe().timeout(const Duration(seconds: 5));
        break;
      } catch (_) {
        if (token != _epoch) return;
      }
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
    _pulse = Timer(Duration(seconds: online ? 30 : 10), check);
    notifyListeners();
    if (reconnected && !plan.busy && plan.configured) unawaited(plan.refresh());
  }

  @override
  void dispose() {
    _foreground = false;
    _epoch++;
    _pulse?.cancel();
    plan.removeListener(_membership);
    super.dispose();
  }
}
