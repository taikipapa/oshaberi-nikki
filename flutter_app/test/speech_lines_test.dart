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
    lines.words('今日は泰生と公園に行きました帰りに駅でアイスを');
    quiet(600);
    speak(600);
    expect(
      lines.words('今日は泰生と公園に行きました帰りに駅でアイスを食べた'),
      '今日は泰生と公園に行きました\n帰りに駅でアイスを食べた',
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

  // Said in one breath. Every line fits the voice screen.
  for (final spoken in [
    '今日は公園に行きました\nとても楽しかったです',
    '今日は朝から家族みんなで\n少し遠くにある大きな公園まで\n車で出かけてお弁当を食べました',
    '朝起きたら雨が降っていたので\n家でゆっくり映画を見ました\nでも午後から晴れたので\n散歩に行きました',
    '仕事が忙しくて疲れたけど\n友達とご飯を食べに行けたから\n元気になりました',
    '今日は食べ物を買いに行って\n引っ越しの準備をしました\n男の子が手伝ってくれました',
    '今日はコーヒーを飲みながら\n本を読みました\nすごく面白かったですが\n少し難しかったです',
    '田中先生と佐藤君たちが家に来たので\nみんなでゲームをしました\n負けて悔しかった',
    '今日は天気がよかったから\n公園に行ったとても楽しかった\nまた行きたいなと思った',
    '楽しいです明日も行きます',
  ]) {
    test('one breath reads well: ${spoken.split('\n').first}', () {
      final raw = spoken.replaceAll('\n', '');
      for (var i = 1; i < raw.length; i++) {
        final shown = lines.words(raw.substring(0, i));
        expect(shown.replaceAll('\n', ''), raw.substring(0, i));
      }
      expect(lines.words(raw), spoken);
      for (final line in spoken.split('\n')) {
        expect(line.length, lessThanOrEqualTo(SpeechLines.width));
      }
    });
  }

  test('a sentence that goes on is not cut after its verb', () {
    const said = '今日は公園に行きました';
    for (final more in ['が', 'けど', 'から', 'って', 'で', 'よ']) {
      expect(lines.words('$said$more'), '$said$more');
    }
    expect(lines.words('$saidよね帰りに'), '$saidよね\n帰りに');
    expect(lines.words('$saidでも雨'), '$said\nでも雨');
  });

  // A pause between です and が is still the same sentence.
  for (final (said, more, shown) in [
    ('今日は少し寒いです', 'が、公園に行きました', '今日は少し寒いですが、\n公園に行きました'),
    ('今日は朝から寒いです', 'が公園に行きました', '今日は朝から寒いですが\n公園に行きました'),
    ('今日は少し寒いです。', 'が、公園に行きました', '今日は少し寒いです。が、\n公園に行きました'),
    ('今日は公園に行きました', 'けど雨でした', '今日は公園に行きましたけど\n雨でした'),
    ('今日は公園に行ったんだ', 'けれども、雨でした', '今日は公園に行ったんだけれども、\n雨でした'),
    ('今日はとても寒かった', 'ので家にいました', '今日はとても寒かったので\n家にいました'),
    ('今日はとても寒いです', 'から家にいました', '今日はとても寒いですから\n家にいました'),
    ('今日は少し寒いです', 'し、雨も降りました', '今日は少し寒いですし、\n雨も降りました'),
    ('明日は公園に行きます', 'って言いました', '明日は公園に行きますって\n言いました'),
    ('今日は近くの公園で泰生', 'が転びました', '今日は近くの公園で泰生が\n転びました'),
    ('今日はとても楽しかったです', 'が。聞いていました', '今日はとても楽しかったですが。\n聞いていました'),
    ('明日はきっと晴れると', '思います。楽しみです', '明日はきっと晴れると思います。\n楽しみです'),
    ('明日はきっと晴れると', '言っていた傘は家', '明日はきっと晴れると言っていた\n傘は家'),
    // These start a sentence of their own.
    ('今日は公園に行きました', 'がんばって走った', '今日は公園に行きました\nがんばって走った'),
    ('今日は公園に行きました', 'からあげも食べた', '今日は公園に行きました\nからあげも食べた'),
    ('今日は公園に行きました', 'しかし雨でした', '今日は公園に行きました\nしかし雨でした'),
    ('今日は公園に行きました', 'とても楽しい', '今日は公園に行きました\nとても楽しい'),
    ('今日は公園に行きました', 'のんびりした', '今日は公園に行きました\nのんびりした'),
  ]) {
    test('a pause before $more', () {
      quiet(500);
      speak();
      lines.words(said);
      quiet(1300);
      speak(600);
      // Letters arrive one by one and never leave the start alone.
      for (var i = 1; i < more.length; i++) {
        lines.words('$said${more.substring(0, i)}');
      }
      expect(lines.words('$said$more'), shown);
    });

    test('the phone or the writer stopped before $more', () {
      final own = SpeechLines(now: () => now)..begin('');
      own.words(said);
      expect(own.words('$said$more', start: said.length), shown);
      lines.begin(said);
      expect('$said${lines.words(more)}', shown);
    });
  }

  test('the words in the photo from the phone stay together', () {
    quiet(500);
    speak();
    var raw = '';
    var shown = '';
    for (final part in [
      ...['聞いていると理解はできました', '。', '聞いてると理解はできました。'],
      ...['理解はできました。知っていると', '思います。', '考えていると', '思います。'],
    ]) {
      quiet(1300);
      speak(600);
      shown = lines.words(raw += part);
    }
    expect(
      shown,
      '聞いていると理解はできました。\n聞いてると理解はできました。\n'
      '理解はできました。\n知っていると思います。\n考えていると思います。',
    );
  });

  test('lines the recognizer divided are not divided twice', () {
    expect(lines.words('海まで散歩した。\nまた行こう。'), '海まで散歩した。\nまた行こう。');
    expect(lines.words('今日は公園に行きました\n楽しい'), '今日は公園に行きました\n楽しい');
  });

  test('five minutes of speech stays fast', () {
    final raw = '今日は朝から家族みんなで少し遠くの公園まで出かけて' * 80;
    final watch = Stopwatch()..start();
    lines.words(raw);
    expect(watch.elapsedMilliseconds, lessThan(200));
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
