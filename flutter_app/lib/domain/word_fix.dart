import 'dart:math' as math;

import 'word_book.dart';

/// A word the writer corrected by hand after speaking.
class WordFix {
  const WordFix(this.heard, this.word, {this.reading = ''}) : wrong = false;

  /// [word] was written for [heard] by mistake and was changed back.
  const WordFix.wrong(this.heard, this.word) : reading = '', wrong = true;
  final bool wrong;

  /// What the phone wrote.
  final String heard;
  final String word;

  /// What was typed for [word], when the keyboard showed it.
  final String reading;

  /// Words heard as kana need no reading. The kana are the reading.
  bool get kana => validReading(toHiragana(heard));

  @override
  bool operator ==(Object other) =>
      other is WordFix &&
      other.heard == heard &&
      other.word == word &&
      other.wrong == wrong;
  @override
  int get hashCode => Object.hash(heard, word, wrong);
}

/// Remembers the kana that were typed before a word was converted.
class TypedReadings {
  final _readings = <String, String>{};
  int _start = 0;
  String? _kana;

  void clear() {
    _readings.clear();
    _kana = null;
  }

  /// [from] and [to] are the unconfirmed letters, or null when there are none.
  void see(String text, int? from, int? to, int cursor) {
    if (from != null && to != null && to > from) {
      final part = text.substring(from, to);
      if (validReading(toHiragana(part))) {
        _start = from;
        _kana = toHiragana(part);
        return;
      }
    }
    final kana = _kana;
    final end = to ?? cursor;
    if (kana == null || end <= _start || end > text.length) {
      if (from == null) _kana = null;
      return;
    }
    final word = text.substring(_start, end);
    if (_kanji.hasMatch(word) && !_latin.hasMatch(word)) _readings[word] = kana;
    if (from == null) _kana = null;
  }

  Iterable<MapEntry<String, String>> get entries => _readings.entries;
}

final _kanji = RegExp('[㐀-䶿一-鿿豈-﫿々〆]');
final _latin = RegExp('[A-Za-zＡ-Ｚａ-ｚ]');
final _allKanji = RegExp(r'^[㐀-䶿一-鿿豈-﫿々〆]+$');
final _allHiragana = RegExp(r'^[ぁ-ゖー]+$');
final _allKatakana = RegExp(r'^[ァ-ヶー]+$');
final _name = RegExp(r'^[㐀-䶿一-鿿豈-﫿々〆ぁ-ゖァ-ヶー]+$');
final _title = RegExp('^(?:くん|ちゃん|さん|さま|せんせい|君|様|先生)');
final _titleEnd = RegExp(r'(?:くん|ちゃん|さん|さま|せんせい|君|様|先生)$');
final _after = RegExp(
  '^(?:[はがをにへとでものやねよ、。！？\\s]|たち|から|まで|より|です|だ|なら|など|って|らしい|みたい|\$)',
);
const _longest = 10;

/// The first correction that looks like one word written wrongly. Changes to
/// what was said, such as another verb, are not offered.
WordFix? findWordFix(
  String before,
  String after, {
  List<RegisteredWord> words = const [],
  TypedReadings? typed,
  Set<WordFix> declined = const {},
}) {
  for (final (a, b, c, d) in _changes(before, after)) {
    final fix =
        _known(before, after, a, b, c, d, words) ??
        _latinFix(before, after, a, b, c, d) ??
        _fix(before, after, a, b, c, d, typed);
    if (fix == null || declined.contains(fix)) continue;
    final taken = words.any(
      (w) =>
          w.word == fix.heard ||
          w.mistakes.any(
            (text) =>
                mistakeKey(text) == mistakeKey(fix.heard) ||
                mistakeKey(text) == mistakeKey(fix.word),
          ) ||
          (fix.kana && w.reading == toHiragana(fix.heard)),
    );
    if (!taken) return fix;
  }
  return null;
}

/// The first registered word that was changed back to one of its mistakes,
/// so the writer really said that. 泰生い犬 corrected to 大きい犬 finds 大き.
WordFix? findWrongWord(
  String before,
  String after, {
  List<RegisteredWord> words = const [],
  Set<WordFix> declined = const {},
}) {
  for (final (a, b, c, d) in _changes(before, after)) {
    for (final item in words) {
      for (final match in item.word.allMatches(before)) {
        final left = a - match.start, right = match.end - b;
        if (left < 0 || right < 0 || c < left || d + right > after.length) {
          continue;
        }
        if (before.substring(match.start, a) != after.substring(c - left, c) ||
            before.substring(b, match.end) != after.substring(d, d + right)) {
          continue;
        }
        final said = _bare(after.substring(c - left, d + right));
        // The longest entry is the one that was used.
        final texts = item.mistakes.toList()
          ..sort((x, y) => y.length.compareTo(x.length));
        for (final text in texts) {
          final key = _bare(text);
          if (said != key && !(key.length > 1 && said.startsWith(key))) {
            continue;
          }
          final fix = WordFix.wrong(text, item.word);
          if (!declined.contains(fix)) return fix;
        }
      }
    }
  }
  return null;
}

