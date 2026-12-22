// Authored lines are keyed by stable character IDs. No randomness during export.
import {readFileSync} from 'node:fs';
const rows = (file, width, count=62) => {
  const result = new Map();
  for (const line of readFileSync(new URL(file, import.meta.url), 'utf8').trim().split('\n')) {
    if (!line || line.startsWith('#')) continue;
    const [id, ...cells] = line.split('|');
    if (!/^[a-z]+$/.test(id) || cells.length !== width || cells.some(v=>!v.trim()) || result.has(id)) throw Error('Invalid character row '+id);
    result.set(id,cells);
  }
  if (result.size !== count) throw Error('Unexpected row count in '+file);
  return result;
};
const reactions = rows('reaction_voices.txt',9,14);
const cast = rows('new_characters.txt',20);
const prompts = rows('new_character_prompts.txt',9);
const lines = rows('new_character_lines.txt',9);
// Each register supplies complete clauses, not suffix substitutions.
const voices = {
  sister: 'おはようさん|やあ元気かい？|お疲れさん|だね|何から片付けるんだい？|また顔を見せなよ|読み返してみるかい？|点だけでもいいんだよ|声でも文字でもいいよ',
  kyoto: 'おはようさん|こんにちは|お疲れさんどす|どすなあ|今朝のお加減はどない？|またおいでやす|読み返してみはる？|点だけでもええんよ|声でも文字でもええよ',
  hakata: 'おはよう！|こんにちは！|お疲れさまやね|やね|今日はどげん過ごすと？|また寄っていきんしゃい|読み返してみらん？|点だけでもよかよ|声でも文字でもよかよ',
  lady: 'おはよう|こんにちは|お疲れさま|ね|今日はどんな気分かしら？|いつでも会いに来てね|読み返してみる？|どちらでもいいのよ|声でも文字でもいいわよ',
  casual: 'おはよう！|こんにちは！|お疲れさま！|だね|まず何から始めよっか？|また気軽に遊びに来てね|読み返すのも楽しいかも！|点数だけでもいいよ！|声でも文字でもいいよ！',
  polite: 'おはようございます|こんにちは|お疲れさまです|でしたね|どうお過ごしになりますか？|いつでもお待ちしています|読み返してみませんか？|点数だけでも大丈夫です|声と文字のどちらでもどうぞ',
  formal: 'おはよう|こんにちは|お疲れさま|だね|今日はどう過ごすつもりかな？|またゆっくり語ろう|少し読み返してみるかい？|点数だけでも構わないよ|声でも文字でもいいよ',
  rough: 'おはよう！|こんにちは！|お疲れさま！|だな|今日は何から始めるんだ？|いつでもここにいるぞ|ちょっと読み返すか？|点数だけでもいいぜ|声でも文字でもいけるぞ',
  old: 'おはようさん|こんにちは|お疲れさまじゃ|じゃな|今日は何をしようかのう？|また顔を見せておくれ|少し読み返してみるかの？|点数だけでもよいぞ|声でも文字でもよいぞ',
  soft: 'おはよう|こんにちは|お疲れさま|だよ|今日はどんな感じかなあ？|また一緒にいようね|ちょっとだけ読み返す？|点数だけでもいいよ|声でも文字でもいいよ',
  coach: 'おはよう！|こんにちは！|お疲れさま！|だ！|今日の作戦を立てるぞ！|休養と鍛錬を両立せよ！|記録の確認も大切だぞ！|点数だけでも構わん！|声でも文字でもいいぞ！',
  captain: 'おはようピヨ！|こんにちはピヨ！|お疲れさまピヨ！|ピヨ！|今日の作戦を立てるピヨ！|また集合するピヨ！|読み返して点検ピヨ！|点数だけでもいいピヨ！|声でも文字でもいいピヨ！',
  king: 'おはよう！|こんにちは！|お疲れさまだ！|だぞ|本日の予定を聞こう！|また我に会いに来るがよい|記録を見直すがよい！|点数だけでもよいぞ|声でも文字でもよいぞ',
  samurai: 'おはようでござる|こんにちは|お疲れさまでござる|でござる|本日はどこへ向かわれる？|また共に歩もうぞ|記録を読み返されるか？|点数のみでもよいでござる|声でも筆でも構わぬぞ',
};
const join = (a,b)=>a+'\n'+b;
export const additions = [];
for (const [id,fields] of cast) {
  const [name,sex,description,voice,am,pm,night,gentle,bright,rest,invite,comfort,score,high,normal,low,saved,intro,question,finish] = fields;
  const [lead,past,cheer,middle,soothe,written,idle,points,body] = prompts.get(id);
  const [topic,day,eve,wish,luck,pause,talk,calm,content] = lines.get(id);
  const [hello,hi,thanks,ending,plan,again,read,skip,method] = voices[voice].split('|');
  const fallbackCharacterId = {M:'leon',F:'miria'}[sex];
  if (!fallbackCharacterId) throw Error('Missing fallback '+id);
  const nameCall = name + ({sister:'だよ',kyoto:'どす',hakata:'ばい',polite:'です',old:'じゃ',samurai:'でござる',lady:'よ',formal:'だよ',coach:'だ！',captain:'だピヨ！',king:'だぞ！',rough:'だぞ！'}[voice] ?? 'だよ');
  const home = {
    morning:[join(hello,am),join(hello,nameCall)],
    noon:[join(hi,pm),join(hi,day)],
    night:[join(thanks,night),join(thanks,eve)],
    gentle:[gentle,wish], bright:[bright,luck],
    morningChat:[topic,join(nameCall,plan)],
    breakTime:[rest,pause], invitation:[invite,talk.replaceAll('\\n','\n')], comfort:[comfort,calm],
  };
  // Prompts use distinct observations and questions for the same situation.
  const pair=(lead,reply)=>lead.map((line,i)=>join(line,reply[i%reply.length]));
  // Both orders give a different opening while keeping each thought on its own line.
  const respond = (a,b,offset) => {
    const [x,y,z] = reactions.get(voice).slice(offset,offset+3);
    return [join(a,x),join(b,y),join(z,a),join(x,b),join(a,y),join(b,z),join(y,b),join(x,a)];
  };
  const scorePrompts = (question,day) => [
    question, join(lead,question), join(day+'を振り返って',points),
    join('心に浮かんだままに',question), join('心に残る場面を思い出して',question),
    join(day+'の満足度は',points), join('良いことも大変なことも含めて',question),
    join(day+'の気持ちを点にすると',points),
  ];
  // A score is a complete diary. All input modes are optional.
  const done = {
    sister:'点数で立派な日記だよ',kyoto:'点数で日記は完成どす',hakata:'点数で日記は完成たい',
    lady:'点数で日記は完成よ',casual:'点数で日記は完成だよ！',polite:'点数で日記は完成です',
    formal:'点数で日記は完成だよ',rough:'点数で日記は完成だぜ',old:'点数で日記は完成じゃ',
    soft:'点数で日記は完成だよ',coach:'点数で日記は完成だ！',captain:'点数で日記は完成ピヨ！',
    king:'点数で日記は完成だぞ',samurai:'点数で日記は完成でござる',
  }[voice];
  const gratitude = done;
  const speech={
    morningGreetings:pair([hello,am,topic,am,am,hello,nameCall,hello],[topic,plan,bright,wish,gentle,wish,topic,luck]),
    afternoonComments:pair([hi,pm,day,hi,pm,day,pm,nameCall],[pause,rest,pause,rest,pause,rest,again,rest]),
    nightGreetings:pair([thanks,night,eve,thanks,night,eve,night,nameCall],[comfort,calm,comfort,calm,comfort,calm,again,calm]),
    askTodayScore:scorePrompts(score,'今日'),
    askYesterdayScore:scorePrompts(past,'その日'),
    highScoreReactions:respond(high,cheer,0),
    normalScoreReactions:respond(normal,middle,3),
    lowScoreReactions:respond(low,soothe,6),
    askContent:[content,join(nameCall,content),...pair(['ふと振り返ると','気分転換に','少しひと息ついて','目を閉じてみたら','のんびりと','心の中で'],[content])],
    saveCompleteMessages:[saved,join(saved,gratitude),join(gratitude,saved),join(saved,again),join(saved,calm),join(saved,comfort),join(saved,idle),join(nameCall,saved)],
    idleComments:[idle,join(idle,again),join(nameCall,idle),join(idle,rest),join(idle,pause),join(idle,bright),join(idle,plan),join(day,idle)],
    alreadyWrittenComments:[written,join(written,read),join(written,gratitude),join(written,again),join(written,calm),join(written,comfort),join(written,idle),join(nameCall,written)],
    askDiaryContentChoice:[join(done,body),body,join(nameCall,body),join(body,method),join(body,skip)],
  };
  additions.push({id,name,description,personalityType:voice,fallbackCharacterId,home,speech,analysis:{intro,ending,question,finish}});
}
