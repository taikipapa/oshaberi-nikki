import 'models.dart';

/// A word the writer wants to see when its reading is heard.
class RegisteredWord {
  const RegisteredWord(this.word, this.reading, [this.mistakes = const []]);
  final String word;

  /// Always hiragana, so one entry covers both kinds of kana. Empty when a
  /// word such as M-1 was registered without one.
  final String reading;

  /// Tells entries apart. A reading is only hiragana, so the two never meet.
  String get id => reading.isEmpty ? word : reading;

  /// What the phone writes instead, such as a more common name.
  final List<String> mistakes;
  Map<String, dynamic> toJson() => {
    'word': word,
    'reading': reading,
    if (mistakes.isNotEmpty) 'mistakes': mistakes,
  };
}

const wordsKey = 'voiceWords';
const wordLength = 30;

String toHiragana(String text) => String.fromCharCodes([
  for (final c in text.runes) c >= 0x30a1 && c <= 0x30f6 ? c - 0x60 : c,
]);

String cleanReading(String text) =>
    toHiragana(text.replaceAll(RegExp(r'\s'), ''));
String cleanWord(String text) => text.trim().replaceAll(RegExp(r'\s+'), ' ');

/// One letter would match inside almost every sentence.
bool validReading(String reading) =>
    reading.length <= wordLength && RegExp(r'^[ぁ-ゖ][ぁ-ゖー]+$').hasMatch(reading);

/// M-1 is replaced as written, so only other words need a reading.
bool needsReading(String word) =>
    !RegExp('[A-Za-zＡ-Ｚａ-ｚ0-9０-９]').hasMatch(word);
bool validWord(String word) =>
    word.isNotEmpty && word.length <= wordLength && cleanWord(word) == word;

bool _kanji(String c) => RegExp(r'[㐀-䶿一-鿿豈-﫿々〆ヶ]').hasMatch(c);
final _onlyKana = RegExp(r'^[ぁ-ゖァ-ヶー]+$');
bool onlyKana(String text) => _onlyKana.hasMatch(text);

/// Kana are compared as hiragana, so タイチ and たいち are one entry.
String mistakeKey(String text) => onlyKana(text) ? toHiragana(text) : text;
bool validMistake(String text) =>
    validWord(text) &&
    (onlyKana(text)
        ? validReading(toHiragana(text))
        : _kanji(text) || (text.length > 1 && _letter.hasMatch(text)));

/// Numbers alone are never a mistake for a word. M1 and エム1 are.
final _letter = RegExp('[A-Za-zＡ-Ｚａ-ｚぁ-ゖァ-ヶ]');

/// Settings are never refused because of this list. Unusable items are left
/// out so the diary always opens.
List<RegisteredWord> readWords(Object? stored) {
  final words = <String, RegisteredWord>{};
  if (stored is List) {
    for (final item in stored) {
      if (item is! Map) continue;
      final word = item['word'], reading = item['reading'];
      if (word is String &&
          reading is String &&
          validWord(word) &&
          (validReading(reading) || reading.isEmpty && !needsReading(word))) {
        final mistakes = item['mistakes'];
        final entry = RegisteredWord(word, reading, [
          if (mistakes is List) ...mistakes.whereType<String>(),
        ]);
        words.putIfAbsent(entry.id, () => entry);
      }
    }
  }
  // One spelling can lead to one word only, and never away from a word that
  // is itself registered.
  final taken = {
    for (final word in words.values) ...[mistakeKey(word.word), word.reading],
  };
  return List.unmodifiable([
    for (final word in words.values)
      RegisteredWord(
        word.word,
        word.reading,
        List.unmodifiable(
          word.mistakes.where(
            (text) => validMistake(text) && taken.add(mistakeKey(text)),
          ),
        ),
      ),
  ]);
}

/// Adds restored words. What this device already has wins, and a word both
/// sides know keeps the mistakes from both.
List<RegisteredWord> mergeWords(
  List<RegisteredWord> own,
  List<RegisteredWord> added,
) {
  bool same(RegisteredWord a, RegisteredWord b) =>
      a.word == b.word &&
      (a.reading == b.reading || a.reading.isEmpty || b.reading.isEmpty);
  // A word without a reading takes the one the other side knows.
  String reading(RegisteredWord word) {
    if (word.reading.isNotEmpty) return word.reading;
    for (final other in added) {
      if (other.word == word.word &&
          !own.any((w) => w.reading == other.reading)) {
        return other.reading;
      }
    }
    return '';
  }

  return readWords(
    storedWords([
      for (final word in own)
        RegisteredWord(word.word, reading(word), [
          ...word.mistakes,
          for (final other in added)
            if (same(word, other)) ...other.mistakes,
        ]),
      for (final other in added)
        if (!own.any((word) => same(word, other))) other,
    ]),
  );
}

