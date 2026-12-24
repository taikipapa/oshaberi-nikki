import 'package:flutter_test/flutter_test.dart';
import 'package:oshaberi_nikki/domain/speech_join.dart';

void main() {
  late DateTime now;
  late SpeechJoin join;
  setUp(() {
    now = DateTime(2026, 12, 24);
    join = SpeechJoin(now: () => now);
  });
  String say(
    String words, {
    int after = 200,
    int round = 1,
    int utterance = 0,
    bool last = false,
  }) {
    now = now.add(Duration(milliseconds: after));
    return join.add(words, round: round, utterance: utterance, last: last);
  }

  test('a growing or corrected sentence is replaced and never doubled', () {
    say('きょう');
    say('今日は');
    say('今日は公園に言った');
    expect(say('今日は公園に行った'), '今日は公園に行った');
    expect(say('今日は公園に行った。', after: 2000), '今日は公園に行った。');
    expect(say('今日は公園に', after: 100), '今日は公園に');
    expect(say('今日は公園に行きました', last: true), '今日は公園に行きました');
  });

  test('words before a pause stay when only the new sentence arrives', () {
    say('今日は公園に');
    say('今日は公園に行った');
    say('楽し', after: 2500);
    expect(say('楽しかった'), '今日は公園に行った楽しかった');
    expect(say('楽しかった', after: 900, last: true), '今日は公園に行った楽しかった');
  });

  test('a new sentence that arrives whole is kept too', () {
    say('楽しい');
    expect(say('公園に行った', after: 2000), '楽しい公園に行った');
  });

  test(
    'the same words said three times with pauses are written three times',
    () {
      for (var i = 0; i < 3; i++) {
        say('例え', after: 2000);
        say('例えば');
        say('例えばですけど');
      }
      expect(join.text, '例えばですけど' * 3);
    },
  );

  test('the same words said without a pause arrive as one sentence', () {
    say('例えばですけど');
    expect(say('例えばですけど例えばですけど'), '例えばですけど' * 2);
  });

  test('a resend of everything does not double the kept words', () {
    say('今日は公園に行った');
    say('楽し', after: 2000);
    say('楽しかった');
    expect(say('今日は公園に行った楽しかった', last: true), '今日は公園に行った楽しかった');
  });

  test('rounds and segments are joined and unconfirmed words stay', () {
    say('今日は');
    say('公園', round: 2, after: 50);
    say('公園に行った', round: 2, last: true);
    say('', round: 3);
    expect(say('また明日', round: 3), '今日は公園に行ったまた明日');
    say('また明日', round: 3, last: true);
    expect(say('また明日', round: 3), '今日は公園に行ったまた明日また明日');
  });

  // Recorded from Google's recognizer on Android 16 with synthetic speech.
  for (final segments in [true, false]) {
    test('real recognizer stream keeps every sentence segments=$segments', () {
      say('今日は');
      say('今日は公園に行きました', after: 1600);
      say('今日は公園に行きました', after: 400, last: segments);
      say(' とても', after: 1400, utterance: 1);
      say(' とても楽しかったです', after: 1800, utterance: 1, last: segments);
      say(' 今日は', after: 4100, utterance: 2);
      say(' 今日は公園に行きました', after: 2200, utterance: 2, last: segments);
      say(' とても', after: 8800, utterance: 3);
      say(' とても楽しかったです', after: 1600, utterance: 3, last: segments);
      expect(join.text, '今日は公園に行きましたとても楽しかったです' * 2);
    });
  }

  test('the same words with a very short pause are written each time', () {
    for (var i = 0; i < 3; i++) {
      say('例えばです', after: 300, utterance: i);
      say('例えばですけど', utterance: i);
    }
    expect(join.text, '例えばですけど' * 3);
  });

  test('a late correction after the next sentence began is not doubled', () {
    say('今日は公園に言った');
    expect(say('今日は公園に行った。', utterance: 1), '今日は公園に行った。');
    say('楽し', utterance: 1);
    expect(say('楽しかった', utterance: 1), '今日は公園に行った。楽しかった');
  });

  test('a short final result does not remove shown words', () {
    say('えーと今日は');
    expect(say('今日は', after: 1500, last: true), 'えーと今日は');
  });
}
