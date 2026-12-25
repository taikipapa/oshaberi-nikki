import 'package:flutter_test/flutter_test.dart';
import 'package:oshaberi_nikki/domain/speech_join.dart';
import 'package:oshaberi_nikki/domain/speech_lines.dart';

void main() {
  late DateTime now;
  late SpeechLines lines;
  setUp(() {
    now = DateTime(2026, 12, 25);
    lines = SpeechLines(now: () => now)..begin('');
  });

  /// Feeds microphone samples the way a phone does, in a room with noise.
  void sound(int ms, {required bool voice}) {
    for (var t = 0; t < ms; t += 50) {
      now = now.add(const Duration(milliseconds: 50));
      lines.level(voice ? .75 : .2 + (t % 150) / 3000);
    }
  }

  void speak([int ms = 1500]) => sound(ms, voice: true);
  void quiet(int ms) => sound(ms, voice: false);

  test('a pause of a second starts a new line and a short one does not', () {
    quiet(500);
    speak();
    lines.words('今日は泰生と公園に行きました');
    quiet(1300);
    speak(600);
    expect(lines.words('今日は泰生と公園に行きました帰りに'), '今日は泰生と公園に行きました\n帰りに');
    speak();
    lines.words('今日は泰生と公園に行きました帰りにアイスを食べました');
    quiet(600);
    speak(600);
    expect(
      lines.words('今日は泰生と公園に行きました帰りにアイスを食べましたおいしい'),
      '今日は泰生と公園に行きました\n帰りにアイスを食べましたおいしい',
    );
  });

  test('a short start is not left alone on a line', () {
    quiet(500);
    speak(600);
    lines.words('えーと');
    quiet(2000);
    speak();
    expect(lines.words('えーと今日は公園に行きました'), 'えーと今日は公園に行きました');
  });

  test('words that arrive late do not look like a pause', () {
    quiet(500);
    speak(3000);
    lines.words('今日は公園に遊びに');
    speak(3000);
    expect(lines.words('今日は公園に遊びに行って帰りました'), '今日は公園に遊びに行って帰りました');
  });

  test('the end of a word heard after the pause stays on its line', () {
    quiet(500);
    speak();
    lines.words('今日は泰生と公園に行きまし');
    quiet(1300);
    speak(200);
    lines.words('今日は泰生と公園に行きました');
    speak(500);
    expect(lines.words('今日は泰生と公園に行きました明日'), '今日は泰生と公園に行きました\n明日');
    // Even later than that, a word is never cut in two.
    quiet(1300);
    speak(900);
    expect(
      lines.words('今日は泰生と公園に行きました明日はみんなで買い物に行きます楽しみ'),
      isNot(contains('ま\nす')),
    );
  });

  test('a line stays in place when earlier words are rewritten', () {
    quiet(500);
    speak();
    lines.words('きょうはたいきとこうえんにいきました');
    quiet(1300);
    speak(600);
    lines.words('きょうはたいきとこうえんにいきましたかえり');
    speak(600);
    expect(lines.words('今日は大樹と公園に行きました帰りにアイス'), '今日は大樹と公園に行きました\n帰りにアイス');
    expect(lines.words('今日は泰生と公園へ行きました帰りにアイス'), '今日は泰生と公園へ行きました\n帰りにアイス');
  });

  test('long speech without a pause breaks after a sentence only', () {
    const long = '今日は朝から家族みんなで少し遠くにある大きな公園まで車で出かけてお弁当を食べました';
    expect(long.length, greaterThan(SpeechLines.longest));
    expect(lines.words(long), long);
    expect(lines.words('$longが少し'), '$longが少し');
    expect(lines.words('$longけど少し'), '$longけど少し');
    expect(lines.words('$long帰りに'), '$long\n帰りに');
    expect(lines.words('$longで'), '$longで');
    expect(lines.words('$longでも少し'), '$long\nでも少し');
    expect(lines.words('$longよね帰りに'), '$longよね\n帰りに');
    lines.begin('');
    expect(lines.words('楽しいです明日も行きます'), '楽しいです明日も行きます');
  });

  test('speaking again continues on a new line unless the line is short', () {
    lines.begin('今日は公園に行きました');
    expect(lines.words(''), '');
    expect(lines.words('また明日'), '\nまた明日');
    lines.begin('今日は公園に行きました\n');
    expect(lines.words('また明日'), 'また明日');
    lines.begin('今日は公園に行きました\n今日は');
    expect(lines.words('また明日'), 'また明日');
  });

  test('a phone without a level uses its own sentences', () {
    final join = SpeechJoin(now: () => now);
    String say(String words, int utterance, {bool last = false}) {
      now = now.add(const Duration(milliseconds: 1800));
      final raw = join.add(words, round: 1, utterance: utterance, last: last);
      return lines.words(raw, start: join.start);
    }

    say('今日は', 0);
    say('今日は公園に行きました', 0);
    say('今日は公園に行きました', 0, last: true);
    say('とても', 1);
    expect(say('とても楽しかったです', 1, last: true), '今日は公園に行きました\nとても楽しかったです');
  });

  test('a sentence the phone reports late still sets the place', () {
    final join = SpeechJoin(now: () => now);
    String say(String words, {int utterance = 0, bool last = false}) {
      final raw = join.add(words, round: 1, utterance: utterance, last: last);
      return lines.words(raw, start: join.start);
    }

    quiet(500);
    speak();
    say('今日は公園に行きまし');
    quiet(1300);
    speak(700);
    say('今日は公園に行きました', last: true);
    expect(say('帰りに', utterance: 1), '今日は公園に行きました\n帰りに');
  });

  test('no word is ever lost or changed', () {
    quiet(500);
    var raw = '';
    for (var i = 0; i < 60; i++) {
      speak(300);
      raw += const ['今日は', '公園に', '行きました', 'でも', '雨です', 'ー'][i % 6];
      final shown = lines.words(raw);
      expect(shown.replaceAll('\n', ''), raw);
      expect(shown, isNot(contains('\n\n')));
      expect(shown, isNot(endsWith('\n')));
      if (i % 4 == 3) quiet(1200);
    }
  });
}