List<RegisteredWord> registeredWords(DiarySettings settings) =>
    readWords(settings.fields[wordsKey]);

/// Whether a word corrected after speaking is offered for registration. This
/// belongs to the device and is not part of a backup.
const askFixedWordsKey = 'askFixedWords';
bool asksFixedWords(DiarySettings settings) =>
    settings.fields[askFixedWordsKey] != false;
List<Map<String, dynamic>> storedWords(Iterable<RegisteredWord> words) => [
  for (final word in words) word.toJson(),
];

typedef _Reading = ({String reading, String word, bool listed});

/// Writes registered words where their reading was heard as kana, or where
/// the phone wrote something the writer listed as a mistake.
class WordBook {
  WordBook([Iterable<RegisteredWord> words = const []])
    // The longest reading wins, so はると is not taken as はる.
    : _words = [
        for (final word in words) ...[
          if (word.reading.isNotEmpty)
            (reading: word.reading, word: word.word, listed: false),
          for (final text in word.mistakes)
            if (_oneKana(text))
              (reading: toHiragana(text), word: word.word, listed: true),
        ],
      ]..sort((a, b) => b.reading.length.compareTo(a.reading.length)),
      _mistakes = [
        for (final word in words)
          for (final text in word.mistakes)
            if (!_oneKana(text)) (text, _spaced(text), word.word),
      ]..sort((a, b) => b.$1.length.compareTo(a.$1.length));
  final List<_Reading> _words;
  static bool _oneKana(String text) =>
      text.split('').every(_hiragana) || text.split('').every(_katakana);
  final List<(String, RegExp, String)> _mistakes;

  /// The phone writes both M1 and M 1 for the same sounds.
  static RegExp _spaced(String text) {
    if (!_latin.hasMatch(text)) return RegExp(RegExp.escape(text));
    final out = StringBuffer();
    String? last;
    var space = false;
    for (final c in text.split('')) {
      if (c == ' ') {
        space = true;
        continue;
      }
      if (last != null &&
          (space || _digit.hasMatch(last) != _digit.hasMatch(c))) {
        out.write('[ 　]?');
      }
      out.write(RegExp.escape(c));
      last = c;
      space = false;
    }
    return RegExp(out.toString());
  }

  static const _titles = ['ちゃん', 'くん', 'さん', 'さま', 'せんせい'];
  static const _kanjiTitles = ['君', '様', '先生', '達', '兄', '姉'];
  static const _before = [
    ..._titles,
    ...['した', 'です', 'ます', 'から', 'ので', 'けど', 'は', 'が', 'を', 'に', 'へ'],
    ...['と', 'で', 'も', 'や', 'の', 'ね', 'よ', 'て', 'な'],
  ];
  static const _after = [
    ..._titles,
    ...['たち', 'って', 'から', 'まで', 'より', 'です', 'だ', 'なら', 'など', 'なの', 'なん'],
    ...['じゃ', 'らしい', 'みたい', 'は', 'が', 'を', 'に', 'へ', 'と', 'で', 'も', 'の'],
    ...['や', 'ね', 'よ'],
  ];
  static bool _hiragana(String c) => RegExp(r'[ぁ-ゖー]').hasMatch(c);
  static bool _katakana(String c) => RegExp(r'[ァ-ヶー]').hasMatch(c);

  String apply(String text) {
    if (_words.isEmpty && _mistakes.isEmpty) return text;
    final plain = toHiragana(text);
    final out = StringBuffer();
    var at = 0;
    while (at < text.length) {
      final mistake = _mistakeAt(text, at);
      if (mistake != null) {
        out.write(mistake.$2);
        at += mistake.$1.length;
        continue;
      }
      final found = _at(text, plain, at);
      out.write(found?.word ?? text[at]);
      at += found?.reading.length ?? 1;
    }
    return out.toString();
  }

