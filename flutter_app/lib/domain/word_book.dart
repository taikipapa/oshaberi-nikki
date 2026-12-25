import 'models.dart';

/// A word the writer wants to see when its reading is heard.
class RegisteredWord {
  const RegisteredWord(this.word, this.reading);
  final String word;

  /// Always hiragana, so one entry covers both kinds of kana.
  final String reading;
  Map<String, dynamic> toJson() => {'word': word, 'reading': reading};
}

const wordsKey = 'voiceWords';
const wordLimit = 100;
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
bool validWord(String word) =>
    word.isNotEmpty && word.length <= wordLength && cleanWord(word) == word;

/// Settings are never refused because of this list. Unusable items are left
/// out so the diary always opens.
List<RegisteredWord> readWords(Object? stored) {
  final words = <String, RegisteredWord>{};
  if (stored is List) {
    for (final item in stored) {
      if (words.length == wordLimit) break;
      if (item is! Map) continue;
      final word = item['word'], reading = item['reading'];
      if (word is String &&
          reading is String &&
          validWord(word) &&
          validReading(reading)) {
        words.putIfAbsent(reading, () => RegisteredWord(word, reading));
      }
    }
  }
  return List.unmodifiable(words.values);
}

List<RegisteredWord> registeredWords(DiarySettings settings) =>
    readWords(settings.fields[wordsKey]);
List<Map<String, dynamic>> storedWords(Iterable<RegisteredWord> words) => [
  for (final word in words) word.toJson(),
];

/// Writes registered words where their reading was heard as kana. Text that
/// already has kanji is never touched.
class WordBook {
  WordBook([Iterable<RegisteredWord> words = const []])
    // The longest reading wins, so はると is not taken as はる.
    : _words = words.toList()
        ..sort((a, b) => b.reading.length.compareTo(a.reading.length));
  final List<RegisteredWord> _words;

  static const _titles = ['ちゃん', 'くん', 'さん', 'さま', 'せんせい'];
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
    if (_words.isEmpty) return text;
    final plain = toHiragana(text);
    final out = StringBuffer();
    var at = 0;
    while (at < text.length) {
      final found = _at(text, plain, at);
      out.write(found?.word ?? text[at]);
      at += found?.reading.length ?? 1;
    }
    return out.toString();
  }

  RegisteredWord? _at(String text, String plain, int at) {
    for (final word in _words) {
      if (!plain.startsWith(word.reading, at)) continue;
      final end = at + word.reading.length;
      final heard = text.substring(at, end).split('');
      final before = at == 0 ? '' : text[at - 1];
      final rest = text.substring(end);
      final next = rest.isEmpty ? '' : rest[0];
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
