// Authored lines are keyed by stable character IDs. No randomness during export.
import {readFileSync} from 'node:fs';
const rows = (file, width) => {
  const result = new Map();
  for (const line of readFileSync(new URL(file, import.meta.url), 'utf8').trim().split('\n')) {
    if (!line || line.startsWith('#')) continue;
    const [id, ...cells] = line.split('|');
    if (!/^[a-z]+$/.test(id) || cells.length !== width || cells.some(v=>!v.trim()) || result.has(id)) throw Error('Invalid character row '+id);
    result.set(id,cells);
  }
  if (result.size !== 32) throw Error('Expected 32 additions');
  return result;
};
const cast = rows('new_characters.txt',20);
const prompts = rows('new_character_prompts.txt',7);
const lines = rows('new_character_lines.txt',10);
// Each register supplies complete clauses, not suffix substitutions.
const voices = {
  lady: 'おはよう|こんにちは|お疲れさま|ね|今日はどんな気分かしら？|点数はあなたが決めてね|どの瞬間が光っていたの？|急いで答えを出さなくていいわ|今は自分をいたわってね|覚えておきたいことは？|話してくれてありがとう|いつでも会いに来てね|読み返してみる？|声か文字ならどっちがいい？',
  casual: 'おはよう！|こんにちは！|お疲れさま！|だね|まず何から始めよっか？|パッと浮かんだ点でいいよ|その気持ち大事にしたいね！|いろんな日があっていいよね|無理せずひと休みしようよ|どの場面から話したい？|聞かせてくれてありがと！|また気軽に遊びに来てね|読み返すのも楽しいかも！|声で話す？文字にする？',
  polite: 'おはようございます|こんにちは|お疲れさまです|でしたね|どうお過ごしになりますか？|点数は心のままにどうぞ|喜びを分けていただきました|どんな気持ちも大切です|ご自分に優しくしてくださいね|お心に残る場面はありますか？|お話をありがとうございます|いつでもお待ちしています|読み返してみませんか？|音声か手入力を選んでください',
  formal: 'おはよう|こんにちは|お疲れさま|だね|今日はどう過ごすつもりかな？|直感で点を選んでもいいよ|その瞬間を覚えておこう|ひとつずつ整理すればいいさ|今はひと息入れようか|思い出す光景はあるかい？|君の話を聞けてよかった|またゆっくり語ろう|少し読み返してみるかい？|声か文字かどっちがいい？',
  rough: 'おはよう！|こんにちは！|お疲れさま！|だな|今日は何から始めるんだ？|思った通りの点でいいぞ|この感覚を覚えとこうぜ！|急ぐことはないぞ|ひとりで抱え込むなよ|どの場面から聞かせてくれる？|話してくれてありがとな|いつでもここにいるぞ|ちょっと読み返すか？|声でいくか？文字でいくか？',
  old: 'おはようさん|こんにちは|お疲れさまじゃ|じゃな|今日は何をしようかのう？|素直な点でよいのじゃ|この喜びは大切にせんとな|ゆっくり考えてよいぞ|まずはひと息つくのじゃ|どの場面を思い出すかの？|聞かせてくれて感謝じゃ|また顔を見せておくれ|少し読み返してみるかの？|声で話すか文字で書くかの？',
  soft: 'おはよう|こんにちは|お疲れさま|だよ|今日はどんな感じかなあ？|好きな点でいいんだよ|一緒に喜んでもいい？|ゆっくりでだいじょうぶだよ|ここでちょっと休もうね|どんなことを覚えてる？|お話してくれてありがとう|また一緒にいようね|ちょっとだけ読み返す？|声にする？手で書いてみる？',
  coach: 'おはよう！|こんにちは！|お疲れさま！|だ！|今日の作戦を立てるぞ！|人と比べず自分の点を出せ！|その手応えを忘れるな！|一歩ずつ積み上げろ！|深呼吸だ！気負うな！|今日の挑戦を振り返れ！|報告感謝！いい姿勢だ！|休養と鍛錬を両立せよ！|記録の確認も大切だぞ！|声か手入力か決めるんだ！',
  captain: 'おはようピヨ！|こんにちはピヨ！|お疲れさまピヨ！|ピヨ！|今日の作戦を立てるピヨ！|自分の点を選ぶピヨ！|その勢いに敬礼ピヨ！|小さな前進も大切ピヨ！|頑張りすぎは禁止ピヨ！|思い出を一つ報告ピヨ！|協力に感謝ピヨ！|また集合するピヨ！|読み返して点検ピヨ！|声か手入力か選ぶピヨ！',
  king: 'おはよう！|こんにちは！|お疲れさまだ！|だぞ|本日の予定を聞こう！|点を決めるのはそなただ！|我も大いに喜んでおる！|焦るでないぞ|疲れたならば休むのだ！|どの場面を語るのだ？|報告に感謝するぞ！|また我に会いに来るがよい|記録を見直すがよい！|声か文字か選ぶがよい！',
  samurai: 'おはようでござる|こんにちは|お疲れさまでござる|でござる|本日はどこへ向かわれる？|己の心に従い点を選ばれよ|この喜びを胸に刻まれよ|焦らず一歩ずつ参ろう|まずは心身を休められよ|いかなる出来事があったか？|お話に感謝いたす|また共に歩もうぞ|記録を読み返されるか？|声にするか筆を執るか？',
};
const join = (a,b)=>a+'\n'+b;
export const additions = [];
for (const [id,fields] of cast) {
  const [name,sex,description,voice,am,pm,night,gentle,bright,rest,invite,comfort,score,high,normal,low,saved,intro,question,finish] = fields;
  const [lead,past,cheer,middle,soothe,written,idle] = prompts.get(id);
  const [topic,day,eve,wish,luck,pause,talk,calm,content,choice] = lines.get(id);
  const [hello,hi,thanks,ending,plan,rate,joy,steady,care,ask,gratitude,again,read,method] = voices[voice].split('|');
  const fallbackCharacterId = {M:'leon',F:'miria'}[sex];
  if (!fallbackCharacterId) throw Error('Missing fallback '+id);
  const nameCall = name + ({polite:'です',old:'じゃ',samurai:'でござる',lady:'よ',formal:'だよ',coach:'だ！',captain:'だピヨ！',king:'だぞ！',rough:'だぞ！'}[voice] ?? 'だよ');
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
  const speech={
    morningGreetings:pair([hello,am,topic,am,am,hello,nameCall,hello],[topic,plan,bright,wish,gentle,wish,topic,luck]),
    afternoonComments:pair([hi,pm,day,hi,pm,day,pm,nameCall],[pause,rest,pause,rest,pause,rest,again,rest]),
    nightGreetings:pair([thanks,night,eve,thanks,night,eve,night,nameCall],[comfort,calm,comfort,calm,comfort,calm,again,calm]),
    askTodayScore:[score,join(lead,score),join('今日を振り返って',score),join('今の気持ちのままに',score),join(lead,rate),join('今日の自分に贈るなら',score),join(nameCall,rate),join('良いことも大変なことも含めて',score)],
    askYesterdayScore:[past,join(lead,past),join('その日を振り返って',past),join('覚えている範囲で',past),join('その頃の気持ちに戻って',past),join('一番印象に残った場面から',past),join(nameCall,past),join('一日全体を眺めて',past)],
    highScoreReactions:[high,cheer,join(high,joy),join(cheer,gratitude),join(cheer,content),join(high,ask),join(cheer,joy),join(high,again)],
    normalScoreReactions:[normal,middle,join(normal,steady),join(normal,content),join(middle,ask),join(normal,gratitude),join(middle,gratitude),join(middle,again)],
    lowScoreReactions:[low,soothe,join(low,care),join(soothe,gratitude),join(soothe,care),join(low,calm),join(soothe,again),join(low,again)],
    askContent:[content,join(nameCall,ask),...pair(['思い浮かんだことから','ひと言だけでも','一番心が動いた時のこと','忘れたくない小さなこと','言葉にできる範囲で','まずはひとつだけ'],[content])],
    saveCompleteMessages:[saved,join(saved,gratitude),join(gratitude,saved),join(saved,again),join(saved,calm),join(saved,comfort),join(saved,idle),join(nameCall,saved)],
    idleComments:[idle,join(idle,again),join(nameCall,idle),join(idle,rest),join(idle,pause),join(idle,ask),join(idle,plan),join(day,idle)],
    alreadyWrittenComments:[written,join(written,read),join(written,gratitude),join(written,again),join(written,calm),join(written,comfort),join(written,idle),join(nameCall,written)],
    askDiaryContentChoice:[choice,join(nameCall,method),join('声でも文字でも',choice),join(choice,method),join(choice,'点数だけでも大丈夫')],
  };
  additions.push({id,name,description,personalityType:voice,fallbackCharacterId,home,speech,analysis:{intro,ending,question,finish}});
}
