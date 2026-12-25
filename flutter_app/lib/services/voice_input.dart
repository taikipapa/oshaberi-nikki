import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../domain/speech_draft.dart';
import '../domain/speech_fillers.dart';
import '../domain/speech_join.dart';
import '../domain/speech_lines.dart';
import '../domain/word_book.dart';

/// Both native implementations attach the originating token to every callback.
/// A permission dialog, stale result or error cannot take over a later session.
class VoiceInput extends ChangeNotifier {
  VoiceInput({MethodChannel? channel, DateTime Function()? now})
    : channel = channel ?? const MethodChannel('com.daitaina.oshaberi/voice'),
      _join = SpeechJoin(now: now),
      _lines = SpeechLines(now: now) {
    // A replacement editor can mount before the previous editor disposes.
    _owners[this.channel.name] = this;
    this.channel.setMethodCallHandler(_event);
  }
  static final _owners = <String, VoiceInput>{};
  final MethodChannel channel;
  final SpeechDraft draft = SpeechDraft();
  final SpeechJoin _join;
  final SpeechLines _lines;
  // Applied to this take's display only. Joining always sees the raw words.
  WordBook _book = WordBook();
  int? _draftToken;
  String? _nativeToken;
  bool _busy = false;
  bool _disposed = false;
  bool _ready = false;
  final _levels = StreamController<double>.broadcast(sync: true);
  late final Stream<double> levels = _levels.stream;
  bool _ending = false;
  bool get ending => active && _ending;

  String? message;
  bool get active => draft.active;
  bool get recognizing => active && _ready && !_ending;
  bool get busy => _busy;
  bool get preparing => _busy && active;
  String get text => draft.visible;

  /// Words of this take are on screen.
  bool get heard => active && draft.preview.trim().isNotEmpty;
  void _notify() {
    if (!_disposed) notifyListeners();
  }

  String _shown(String raw, {int start = 0}) {
    final words = withoutFillers(raw);
    final said = withoutFillers(raw.substring(0, start)).length;
    return _book.apply(
      _lines.words(words, start: said < words.length ? said : words.length),
    );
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
        final value = level.clamp(0, 1).toDouble();
        _lines.level(value);
        _levels.add(value);
      }
      if (args.length == 2) return; // Meter samples never rebuild the editor.
    }
    if (args['ending'] == true) _ending = true;
    if (args['text'] is String) {
      final words = args['text'] as String;
      if (words.trim().isNotEmpty) _ready = true;
      if (words.trim().isNotEmpty || draft.preview.isEmpty) {
        draft.result(token, _shown(words));
      }
    }
    // One recognizer round's own words. Rounds and pauses are joined here so
    // both systems behave the same.
    if (args['piece'] is String) {
      final words = _join.add(
        args['piece'] as String,
        round: args['round'] as int,
        utterance: args['utterance'] as int? ?? 0,
        last: args['final'] == true,
      );
      if (words.isNotEmpty) {
        _ready = true;
        draft.result(token, _shown(words, start: _join.start));
      }
    }
    if (args['done'] == true) {
      draft.finish(token);
      _draftToken = null;
      _nativeToken = null;
    }
    _notify();
  }

  Future<void> start(
    String baseline, {
    int remainingMs = 60000,
    bool longForm = false,
    int? selectionStart,
    int? selectionEnd,
    List<RegisteredWord> words = const [],
  }) async {
    if (busy || active || _disposed) return;
    _busy = true;
    message = null;
    _ready = false;
    _ending = false;
    _join.clear();
    _lines.begin(
      baseline.substring(
        0,
        (selectionStart ?? baseline.length).clamp(0, baseline.length),
      ),
    );
    _book = WordBook(words);
    draft.replace(baseline);
    final token = draft.begin(
      selectionStart: selectionStart,
      selectionEnd: selectionEnd,
    );
    final nativeToken = '${DateTime.now().microsecondsSinceEpoch}-$token';
    _draftToken = token;
    _nativeToken = nativeToken;
    _notify();
    try {
      final started = await channel.invokeMethod<bool>('start', {
        'token': nativeToken,
        'locale': 'ja-JP',
        'remainingMs': remainingMs,
        'longForm': longForm,
        // A recognizer may ignore these. The word book does the real work.
        'hints': [for (final word in words.take(100)) word.word],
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

  /// Stops at once and keeps exactly the words already shown. Late results
  /// are dropped because their token is no longer current.
  Future<void> stop() async {
    final nativeToken = _nativeToken;
    final token = _draftToken;
    if (nativeToken == null || token == null) return;
    draft.finish(token);
    _draftToken = null;
    _nativeToken = null;
    _busy = false;
    unawaited(
      channel
          .invokeMethod<void>('cancel', {'token': nativeToken})
          .catchError((_) {}),
    );
    _notify();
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
