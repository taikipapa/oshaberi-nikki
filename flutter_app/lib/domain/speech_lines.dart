import 'dart:math' as math;

import 'voice_noise.dart';

/// Decides where spoken words go to a new line.
///
/// Recognizers can hold words back for two seconds while someone is still
/// speaking, so a pause is measured from the microphone level and not from
/// when words arrive.
class SpeechLines {
  SpeechLines({DateTime Function()? now}) : _now = now ?? DateTime.now;
  final DateTime Function() _now;

  static const pause = Duration(seconds: 1);

  /// Words that arrive this soon after speech resumes were said before it.
  static const _late = Duration(milliseconds: 300);

  /// A line shorter than this goes on, so "えーと" is not left alone.
  static const shortest = 10;

  /// Speech without a pause breaks at the first sentence end after this.
  static const longest = 40;

  VoiceNoiseGate _gate = VoiceNoiseGate();
  String _before = '';
  String _raw = '';
  int _start = 0;
  int _loud = 0;
  DateTime? _heard;
  final _marks = <_Mark>[];

  void begin(String before) {
    _gate = VoiceNoiseGate();
    _before = before.substring(before.lastIndexOf('\n') + 1);
    _raw = '';
    _start = _loud = 0;
    _heard = null;
    _marks.clear();
  }

  void level(double value) {
    _loud = _gate.apply(value) > 0 ? _loud + 1 : 0;
    // One loud sample alone is a click, not a voice.
    if (_loud < 2) return;
    final now = _now();
    final heard = _heard;
    if (heard != null && now.difference(heard) >= pause && _raw.isNotEmpty) {
      _marks.add(_Mark(_raw.length, now));
    }
    _heard = now;
  }

  /// [raw] is everything said in this take. [start] is where the recognizer
  /// began its latest sentence, when it tells.
  String words(String raw, {int start = 0}) {
    final now = _now();
    if (raw != _raw) {
      for (final mark in _marks) {
        mark.at = !mark.known && now.difference(mark.time) <= _late
            ? raw.length
            : _moved(_raw, raw, mark.at);
      }
      _raw = raw;
    }
    if (start > _start) {
      final last = _marks.isEmpty ? null : _marks.last;
      if (_heard == null) {
        // This phone reports no level. Its own sentence is the best sign.
        _marks.add(_Mark(start, now, known: true));
      } else if (last != null &&
          now.difference(last.time) <= const Duration(seconds: 3)) {
        last.at = start;
        last.known = true;
      }
    }
    _start = start;
    return _render();
  }

  static const _ending = 'でした|ました|ません|ましょう|でしょう|です|ます';
  static final _endings = RegExp('(?:$_ending)(?:よね|[よねか])?');
  static final _ended = RegExp('(?:(?:$_ending)(?:よね|[よねか])?|[。！？])\$');
  // ですけど, ましたら and the like are still the same sentence.
  static final _continues = RegExp(
    '^(?!でも|しかし|しかも|とても|とにかく|もう|もし|なので|なんか|だから|だけど|はい)'
    '[がけかのしとっらりぐでてはもをにへねよなだ、。！？]',
  );
  static final _never = RegExp('^(?:$_ending|[ーっゃゅょぁぃぅぇぉんをッャュョァィゥェォン、。！？])');

  String _render() {
    final raw = _raw;
    final cuts = {for (final mark in _marks) _tidy(raw, mark.at)};
    final out = StringBuffer();
    var line = _before.length;
    if (line >= shortest && raw.isNotEmpty) {
      out.write('\n');
      line = 0;
    }
    for (var i = 0; i < raw.length; i++) {
      final paused = line >= shortest && cuts.contains(i);
      if (paused ||
          line >= longest &&
              _ended.hasMatch(raw.substring(math.max(0, i - 8), i)) &&
              !_continues.hasMatch(raw.substring(i))) {
        out.write('\n');
        line = 0;
      }
      if (line == 0 && raw[i] == ' ') continue;
      out.write(raw[i]);
      line++;
    }
    return out.toString();
  }

  /// Late words can leave a mark inside まし|た. Finish that word first.
  static int _tidy(String raw, int at) {
    for (final match in _endings.allMatches(raw)) {
      if (match.start < at && at < match.end) at = match.end;
    }
    while (at < raw.length) {
      final match = _never.firstMatch(raw.substring(at));
      if (match == null) break;
      at += match.end;
    }
    return at;
  }

  /// Where position [at] of [old] is after the recognizer rewrote it.
  static int _moved(String old, String next, int at) {
    final most = math.min(old.length, next.length);
    var head = 0;
    while (head < most && old[head] == next[head]) {
      head++;
    }
    if (at <= head) return at;
    var tail = 0;
    while (tail < most - head &&
        old[old.length - 1 - tail] == next[next.length - 1 - tail]) {
      tail++;
    }
    if (at >= old.length - tail) return at + next.length - old.length;
    final a = old.substring(head, old.length - tail);
    final b = next.substring(head, next.length - tail);
    at -= head;
    if (a.length * b.length > 250000) {
      return head + (at * b.length / a.length).round();
    }
    // Follow the letters both versions share.
    final same = [
      for (var i = 0; i <= a.length; i++) List.filled(b.length + 1, 0),
    ];
    for (var i = a.length - 1; i >= 0; i--) {
      for (var j = b.length - 1; j >= 0; j--) {
        same[i][j] = a[i] == b[j]
            ? same[i + 1][j + 1] + 1
            : math.max(same[i + 1][j], same[i][j + 1]);
      }
    }
    // Letters before the mark and the first after it leave a gap between
    // them. New letters there belong with the shared side they touch.
    var i = 0, j = 0, from = 0, fromOld = 0, to = b.length, toOld = a.length;
    while (i < a.length && j < b.length) {
      if (a[i] == b[j]) {
        if (i < at) {
          from = j + 1;
          fromOld = i + 1;
        } else {
          to = j;
          toOld = i;
          break;
        }
        i++;
        j++;
      } else if (same[i + 1][j] >= same[i][j + 1]) {
        i++;
      } else {
        j++;
      }
    }
    if (fromOld == at) return head + from;
    if (toOld == at) return head + to;
    return head +
        from +
        ((at - fromOld) * (to - from) / (toOld - fromOld)).round();
  }
}

class _Mark {
  _Mark(this.at, this.time, {this.known = false});
  int at;

  /// The recognizer itself said a sentence began here.
  bool known;
  final DateTime time;
}