/// M1 and M 1 are the same mistake.
String _bare(String text) => mistakeKey(text.replaceAll(RegExp(r'\s'), ''));

/// Correcting to a registered word is always a correction of that word, so
/// mixed letters, a single kanji and any following text are fine.
WordFix? _known(
  String before,
  String after,
  int a,
  int b,
  int c,
  int d,
  List<RegisteredWord> words,
) {
  final only = a == b || c == d;
  for (final item in words) {
    final word = item.word;
    // M1 and M-1 differ by one added letter.
    if (only && !_latin.hasMatch(word)) continue;
    for (final match in word.allMatches(after)) {
      final left = c - match.start;
      var right = match.end - d;
      // A title typed together with the word is not part of it.
      if (right < 0 &&
          left >= 0 &&
          match.end > c &&
          _title.stringMatch(after.substring(match.end, d)) ==
              after.substring(match.end, d)) {
        right = 0;
      }
      if (left < 0 || right < 0 || a < left || b + right > before.length) {
        continue;
      }
      if (before.substring(a - left, a) != after.substring(c - left, c) ||
          before.substring(b, b + right) !=
              after.substring(match.end - right, match.end)) {
        continue;
      }
      final heard = before.substring(a - left, b + right);
      // The same sounds never take more letters than the reading. Longer
      // text was rewritten, not misheard.
      if (heard == word ||
          heard.length >
              (item.reading.isEmpty ? word.length * 3 : item.reading.length) ||
          !(_name.hasMatch(heard) || _latinName.hasMatch(heard))) {
        continue;
      }
      final fix = WordFix(heard, word, reading: item.reading);
      if (fix.kana || validMistake(heard)) return fix;
    }
  }
  return null;
}

final _token = RegExp("[A-Za-zＡ-Ｚａ-ｚ0-9０-９\\-‐‑–−－.&'’+]");
final _digits = RegExp('[0-9０-９]');
final _latinName = RegExp(
  "^[A-Za-zＡ-Ｚａ-ｚ0-9０-９\\-‐‑–−－.&'’+ 㐀-䶿一-鿿豈-﫿々〆ぁ-ゖァ-ヶー]+\$",
);

/// Corrections with letters of the alphabet, such as M1 to M-1.
WordFix? _latinFix(String before, String after, int a, int b, int c, int d) {
  final added = '${before.substring(a, b)}${after.substring(c, d)}';
  // Adding a particle after M1 does not correct it.
  if ((a == b || c == d) &&
      added.split('').any((l) => l != ' ' && !_token.hasMatch(l))) {
    return null;
  }
  while (a > 0 &&
      c > 0 &&
      before[a - 1] == after[c - 1] &&
      _token.hasMatch(before[a - 1])) {
    a--;
    c--;
  }
  while (b < before.length &&
      d < after.length &&
      before[b] == after[d] &&
      _token.hasMatch(before[b])) {
    b++;
    d++;
  }
  var heard = before.substring(a, b).trim(),
      word = after.substring(c, d).trim();
  // Words typed after M-1 in the same edit are not part of it.
  if (heard.split('').every(_token.hasMatch)) {
    final own = RegExp('(?:${_token.pattern})+').stringMatch(word);
    if (own != null && _latin.hasMatch(own)) word = own;
  }
  // A number next to the word stays free. iPhone is right for every number.
  while (heard.length > 2 &&
      word.length > 2 &&
      heard[0] == word[0] &&
      _digits.hasMatch(word[0])) {
    heard = heard.substring(1);
    word = word.substring(1);
  }
  final number = RegExp('[0-9０-９]+\$').stringMatch(word);
  if (number != null && heard.endsWith(number)) {
    final h = heard.substring(0, heard.length - number.length);
    final w = word.substring(0, word.length - number.length);
    if (h.length > 1 && w.length > 1 && _latin.hasMatch(w[w.length - 1])) {
      heard = h;
      word = w;
    }
  }
  if (heard == word ||
      word.length < 2 ||
      heard.length > _longest * 2 ||
      word.length > _longest * 2 ||
      !_latin.hasMatch('$heard$word') ||
      _kanji.hasMatch('$heard$word') ||
      !_latinName.hasMatch(heard) ||
      !_latinName.hasMatch(word) ||
      // 5kg to 6kg changes what was said.
      heard.replaceAll(_digits, '') == word.replaceAll(_digits, '')) {
    return null;
  }
  final kana = toHiragana(word);
  final fix = WordFix(heard, word, reading: validReading(kana) ? kana : '');
  return fix.kana || validMistake(heard) ? fix : null;
}

