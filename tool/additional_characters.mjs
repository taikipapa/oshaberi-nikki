// Authored lines are keyed by stable character IDs. No randomness during export.
import {readFileSync} from 'node:fs';
const rows = (file, width, count=44) => {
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
const lines = rows('new_character_lines.txt',11);
// Each register supplies complete clauses, not suffix substitutions.
const voices = {
  sister: 'おはようさん|やあ元気かい？|お疲れさん|だね|何から片付けるんだい？|何が気にかかるんだい？|話せてよかったよ|また顔を見せなよ|読み返してみるかい？|点だけでもいいんだよ|声でも文字でもいいよ',
  kyoto: 'おはようさん|こんにちは|お疲れさんどす|どすなあ|今朝のお加減はどない？|何が心に残りはった？|ほんまにおおきに|またおいでやす|読み返してみはる？|点だけでもええんよ|声でも文字でもええよ',
  hakata: 'おはよう！|こんにちは！|お疲れさまやね|やね|今日はどげん過ごすと？|どの話からにすると？|話してくれてありがとね|また寄っていきんしゃい|読み返してみらん？|点だけでもよかよ|声でも文字でもよかよ',
  lady: 'おはよう|こんにちは|お疲れさま|ね|今日はどんな気分かしら？|覚えておきたいことは？|話してくれてありがとう|いつでも会いに来てね|読み返してみる？|どちらでもいいのよ|声でも文字でもいいわよ',
  casual: 'おはよう！|こんにちは！|お疲れさま！|だね|まず何から始めよっか？|どの場面から話したい？|聞かせてくれてありがと！|また気軽に遊びに来てね|読み返すのも楽しいかも！|点数だけでもいいよ！|声でも文字でもいいよ！',
  polite: 'おはようございます|こんにちは|お疲れさまです|でしたね|どうお過ごしになりますか？|お心に残る場面はありますか？|お話をありがとうございます|いつでもお待ちしています|読み返してみませんか？|点数だけでも大丈夫です|声と文字のどちらでもどうぞ',
  formal: 'おはよう|こんにちは|お疲れさま|だね|今日はどう過ごすつもりかな？|思い出す光景はあるかい？|君の話を聞けてよかった|またゆっくり語ろう|少し読み返してみるかい？|点数だけでも構わないよ|声でも文字でもいいよ',
  rough: 'おはよう！|こんにちは！|お疲れさま！|だな|今日は何から始めるんだ？|どの場面から聞かせてくれる？|話してくれてありがとな|いつでもここにいるぞ|ちょっと読み返すか？|点数だけでもいいぜ|声でも文字でもいけるぞ',
  old: 'おはようさん|こんにちは|お疲れさまじゃ|じゃな|今日は何をしようかのう？|どの場面を思い出すかの？|聞かせてくれて感謝じゃ|また顔を見せておくれ|少し読み返してみるかの？|点数だけでもよいぞ|声でも文字でもよいぞ',
  soft: 'おはよう|こんにちは|お疲れさま|だよ|今日はどんな感じかなあ？|どんなことを覚えてる？|お話してくれてありがとう|また一緒にいようね|ちょっとだけ読み返す？|点数だけでもいいよ|声でも文字でもいいよ',
  coach: 'おはよう！|こんにちは！|お疲れさま！|だ！|今日の作戦を立てるぞ！|挑戦を振り返れ！|報告に感謝するぞ！|休養と鍛錬を両立せよ！|記録の確認も大切だぞ！|点数だけでも構わん！|声でも文字でもいいぞ！',
  captain: 'おはようピヨ！|こんにちはピヨ！|お疲れさまピヨ！|ピヨ！|今日の作戦を立てるピヨ！|思い出を一つ報告ピヨ！|協力に感謝ピヨ！|また集合するピヨ！|読み返して点検ピヨ！|点数だけでもいいピヨ！|声でも文字でもいいピヨ！',
  king: 'おはよう！|こんにちは！|お疲れさまだ！|だぞ|本日の予定を聞こう！|どの場面を語るのだ？|報告に感謝するぞ！|また我に会いに来るがよい|記録を見直すがよい！|点数だけでもよいぞ|声でも文字でもよいぞ',
  samurai: 'おはようでござる|こんにちは|お疲れさまでござる|でござる|本日はどこへ向かわれる？|いかなる出来事があったか？|お話に感謝いたす|また共に歩もうぞ|記録を読み返されるか？|点数のみでもよいでござる|声でも筆でも構わぬぞ',
};
const join = (a,b)=>a+'\n'+b;
export const additions = [];
for (const [id,fields] of cast) {
  const [name,sex,description,voice,am,pm,night,gentle,bright,rest,invite,comfort,score,high,normal,low,saved,intro,question,finish] = fields;
  const [lead,past,cheer,middle,soothe,written,idle,points,body] = prompts.get(id);
  const [topic,day,eve,wish,luck,pause,talk,calm,content,choice,reply] = lines.get(id);
  const [hello,hi,thanks,ending,plan,ask,gratitude,again,read,skip,method] = voices[voice].split('|');
  const fallbackCharacterId = {M:'leon',F:'miria'}[sex];
  if (!fallbackCharacterId) throw Error('Missing fallback '+id);
  const nameCall = name + ({sister:'だよ',kyoto:'どす',hakata:'ばい',polite:'です',old:'じゃ',samurai:'でござる',lady:'よ',formal:'だよ',coach:'だ！',captain:'だピヨ！',king:'だぞ！',rough:'だぞ！'}[voice] ?? 'だよ');
  const home = {
    morning:[join(hello,am),join(hello,nameCall)],
    noon:[join(hi,pm),join(hi,day)],
    night:[join(thanks,night),join(thanks,eve)],
    gentle:[gentle,wish], bright:[bright,luck],
    morningChat:[topic,join(nameCall,plan)],
    breakTime:[rest,pause], invitation:[invite,talk], comfort:[comfort,calm],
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
  const emphasis = {
    sister:'気が向いたらでいいよ', kyoto:'ひと言でもええんよ', hakata:'短くてもよかけんね',
    lady:'決めるのはあなたよ', polite:'ご無理はなさらずに', casual:'ひと言でもいいよ！',
    soft:'ひと言でもいいんだよ', formal:'君の好きにしていいよ', old:'気の向くままでよいのじゃ',
    rough:'ひと言でもいいんだぜ', coach:'一行からでも十分だ！', captain:'一行でも立派ピヨ！',
    king:'一言でもよいのだぞ', samurai:'一筆でも十分でござる',
  }[voice];
  const choiceLines = {
    gou: [join(choice,reply),join(body,skip),join('出来事も記録するか？',emphasis),join('本文も書いていくか？',method),join('日記にひと言添えるか？','決めるのはお前だ！')],
    maou: [join(choice,reply),join(body,skip),join('この先も書き記すか？',emphasis),join('日記に言葉も添えるか？',method),join('出来事も書き残すか？','我はここで待とう')],
  }[id];
  const speech={
    morningGreetings:pair([hello,am,topic,am,am,hello,nameCall,hello],[topic,plan,bright,wish,gentle,wish,topic,luck]),
    afternoonComments:pair([hi,pm,day,hi,pm,day,pm,nameCall],[pause,rest,pause,rest,pause,rest,again,rest]),
    nightGreetings:pair([thanks,night,eve,thanks,night,eve,night,nameCall],[comfort,calm,comfort,calm,comfort,calm,again,calm]),
    askTodayScore:scorePrompts(score,'今日'),
    askYesterdayScore:scorePrompts(past,'その日'),
    highScoreReactions:respond(high,cheer,0),
    normalScoreReactions:respond(normal,middle,3),
    lowScoreReactions:respond(low,soothe,6),
    askContent:[content,join(nameCall,ask),...pair(['思い浮かんだことから','ひと言だけでも','一番心が動いた時のこと','忘れたくない小さなこと','言葉にできる範囲で','まずはひとつだけ'],[content])],
    saveCompleteMessages:[saved,join(saved,gratitude),join(gratitude,saved),join(saved,again),join(saved,calm),join(saved,comfort),join(saved,idle),join(nameCall,saved)],
    idleComments:[idle,join(idle,again),join(nameCall,idle),join(idle,rest),join(idle,pause),join(idle,ask),join(idle,plan),join(day,idle)],
    alreadyWrittenComments:[written,join(written,read),join(written,gratitude),join(written,again),join(written,calm),join(written,comfort),join(written,idle),join(nameCall,written)],
    askDiaryContentChoice:choiceLines ?? [join(choice,reply),body,join(body,emphasis),join(choice,method),join(body,skip)],
  };
  additions.push({id,name,description,personalityType:voice,fallbackCharacterId,home,speech,analysis:{intro,ending,question,finish}});
}
