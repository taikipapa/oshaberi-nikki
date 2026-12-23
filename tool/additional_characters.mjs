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
const reactions = rows('new_character_reactions.txt',9);
const cast = rows('new_characters.txt',20);
const prompts = rows('new_character_prompts.txt',9);
const lines = rows('new_character_lines.txt',9);
// Each register supplies complete clauses, not suffix substitutions.
const voices = {
  sister: 'おはようさん|やあ元気かい？|お疲れさん|だね|何から片付けるんだい？|また顔を見せなよ|読み返してみるかい？|点だけでもいいんだよ|声でも文字でもいいよ|思いつくままでいいよ|だいたいで構わないよ|正解なんてないからね',
  kyoto: 'おはようさん|こんにちは|お疲れさんどす|どすなあ|今朝のお加減はどない？|またおいでやす|読み返してみはる？|点だけでもええんよ|声でも文字でもええよ|思いつくままでええよ|だいたいでよろしおす|正解はあらしまへん',
  hakata: 'おはよう！|こんにちは！|お疲れさまやね|やね|今日はどげん過ごすと？|また寄っていきんしゃい|読み返してみらん？|点だけでもよかよ|声でも文字でもよかよ|思いつくままでよかよ|だいたいでよかけんね|正解はなかけんね',
  lady: 'おはよう|こんにちは|お疲れさま|ね|今日はどんな気分かしら？|いつでも会いに来てね|読み返してみる？|どちらでもいいのよ|声でも文字でもいいわよ|思いつくままでいいのよ|だいたいで構わないわ|正解なんてないのよ',
  casual: 'おはよう！|こんにちは！|お疲れさま！|だね|まず何から始めよっか？|また気軽に遊びに来てね|読み返すのも楽しいかも！|点数だけでもいいよ！|声でも文字でもいいよ！|思いつくままでいいよ！|だいたいで大丈夫だよ！|正解なんてないからね！',
  polite: 'おはようございます|こんにちは|お疲れさまです|でしたね|どうお過ごしになりますか？|いつでもお待ちしています|読み返してみませんか？|点数だけでも大丈夫です|声と文字のどちらでもどうぞ|思いつくままで大丈夫です|だいたいで構いませんよ|正解はありませんからね',
  formal: 'おはよう|こんにちは|お疲れさま|だね|今日はどう過ごすつもりかな？|またゆっくり語ろう|少し読み返してみるかい？|点数だけでも構わないよ|声でも文字でもいいよ|思いつくままでいいよ|だいたいで構わないさ|正解はないからね',
  rough: 'おはよう！|こんにちは！|お疲れさま！|だな|今日は何から始めるんだ？|いつでもここにいるぞ|ちょっと読み返すか？|点数だけでもいいぜ|声でも文字でもいけるぞ|思いつくままでいいぞ|だいたいで構わないぜ|正解なんてないからな',
  old: 'おはようさん|こんにちは|お疲れさまじゃ|じゃな|今日は何をしようかのう？|また顔を見せておくれ|少し読み返してみるかの？|点数だけでもよいぞ|声でも文字でもよいぞ|思いつくままでよいぞ|だいたいで構わぬよ|正解などないからの',
  soft: 'おはよう|こんにちは|お疲れさま|だよ|今日はどんな感じかなあ？|また一緒にいようね|ちょっとだけ読み返す？|点数だけでもいいよ|声でも文字でもいいよ|思いつくままでいいよ|だいたいで大丈夫だよ|正解はないからね',
  coach: 'おはよう！|こんにちは！|お疲れさま！|だ！|今日の作戦を立てるぞ！|休養と鍛錬を両立せよ！|記録の確認も大切だぞ！|点数だけでも構わん！|声でも文字でもいいぞ！|思いつくままでいいぞ！|だいたいで構わんぞ！|正解はひとつじゃないぞ！',
  captain: 'おはようピヨ！|こんにちはピヨ！|お疲れさまピヨ！|ピヨ！|今日の作戦を立てるピヨ！|また集合するピヨ！|読み返して点検ピヨ！|点数だけでもいいピヨ！|声でも文字でもいいピヨ！|思いつくままでいいピヨ！|だいたいで大丈夫ピヨ！|正解はないピヨ！',
  king: 'おはよう！|こんにちは！|お疲れさまだ！|だぞ|本日の予定を聞こう！|また我に会いに来るがよい|記録を見直すがよい！|点数だけでもよいぞ|声でも文字でもよいぞ|思いつくままでよいぞ|だいたいで構わぬぞ|正解などないのだ',
  samurai: 'おはようでござる|こんにちは|お疲れさまでござる|でござる|本日はどこへ向かわれる？|また共に歩もうぞ|記録を読み返されるか？|点数のみでもよいでござる|声でも筆でも構わぬぞ|思いつくままで構わぬぞ|おおよそでよいでござる|正解はないでござる',
};
const join = (a,b)=>a+'\n'+b;
export const additions = [];
for (const [id,fields] of cast) {
  const [name,sex,description,voice,am,pm,night,gentle,bright,rest,invite,comfort,score,high,normal,low,saved,intro,question,finish] = fields;
  const [lead,past,cheer,middle,soothe,written,idle,points,body] = prompts.get(id);
  const [topic,day,eve,wish,luck,pause,talk,calm,content] = lines.get(id);
  const [hello,hi,thanks,ending,plan,again,read,skip,method,free,rough,open] = voices[voice].split('|');
  const fallbackCharacterId = {M:'leon',F:'miria'}[sex];
  if (!fallbackCharacterId) throw Error('Missing fallback '+id);
  const home = {
    morning:[join(hello,am),hello],
    noon:[join(hi,pm),join(hi,day)],
    night:[join(thanks,night),join(thanks,eve)],
    gentle:[gentle,wish], bright:[bright,luck],
    morningChat:[topic,plan],
    breakTime:[rest,pause], invitation:[invite,talk.replaceAll('\\n','\n')], comfort:[comfort,calm],
  };
  // Prompts use distinct observations and questions for the same situation.
  const pair=(lead,reply)=>lead.map((line,i)=>line === null ? reply[i%reply.length] : join(line,reply[i%reply.length]));
  // Both orders give a different opening while keeping each thought on its own line.
  const respond = (a,b,offset) => {
    const [x,y,z] = reactions.get(id).slice(offset,offset+3);
    return [join(a,x),join(b,y),join(z,a),join(x,b),join(a,y),join(b,z),join(y,b),join(x,a)];
  };
  const scorePrompts = (question,day) => [
    question, join(lead,question), join(day+'を振り返って',points),
    join(free,question), join(rough,question),
    join(day+'の満足度は',points), join(open,question),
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
    morningGreetings:pair([hello,am,topic,am,am,hello,null,hello],[topic,plan,bright,wish,gentle,wish,topic,luck]),
    afternoonComments:pair([hi,pm,day,hi,pm,day,pm,null],[pause,rest,pause,rest,pause,rest,again,rest]),
    nightGreetings:pair([thanks,night,eve,thanks,night,eve,night,null],[comfort,calm,comfort,calm,comfort,calm,again,calm]),
    askTodayScore:scorePrompts(score,'今日'),
    askYesterdayScore:scorePrompts(past,'その日'),
    highScoreReactions:respond(high,cheer,0),
    normalScoreReactions:respond(normal,middle,3),
    lowScoreReactions:respond(low,soothe,6),
    askContent:[content,...pair(['ふと振り返ると','気分転換に','少しひと息ついて','目を閉じてみたら','のんびりと','心の中で'],[content])],
    saveCompleteMessages:[saved,join(saved,gratitude),join(gratitude,saved),join(saved,again),join(saved,calm),join(saved,comfort),join(saved,idle)],
    idleComments:[idle,join(idle,again),join(idle,rest),join(idle,pause),join(idle,bright),join(idle,plan),join(day,idle)],
    alreadyWrittenComments:[written,join(written,read),join(written,gratitude),join(written,again),join(written,calm),join(written,comfort),join(written,idle)],
    askDiaryContentChoice:[join(done,body),body,join(body,method),join(body,skip)],
  };
  additions.push({id,name,description,personalityType:voice,fallbackCharacterId,home,speech,analysis:{intro,ending,question,finish}});
}