WordFix? _fix(
  String before,
  String after,
  int a,
  int b,
  int c,
  int d,
  TypedReadings? typed,
) {
  if (a == b || c == d) return null;
  var reading = '';
  // The keyboard converted a whole word, even when both share a letter.
  for (final entry in typed?.entries ?? const <MapEntry<String, String>>[]) {
    var word = entry.key, kana = entry.value;
    final title = _titleEnd.firstMatch(word)?[0];
    if (title != null && title.length < word.length) {
      final spoken = const {'君': 'くん', '様': 'さま', '先生': 'せんせい'}[title] ?? title;
      if (!kana.endsWith(spoken)) continue;
      word = word.substring(0, word.length - title.length);
      kana = kana.substring(0, kana.length - spoken.length);
    }
    for (final match in word.allMatches(after)) {
      final left = c - match.start, right = match.end - d;
      if (left < 0 || right < 0 || a - left < 0) continue;
      if (b + right > before.length ||
          before.substring(a - left, a) != after.substring(c - left, c) ||
          before.substring(b, b + right) != after.substring(d, d + right)) {
        continue;
      }
      a -= left;
      c -= left;
      b += right;
      d += right;
      reading = kana;
      break;
    }
    if (reading.isNotEmpty) break;
  }
  if (reading.isEmpty && d - c == 1 && b - a == 1) {
    // One changed letter of 大樹 is not a word by itself.
    bool kanji(int at) =>
        at >= 0 && at < after.length && _kanji.hasMatch(after[at]);
    if (kanji(c - 1) && a > 0) {
      a--;
      c--;
    } else if (kanji(d) && !_title.hasMatch(after.substring(d))) {
      b++;
      d++;
    }
  }
  final heard = before.substring(a, b), word = after.substring(c, d);
  final rest = after.substring(d);
  if (heard == word ||
      heard.length > _longest ||
      word.length > _longest ||
      !_name.hasMatch(heard) ||
      !_name.hasMatch(word)) {
    return null;
  }
  final titled = _title.hasMatch(rest);
  if (!titled) {
    bool plain(String s) =>
        s.length > 1 &&
        (_allKanji.hasMatch(s) ||
            _allHiragana.hasMatch(s) ||
            _allKatakana.hasMatch(s));
    // The phone may write 大き for 泰生. Longer text was rewritten.
    final mixed =
        heard.length > 1 &&
        heard.length <= word.length + 1 &&
        _kanji.hasMatch(heard) &&
        _allKanji.hasMatch(word);
    if (!(plain(heard) || mixed) || !plain(word) || !_after.hasMatch(rest)) {
      return null;
    }
    if (_allHiragana.hasMatch(heard) && _allHiragana.hasMatch(word)) {
      return null;
    }
  }
  final fix = WordFix(
    heard,
    word,
    reading: reading.isNotEmpty
        ? reading
        : validReading(toHiragana(word))
        ? toHiragana(word)
        : '',
  );
  return fix.kana || validMistake(heard) ? fix : null;
}

/// Changed parts as (start, end) in [a] and (start, end) in [b].
List<(int, int, int, int)> _changes(String a, String b) {
  final most = math.min(a.length, b.length);
  var head = 0;
  while (head < most && a[head] == b[head]) {
    head++;
  }
  var tail = 0;
  while (tail < most - head &&
      a[a.length - 1 - tail] == b[b.length - 1 - tail]) {
    tail++;
  }
  final n = a.length - tail - head, m = b.length - tail - head;
  if (n * m > 1000000) return const [];
  final same = [for (var i = 0; i <= n; i++) List.filled(m + 1, 0)];
  for (var i = n - 1; i >= 0; i--) {
    for (var j = m - 1; j >= 0; j--) {
      same[i][j] = a[head + i] == b[head + j]
          ? same[i + 1][j + 1] + 1
          : math.max(same[i + 1][j], same[i][j + 1]);
    }
  }
  final out = <(int, int, int, int)>[];
  // Changes inside one word such as youtube are one correction.
  void add(int i, int j, int k, int l) {
    if (out.isNotEmpty) {
      final (x, y, z, w) = out.last;
      final gap = a.substring(y, i);
      if (gap.isNotEmpty &&
          _latin.hasMatch(a.substring(x, j) + b.substring(z, l)) &&
          gap.split('').every(_token.hasMatch)) {
        out.last = (x, j, z, l);
        return;
      }
      assert(w <= k);
    }
    out.add((i, j, k, l));
  }

  var i = 0, j = 0, x = 0, y = 0;
  void close() {
    if (i > x || j > y) add(head + x, head + i, head + y, head + j);
  }

  while (i < n && j < m) {
    if (a[head + i] == b[head + j]) {
      close();
      i++;
      j++;
      x = i;
      y = j;
    } else if (same[i + 1][j] >= same[i][j + 1]) {
      i++;
    } else {
      j++;
    }
  }
  i = n;
  j = m;
  close();
  return out;
}
