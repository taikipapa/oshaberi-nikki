part of 'ads.dart';

const _ttl = Duration(minutes: 55);
Duration _delay(int failures) =>
    Duration(seconds: (30 << failures.clamp(0, 4)).clamp(30, 300));

// One slot per format. Taking an ad transfers exclusive disposal to the presenter.
class _Stock<T extends Ad> {
  _Stock(this.owner, this.name, this.load);
  final DiaryAds owner;
  final Area name;
  final Future<void> Function(void Function(T), void Function(LoadAdError))
  load;
  T? _ad;
  DateTime? _at;
  Timer? _expiry, _retry;
  Future<void>? _pending;
  int _failures = 0;
  Signal get inventory => fresh
      ? Signal.ready
      : _pending != null
      ? Signal.loading
      : _retry != null
      ? Signal.retry
      : Signal.noInventory;
  bool get fresh {
    if (_ad == null) return false;
    final age = owner.clock().difference(_at!);
    return !age.isNegative && age < _ttl;
  }

  T? take() {
    _expiry?.cancel();
    final ad = _ad;
    _ad = null;
    _at = null;
    return ad;
  }

  void discard() {
    final ad = take();
    if (ad != null) unawaited(ad.dispose());
  }

  void stop() {
    _pending = null;
    _retry?.cancel();
    _retry = null;
  }

  void failed() {
    if (!owner._running || _retry != null || _ad != null) return;
    final delay = _delay(_failures++);
    owner._log(name, Signal.retry, retrySeconds: delay.inSeconds);
    _retry = Timer(delay, () {
      _retry = null;
      unawaited(prepare());
    });
  }

  Future<void> prepare({bool recheckTracking = false}) {
    if (!owner._eligible || _retry != null || fresh) return Future.value();
    final pending = _pending;
    if (pending != null) return pending;
    discard();
    final future = _fill(recheckTracking);
    _pending = future;
    return future.whenComplete(() {
      if (identical(_pending, future)) _pending = null;
    });
  }

  Future<void> _fill(bool recheckTracking) async {
    final epoch = owner._entitlementEpoch, foreground = owner._foregroundEpoch;
    bool current() =>
        owner._eligible &&
        epoch == owner._entitlementEpoch &&
        foreground == owner._foregroundEpoch;
    final ready = await (recheckTracking ? owner.initialize() : owner._ready());
    if (!ready || !current() || !owner._allowed) {
      if (current()) failed();
      return;
    }
    owner._log(name, Signal.request);
    final ad = await owner._loadFullScreen<T>(name, load);
    final valid = ad == null || await owner._validatePrivacy();
    if (!valid || !current() || !owner._allowed || _ad != null) {
      if (ad != null) unawaited(ad.dispose());
      if (current()) failed();
      return;
    }
    if (ad == null) {
      failed();
      return;
    }
    _ad = ad;
    _at = owner.clock();
    _failures = 0;
    owner._log(name, Signal.ready);
    if (owner._managed) {
      _expiry = Timer(_ttl, () {
        discard();
        owner._log(name, Signal.expired);
        unawaited(prepare());
      });
    }
  }
}
