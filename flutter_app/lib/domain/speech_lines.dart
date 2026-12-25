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

  /// Letters in one line of the voice screen on an ordinary phone.
  static const width = 17;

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
  static final _endings = RegExp('(?:$_ending)(?:よね|[よね]|か(?!ら))?');
  static final _ended = RegExp('(?:(?:$_ending)(?:よね|[よねか])?|[。！？])\$');
  // ですけど, ましたら and the like are still the same sentence.
  static final _continues = RegExp(
    '^(?!でも|しかし|しかも|とても|とにかく|もう|もし|なので|なんか|だから|だけど|はい)'
    '[がけかのしとっらりぐでてはもをにへねよなだ、。！？]',
  );
  static final _never = RegExp('^(?:$_ending|[ーっゃゅょぁぃぅぇぉんをッャュョァィゥェォン、。！？])');

  // Said after a pause, these still belong to the words before it. がんばる
  // and からあげ start a sentence of their own.
  static final _joins = RegExp('^(?:を|が(?![んっらー]))');
  static final _verb = RegExp(r'[ただすんいるうくむぶぐつ]$');
  static final _joinsVerb = RegExp(
    '^(?:けれども|けれど|けども|けど|ので|のに|から(?![だいあおっ])|って|'
    'し(?=[、一-鿿々])|と(?=思|言|いう|いっ|おも))',
  );

  /// 知っていると|思います is one phrase, so it ends after its verb.
  static final _quote = RegExp('^(?:思|言(?!葉)|おも[いうっわ]|いいま)');
  static final _quoted = RegExp(
    '^(?:思|言|おも|い)(?:って(?:い?ま(?:す|した)|い?[るた])?|った|う|'
    'い(?:ます|ました|ません(?:でした)?)?|わ(?:れ)?(?:ます|ました|ない|た)?)?[、。！？]*',
  );
  static bool _quotes(String said, String next) =>
      said.length > 1 && said.endsWith('と') && _quote.hasMatch(next);

  // Good places to divide a sentence that is wider than one line.
  static final _clause = RegExp(
    '(?:けれども|けれど|けども|けど|ので|のに|から|たら|ながら|(?:です|ます|した)が|、)\$',
  );
  static final _te = RegExp('(?:て|んで)\$');
  static final _casual = RegExp('(?:った|した|んだ|いた|きた|べた|だよ|だね|たよ|たね)\$');
  static final _particle = RegExp('(?:[はがにへとでも]|まで|より)\$');

  /// Words that start a sentence although they are written in kana.
  static final _opens = RegExp(
    '^(?:とても|でも|もう|また|すごく|しかし|しかも|だから|それ|そして|その|あと|'
    'ちょっと|やっぱり|めっちゃ|たくさん|いっぱい|きょう|あした)',
  );
  static final _solid = RegExp('^[一-鿿々ァ-ヺA-Za-z0-9０-９]');
  static final _suffix = RegExp('^(?:[君様達方]|先生|さん|くん|ちゃん|さま|たち)');
  static final _clauseGoesOn = RegExp('^[はがをにへもねよなのかだっん、。！？ー]');
  // 待って来る and 持って行く are one phrase.
  static final _helper = RegExp('^[来行見欲下頂貰置]');

  /// How well a line may end at [at]. Zero is inside a word or phrase.
  static int _place(String raw, int from, int at) {
    final said = raw.substring(math.max(from, at - 8), at);
    final next = raw.substring(at, math.min(raw.length, at + 8));
    if (_ended.hasMatch(said) && !_continues.hasMatch(next)) return 30;
    if (_quotes(said, next)) return 0;
    final opens = _opens.hasMatch(next);
    if (_clause.hasMatch(said) && (opens || !_clauseGoesOn.hasMatch(next))) {
      return 20;
    }
    if (_suffix.hasMatch(next)) return 0;
    if (said.endsWith('を')) return 8;
    if (!opens && !_solid.hasMatch(next)) return 0;
    if (_te.hasMatch(said)) return _helper.hasMatch(next) ? 0 : 18;
    if (_casual.hasMatch(said)) return opens ? 28 : 12;
    return _particle.hasMatch(said) ? 8 : 0;
  }

  String _render() {
    final raw = _raw;
    if (raw.isEmpty) return '';
    final pauses = {for (final mark in _marks) _tidy(raw, mark.at)};
    final cuts = <int>{};
    var from = 0;
    var used = _before.length;
    if (used >= shortest) {
      from = _tidy(raw, 0, before: _before);
      if (from < raw.length && raw[from] != '\n') cuts.add(from);
      used = 0;
    }
    for (var i = from + 1; i < raw.length; i++) {
      // A recognizer may divide lines itself.
      if (raw[i] == '\n') continue;
      if (raw[i - 1] == '\n') {
        from = i;
        used = 0;
        continue;
      }
      final line = used + i - from;
      final place = _place(raw, from, i);
      int? cut;
      if (line >= shortest && (pauses.contains(i) || place == 30)) {
        cut = i;
      } else if (line >= width) {
        // The next letter would leave the line. Go back to the best place,
        // away from both ends so neither part is a scrap.
        var best = 0;
        for (var k = from + 1; k <= i; k++) {
          final length = used + k - from;
          if (length < 5) continue;
          final worth = pauses.contains(k) ? 25 : _place(raw, from, k);
          if (worth == 0) continue;
          final score = 40 + worth - (length - 12).abs() * 2;
          if (score >= best) {
            best = score;
            cut = k;
          }
        }
      }
      if (cut == null) continue;
      cuts.add(cut);
      from = i = cut;
      used = 0;
    }
    final out = StringBuffer();
    for (var i = 0; i < raw.length; i++) {
      if (cuts.contains(i)) out.write('\n');
      if (raw[i] == ' ' && cuts.contains(i)) continue;
      out.write(raw[i]);
    }
    return out.toString();
  }

  /// Late words can leave a mark inside まし|た. Finish that word first.
  static int _tidy(String raw, int at, {String before = ''}) {
    for (final match in _endings.allMatches(raw)) {
      if (match.start < at && at < match.end) at = match.end;
    }
    while (at < raw.length) {
      final next = raw.substring(at);
      final said = at == 0 ? before : raw.substring(0, at);
      final match =
          (_quotes(said, next) ? _quoted.firstMatch(next) : null) ??
          _joins.firstMatch(next) ??
          (_verb.hasMatch(said) ? _joinsVerb.firstMatch(next) : null) ??
          _never.firstMatch(next);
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
