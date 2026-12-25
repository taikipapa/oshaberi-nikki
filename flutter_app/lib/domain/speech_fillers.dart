/// Takes out sounds that only fill a pause, such as えーと and あのー.
///
/// Only sounds that cannot be anything else are listed. うーん, まあ, なんか and
/// あの人 say something, so they stay.
String withoutFillers(String text) {
  if (!text.contains(_any)) return text;
  return text.replaceAllMapped(_filler, (match) {
    final before = match.start == 0 ? '' : text[match.start - 1];
    // Punctuation after the sound goes with it, unless it ends a sentence.
    final open = before.isEmpty || '、。！？ 　\n'.contains(before);
    final end = match[1] ?? '';
    return end.startsWith('。') && !open ? '。' : '';
  });
}

final _any = RegExp('えっと|えーっ?と|ええと|エーット|エート|エーと|あの[ー、]|そのー|んーと');

// 「えーと言った」 is えー and と言った.
const _quoted = r'(?!っ?て(?!る)|言|い[うわ]|いっ[たて]|おも|思|感|呼|叫|答|考|悩|」|』|[ーっッぁぃぅぇぉ])';
final _filler = RegExp(
  '(?:'
  // へえーと感心した and ねえっと are other sounds.
  '(?<![へねえけせめれげぜべぺ])(?:えっとー*|えーっ?とー*)$_quoted'
  '|(?<![ァ-ヶー])(?:エーッ?トー*|エーとー*)(?![ァ-ヶー])$_quoted'
  '|あのー+$_quoted|そのー+$_quoted'
  '|(?<![うんー])んーとー*$_quoted'
  // These can also be words, so they need a pause on both sides.
  '|(?<![^、。！？ 　\\n])(?:ええと|うーんと|あの|あのう)(?=[、])'
  ')([、。 　]*)',
);
