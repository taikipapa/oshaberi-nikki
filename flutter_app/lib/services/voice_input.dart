import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/speech_draft.dart';

/// Both native implementations attach the originating token to every callback.
/// A permission dialog, stale result or error cannot take over a later session.
class VoiceInput extends ChangeNotifier {
  VoiceInput({MethodChannel? channel})
    : channel = channel ?? const MethodChannel('com.daitaina.oshaberi/voice') {
    // A replacement editor can mount before the previous editor disposes.
    _owners[this.channel.name] = this;
    this.channel.setMethodCallHandler(_event);
  }
  static final _owners = <String, VoiceInput>{};
  final MethodChannel channel;
  final SpeechDraft draft = SpeechDraft();
  int? _draftToken;
  String? _nativeToken;
  bool _busy = false;
  bool _disposed = false;
  bool _finalReceived = false;
  bool _ready = false;
  final _levels = StreamController<double>.broadcast(sync: true);
  late final Stream<double> levels = _levels.stream;
  bool _ending = false;
  bool get ending => active && _ending;

  String? message;
  Completer<void>? _terminal;
  Future<void>? _stopping;
  bool get active => draft.active;
  bool get recognizing => active && _ready && !_ending;
  bool get busy => _busy || _stopping != null;
  bool get preparing => _busy && _stopping == null && active;
  String get text => draft.visible;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<void> _event(MethodCall call) async {
    if (_disposed || call.method != 'event') return;
    final args = Map<String, dynamic>.from(call.arguments as Map);
    if (args['token'] != _nativeToken) return;
    final token = _draftToken;
    if (token == null) return;
    if (args['ready'] == true) _ready = true;
    final level = args['level'];
    if (level is num) {
      if (recognizing && level.isFinite) {
        _levels.add(level.clamp(0, 1).toDouble());
      }
      if (args.length == 2) return; // Meter samples never rebuild the editor.
    }
    if (args['ending'] == true) _ending = true;
    if (args['text'] is String) {
      final words = args['text'] as String;
      if (words.trim().isNotEmpty) _ready = true;
      if (words.trim().isNotEmpty || draft.preview.isEmpty) {
        draft.result(token, words);
      }
      _finalReceived = args['final'] == true && words.trim().isNotEmpty;
    }
    if (args['done'] == true) {
      if (!_finalReceived && draft.preview.isNotEmpty) {
        message = '途中の文字を残しました\n内容を確認してください';
      }
      draft.finish(token);
      _draftToken = null;
      _nativeToken = null;
      if (!(_terminal?.isCompleted ?? true)) _terminal!.complete();
    }
    _notify();
  }

  Future<void> start(
    String baseline, {
    int remainingMs = 60000,
    bool longForm = false,
    int? selectionStart,
    int? selectionEnd,
  }) async {
    if (busy || active || _disposed) return;
    _busy = true;
    message = null;
    _finalReceived = false;
    _ready = false;
    _ending = false;
    draft.replace(baseline);
    final token = draft.begin(
      selectionStart: selectionStart,
      selectionEnd: selectionEnd,
    );
    final nativeToken = '${DateTime.now().microsecondsSinceEpoch}-$token';
    _draftToken = token;
    _nativeToken = nativeToken;
    _terminal = Completer<void>();
    _notify();
    try {
      final started = await channel.invokeMethod<bool>('start', {
        'token': nativeToken,
        'locale': 'ja-JP',
        'remainingMs': remainingMs,
        'longForm': longForm,
      });
      if (_disposed || _nativeToken != nativeToken) return;
      if (started != true) {
        draft.finish(token);
        _draftToken = null;
        _nativeToken = null;
        message = 'マイクまたは音声認識を利用できません\n文字入力で続けられます';
      }
    } catch (_) {
      if (_nativeToken == nativeToken) {
        draft.finish(token);
        _draftToken = null;
        _nativeToken = null;
        message = '音声入力を利用できません\n入力内容は残っています';
      }
    } finally {
      if (_nativeToken == nativeToken || _nativeToken == null) _busy = false;
      _notify();
    }
  }

  Future<void> stop() {
    final current = _stopping;
    if (current != null) return current;
    final future = _stop();
    _stopping = future;
    return future.whenComplete(() {
      _stopping = null;
      _notify();
    });
  }

  Future<void> _stop() async {
    final nativeToken = _nativeToken;
    final token = _draftToken;
    if (nativeToken == null || token == null) return;
    _busy = _ending = true;
    _notify();
    try {
      await channel
          .invokeMethod<void>('stop', {'token': nativeToken})
          .timeout(const Duration(seconds: 1));
      if (!(_terminal?.isCompleted ?? true)) {
        await _terminal!.future.timeout(const Duration(seconds: 5));
      }
    } catch (_) {
      if (draft.preview.isNotEmpty) message = '途中の文字を残しました\n内容を確認してください';
    } finally {
      // Invalidate before cancel; its callbacks cannot alter this or a new draft.
      if (_nativeToken == nativeToken) {
        draft.finish(token);
        _draftToken = null;
        _nativeToken = null;
      }
      try {
        await channel
            .invokeMethod<void>('cancel', {'token': nativeToken})
            .timeout(const Duration(seconds: 1));
      } catch (_) {}
      _busy = false;
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_levels.close());
    final nativeToken = _nativeToken;
    final token = _draftToken;
    _nativeToken = null;
    _draftToken = null;
    if (token != null) draft.finish(token);
    if (identical(_owners[channel.name], this)) {
      _owners.remove(channel.name);
      channel.setMethodCallHandler(null);
    }
    if (nativeToken != null) {
      unawaited(
        channel
            .invokeMethod<void>('cancel', {'token': nativeToken})
            .catchError((_) {}),
      );
    }
    super.dispose();
  }
}