  (String, String)? _mistakeAt(String text, int at) {
    for (final (_, pattern, word) in _mistakes) {
      final heard = pattern.matchAsPrefix(text, at)?[0];
      if (heard == null) continue;
      final mistake = (heard, word);
      final rest = text.substring(at + mistake.$1.length);
      if (_partOfWord(text, at, mistake.$1, rest) ||
          _written(text, at, mistake)) {
        continue;
      }
      if (!_mixedFits(text.substring(0, at), mistake.$1, rest)) continue;
      // 待機 inside 待機中 is another word, but 大樹 before 先生 is not.
      final ends =
          rest.isEmpty ||
          !_kanji(rest[0]) ||
          !_kanji(mistake.$1[mistake.$1.length - 1]) ||
          _kanjiTitles.any(rest.startsWith) ||
          _mistakes.any((other) => rest.startsWith(other.$2));
      // A single kanji is part of too many words to change after another one.
      final starts = mistake.$1.length > 1 || at == 0 || !_kanji(text[at - 1]);
      if (starts && ends) return mistake;
    }
    return null;
  }

  static final _latin = RegExp('[A-Za-zＡ-Ｚａ-ｚ]');
  static final _digit = RegExp('[0-9０-９]');

  /// M1 inside AM1 or M10 is something else.
  static bool _partOfWord(String text, int at, String mistake, String rest) {
    bool joined(String a, String b) => [
      _latin.hasMatch,
      _digit.hasMatch,
      _katakana,
    ].any((kind) => kind(a) && kind(b));
    return at > 0 && joined(text[at - 1], mistake[0]) ||
        rest.isNotEmpty && joined(mistake[mistake.length - 1], rest[0]);
  }

  /// The right word is already there, such as M-1グランプリ for M-1.
  static bool _written(String text, int at, (String, String) mistake) {
    final (heard, word) = mistake;
    for (final match in heard.allMatches(word)) {
      if (at >= match.start && text.startsWith(word, at - match.start)) {
        return true;
      }
    }
    return false;
  }

  /// 大き may stand for a name, but never inside 大きい or 大きな. Kana at either
  /// end of a mistake need the same surroundings as a reading heard as kana.
  static bool _mixedFits(String before, String text, String rest) {
    final titled =
        _titles.any(rest.startsWith) || _kanjiTitles.any(rest.startsWith);
    if (_hiragana(text[text.length - 1]) && !titled) {
      // 大きい itself is an everyday word before any particle.
      if (_adjective.hasMatch(text)) return false;
      if (rest.isNotEmpty &&
          (_hiragana(rest[0]) || _kanji(rest[0])) &&
          !_after.any(rest.startsWith)) {
        return false;
      }
    }
    if (_hiragana(text[0]) && before.isNotEmpty) {
      final last = before[before.length - 1];
      if (_hiragana(last)) return _before.any(before.endsWith);
      if (_kanji(last)) return _when.hasMatch(last);
    }
    return true;
  }

  /// たい in 見たい or タイ in タイ料理 is not the listed mistake.
  static bool _kanaFits(String before, String text, String rest) {
    if (_titles.any(rest.startsWith) || _kanjiTitles.any(rest.startsWith)) {
      return true;
    }
    // Two kana are part of everyday words such as たいへん or めでたい.
    if (text.length < 3) return false;
    if (rest.isNotEmpty && _kanji(rest[0])) return false;
    return before.isEmpty || !_kanji(before) || _when.hasMatch(before);
  }

  static final _adjective = RegExp(r'[㐀-䶿一-鿿豈-﫿々][ぁ-ゖ]{0,2}い$');
  static final _when = RegExp('[日時今朝昼夜晩週月年]');

  _Reading? _at(String text, String plain, int at) {
    for (final word in _words) {
      if (!plain.startsWith(word.reading, at)) continue;
      final end = at + word.reading.length;
      final heard = text.substring(at, end).split('');
      final before = at == 0 ? '' : text[at - 1];
      final rest = text.substring(end);
      final next = rest.isEmpty ? '' : rest[0];
      if (word.listed && !_kanaFits(before, word.reading, rest)) continue;
      if (heard.every(_katakana)) {
        // Part of a longer katakana word is a different word.
        if (!_katakana(before) && !_katakana(next)) return word;
      } else if (heard.every(_hiragana)) {
        final titled = _titles.any(rest.startsWith);
        final starts =
            !_hiragana(before) ||
            _before.any(text.substring(0, at).endsWith) ||
            word.reading.length >= 4 ||
            titled;
        final ends = !_hiragana(next) || _after.any(rest.startsWith);
        if (starts && ends) return word;
      }
    }
    return null;
  }
}
