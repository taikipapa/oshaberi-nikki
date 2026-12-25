import 'dart:math' as math;

/// Joins what a recognizer reports into one growing text.
///
/// A recognizer normally resends its whole hypothesis, so a new piece replaces
/// the last one. After a pause some of them silently forget the earlier words
/// and send only the new sentence. Those earlier words must stay.
class SpeechJoin {
  SpeechJoin({DateTime Function()? now}) : _now = now ?? DateTime.now;
  final DateTime Function() _now;

  /// Confirmed words, then words this round forgot, then the live hypothesis.
  String _committed = '';
  String _kept = '';
  String _piece = '';
  int? _round;
  int _utterance = 0;
  DateTime? _changed;

  String get text => '$_committed$_kept$_piece';

  /// Where the sentence being recognized now began.
  int get start => _committed.length + _kept.length;

  void clear() {
    _committed = _kept = _piece = '';
    _round = null;
    _utterance = 0;
    _changed = null;
  }

  /// [utterance] goes up when the recognizer reports that a new sentence began.
  String add(
    String words, {
    required int round,
    int utterance = 0,
    bool last = false,
  }) {
    // Google separates sentences with a space that Japanese does not use.
    words = words.trimLeft();
    if (_round != round) {
      _commit();
      _round = round;
      _utterance = utterance;
    }
    if (words.trim().isEmpty) {
      if (last) _commit();
      return text;
    }
    final now = _now();
    final quiet = _changed == null
        ? Duration.zero
        : now.difference(_changed!).abs();
    if (words != _piece) {
      if (_kept.isNotEmpty && _covers(words, '$_kept$_piece')) {
        // The recognizer sent everything again, including the kept words.
        _kept = '';
        _piece = words;
      } else if (last && _piece.contains(words)) {
        // A final result with fewer words than were shown loses nothing.
      } else {
        if (_restarted(_piece, words, quiet, utterance != _utterance)) {
          _kept += _piece;
          _utterance = utterance;
        }
        _piece = words;
      }
      _changed = now;
    }
    if (last) {
      _commit();
      _utterance = utterance;
    }
    return text;
  }

  void _commit() {
    _committed = text;
    _kept = _piece = '';
    _changed = null;
  }

  static bool _restarted(String old, String next, Duration quiet, bool begun) {
    if (old.isEmpty) return false;
    // A late correction of the last sentence is similar and not shorter.
    if (begun && next.length < old.length) return true;
    final short = next.length * 2 <= old.length;
    final paused = quiet >= const Duration(milliseconds: 500);
    // Growing text fell back to a short start. Without a pause a shorter
    // beginning of the same words is only a correction.
    if (short && (paused || (old.length >= 6 && !old.startsWith(next)))) {
      return true;
    }
    // A whole new sentence can also arrive at once after a pause.
    return (begun || quiet >= const Duration(milliseconds: 1000)) &&
        _shared(old, next) * 3 < math.min(old.length, next.length);
  }

  static bool _covers(String next, String all) =>
      next.length * 5 >= all.length * 4 &&
      _shared(all, next) * 5 >= all.length * 4;

  /// Length of the longest common subsequence.
  static int _shared(String a, String b) {
    var row = List.filled(b.length + 1, 0);
    for (var i = 0; i < a.length; i++) {
      final next = List.filled(b.length + 1, 0);
      for (var j = 0; j < b.length; j++) {
        next[j + 1] = a.codeUnitAt(i) == b.codeUnitAt(j)
            ? row[j] + 1
            : math.max(next[j], row[j + 1]);
      }
      row = next;
    }
    return row[b.length];
  }
}
