import 'package:flutter_test/flutter_test.dart';
import 'package:oshaberi_nikki/domain/word_book.dart';
import 'package:oshaberi_nikki/domain/word_fix.dart';

void main() {
  (String, String)? fix(
    String a,
    String b, {
    List<RegisteredWord> words = const [],
    TypedReadings? typed,
  }) {
    final found = findWordFix(a, b, words: words, typed: typed);
    return found == null ? null : (found.heard, found.word);
  }

  test('a corrected name is found', () {
    expect(fix('今日は大樹くんと公園', '今日は泰生くんと公園'), ('大樹', '泰生'));
    expect(fix('大樹と遊んだ', '大輝と遊んだ'), ('大樹', '大輝'));
    expect(fix('今日大樹と遊んだ', '今日大輝と遊んだ'), ('大樹', '大輝'));
    expect(fix('ひまりちゃんと', '陽葵ちゃんと'), ('ひまり', '陽葵'));
    expect(fix('優奈と遊んだ', 'ゆうなと遊んだ'), ('優奈', 'ゆうな'));
    expect(fix('鈴さんが来た', '凛さんが来た'), ('鈴', '凛'));
    // Typing more in the same edit does not hide the name.
    expect(fix('大樹くんと公園', '泰生くんと大きな公園に行った'), ('大樹', '泰生'));
  });

  test('changes to what was said are not offered', () {
    for (final (a, b) in [
      ('公園に行った', '公園に寄った'),
      ('とても楽しかった', 'すごく楽しかった'),
      ('公園に行った', '公園に行った。楽しかった'),
      ('公園に行った', '行った'),
      ('今日は雨', '今日は雨'),
      ('学校に行きました', '学校から帰りました'),
      ('5時に起きた', '6時に起きた'),
    ]) {
      expect(fix(a, b), isNull, reason: '$a / $b');
    }
  });

  test('registered words and refused ones are not asked again', () {
    const word = RegisteredWord('泰生', 'たいき', ['大樹']);
    expect(fix('大樹くん', '泰生くん', words: const [word]), isNull);
    expect(fix('大輝くん', '泰生くん', words: const [word]), ('大輝', '泰生'));
    expect(
      findWordFix('大樹くん', '泰生くん', declined: {const WordFix('大樹', '泰生')}),
      isNull,
    );
  });

  test('a correction to a registered word is always found', () {
    const words = [
      RegisteredWord('泰生', 'たいき', ['大樹', '大輝']),
    ];
    for (final heard in ['大き', 'たい樹', '体', '待機', '大木', 'タイ樹', 'だい樹']) {
      for (final rest in ['と遊んだ', 'くんと', '遊んだ', 'ね', '']) {
        expect(fix('今日は$heard$rest', '今日は泰生$rest', words: words), (
          heard,
          '泰生',
        ), reason: '$heard$rest');
      }
    }
    expect(fix('大きと遊んだ', '泰生くんと遊んだ', words: words), ('大き', '泰生'));
    expect(fix('大生と遊んだ', '泰生と遊んだ', words: words), ('大生', '泰生'));
    // Listed already, or rewritten rather than misheard.
    expect(fix('大樹と遊んだ', '泰生と遊んだ', words: words), isNull);
    expect(fix('大きな犬と遊んだ', '泰生と遊んだ', words: words), isNull);
    expect(fix('と遊んだ', '泰生と遊んだ', words: words), isNull);
  });

  test('kana corrected to a registered word are found', () {
    const words = [
      RegisteredWord('泰生', 'たいき', ['たいち']),
    ];
    expect(fix('だいきと', '泰生と', words: words), ('だいき', '泰生'));
    expect(fix('タイチと', '泰生と', words: words), isNull);
  });

  test('a registered word changed back to its mistake is found', () {
    const words = [
      RegisteredWord('泰生', 'たいき', ['大き', '待機', 'だいき']),
    ];
    String? wrong(String a, String b, [Set<WordFix> declined = const {}]) =>
        findWrongWord(a, b, words: words, declined: declined)?.heard;
    expect(wrong('泰生い犬がいた', '大きい犬がいた'), '大き');
    expect(wrong('泰生と遊んだ', '大きい犬と遊んだ'), '大き');
    expect(wrong('家で泰生していた', '家で待機していた'), '待機');
    expect(wrong('泰生と遊んだ', 'ダイキと遊んだ'), 'だいき');
    expect(wrong('泰生と遊んだ', '大樹と遊んだ'), isNull);
    expect(wrong('泰生と遊んだ', '遊んだ'), isNull);
    expect(wrong('泰生と遊んだ', '泰生と大きい犬と遊んだ'), isNull);
    expect(wrong('泰生い犬', '大きい犬', {const WordFix.wrong('大き', '泰生')}), isNull);
    // It is never offered the other way round as well.
    expect(fix('泰生い犬がいた', '大きい犬がいた', words: words), isNull);
  });

  test('mixed letters are found for a new word as well', () {
    expect(fix('大きと遊んだ', '泰生と遊んだ'), ('大き', '泰生'));
    expect(fix('大きい犬がいた', '小さい犬がいた'), isNull);
    expect(fix('食べ物を買った', '飲み物を買った'), isNull);
    expect(fix('行きは電車', '帰りは電車'), isNull);
    expect(fix('山に行った', '公園に行った'), isNull);
  });

  test('the reading comes from the keyboard', () {
    final typed = TypedReadings();
    void type(String text, int? from, int? to) =>
        typed.see(text, from, to, to ?? text.indexOf('と'));
    type('今日はたと', 3, 4);
    type('今日はたいkと', 3, 6);
    type('今日はたいきと', 3, 6);
    type('今日は泰生と', null, null);
    var found = findWordFix('今日は大樹と', '今日は泰生と', typed: typed)!;
    expect(found.reading, 'たいき');

    typed.clear();
    typed.see('けんたろうくんと', 0, 7, 7);
    typed.see('健太朗くんと', 0, 5, 5);
    typed.see('健太朗くんと', null, null, 5);
    found = findWordFix('健太郎くんと', '健太朗くんと', typed: typed)!;
    expect((found.heard, found.word, found.reading), ('健太郎', '健太朗', 'けんたろう'));
  });
}
