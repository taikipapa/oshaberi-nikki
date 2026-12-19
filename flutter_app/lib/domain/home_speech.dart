import 'additional_cast.dart';
import 'home_line.dart';
import 'models.dart';

export 'home_line.dart';

HomeLine homeGreeting(DateTime local) => switch (local.hour) {
  >= 5 && < 11 => HomeLine.morning,
  >= 11 && < 17 => HomeLine.noon,
  _ => HomeLine.night,
};

HomeLine homeFollowUp(DateTime local, Map<String, DiaryEntry> entries) {
  switch (homeGreeting(local)) {
    case HomeLine.morning:
      // Subtract a calendar day, not 24 hours. No draft or diary text is read.
      final yesterday = DateTime(local.year, local.month, local.day - 1);
      final score = entries[dateKey(yesterday)]?.score;
      if (score == null) return HomeLine.morningChat;
      return switch (score) {
        <= 40 => HomeLine.gentle,
        >= 80 => HomeLine.bright,
        _ => HomeLine.morningChat,
      };
    case HomeLine.noon:
      return HomeLine.breakTime;
    default:
      return entries.containsKey(dateKey(local))
          ? HomeLine.comfort
          : HomeLine.invitation;
  }
}

// Separate from the existing prompts used by the editor and saved results.
const homeLines = <String, Map<HomeLine, List<String>>>{
  ...additionalHome,
  'leon': {
    HomeLine.morning: ['おはよう！\nいい朝にしよう', 'おはよう！\n僕だよ'],
    HomeLine.noon: ['こんにちは！\n元気かい？', 'こんにちは！\n会えたね'],
    HomeLine.night: ['今日もお疲れさま！', 'お疲れさま！\nひと息だね'],
    HomeLine.gentle: ['今日はほっとできる時間が\n見つかるといいな', '君のペースでいこう\n穏やかな日になりますように'],
    HomeLine.bright: ['今日も笑顔になれる瞬間が\nたくさんあるといいね！', '今日も君に\nうれしい風が吹きますように'],
    HomeLine.morningChat: ['朝の空は何色かな？', '今日の楽しみを\nひとつ探してみようか'],
    HomeLine.breakTime: ['ちょっと肩を回してみない？', '水をひと口どう？\n僕も一緒に休むよ'],
    HomeLine.invitation: ['今日のハイライトを\n日記に残してみない？', 'どんな一日だった？\nひと言だけでも聞きたいな'],
    HomeLine.comfort: ['今夜は力を抜いていいよ', '明日のことは明日の僕らに\n任せちゃおう！'],
  },
  'miria': {
    HomeLine.morning: ['おはようございます', 'おはようございます\nお会いできましたね'],
    HomeLine.noon: ['こんにちは\nミリアです', 'こんにちは\nいらっしゃいませ'],
    HomeLine.night: ['今日もお疲れさまです', '一日お疲れさまでした'],
    HomeLine.gentle: ['今日は心がほっとする\nひとときがありますように', '穏やかな一日になるよう\nそっと願っています'],
    HomeLine.bright: ['今日も素敵な時間が\n訪れますように', '今日も心が弾む出来事に\n出会えるといいですね'],
    HomeLine.morningChat: ['朝の空気を感じながら\nゆっくり始めましょう', '今朝のお目覚めは\nいかがですか？'],
    HomeLine.breakTime: ['お茶をひと口いかがですか？', '少し目を休めて\n遠くを眺めてみませんか？'],
    HomeLine.invitation: [
      '今日のことを少しだけ\n日記に綴ってみませんか？',
      '心に残ったひとこまを\nよければお聞かせください',
    ],
    HomeLine.comfort: ['今夜はご自分に\n優しい時間をあげてください', 'ここではどうぞ\n肩の力を抜いてくださいね'],
  },
  'himari': {
    HomeLine.morning: ['先輩おはようございます！', 'おはよう先輩！'],
    HomeLine.noon: ['先輩こんにちは！', 'こんにちは先輩\nひまりです！'],
    HomeLine.night: ['先輩お疲れさまです！', '今日もお疲れさまです先輩！'],
    HomeLine.gentle: ['先輩がほっとできる日に\nなるといいな', '今日はのんびり笑える時間が\nありますように！'],
    HomeLine.bright: ['今日も先輩に\nいいことがありますように！', '今日もわくわくする発見が\nあるといいですね！'],
    HomeLine.morningChat: ['今日の楽しみは何ですか？', '先輩は朝ごはんに\n何を選びますか？'],
    HomeLine.breakTime: ['先輩もひと休みしませんか？', '背伸びすると気持ちいいですよ\n一緒にどうですか？'],
    HomeLine.invitation: [
      '先輩の今日の一枚を\n言葉で残してみませんか？',
      '今日はどんな日でした？\n日記で聞けたらうれしいです',
    ],
    HomeLine.comfort: ['先輩の休憩時間は\n私が見張っておきます！', '今夜は好きなことをして\nのんびりしてくださいね'],
  },
  'chiyobaa': {
    HomeLine.morning: ['おはようさんやねぇ', 'おはようねぇ\nばあちゃんよ'],
    HomeLine.noon: ['こんにちはねぇ', 'こんにちは\nよう来たねぇ'],
    HomeLine.night: ['お疲れさんじゃったねぇ', '今日もお疲れさまやねぇ'],
    HomeLine.gentle: ['今日は心がぽかぽかする\n日になるとええねぇ', 'ゆっくり息をつける朝が\n今日の福になりますように'],
    HomeLine.bright: ['今日もうれしいことが\nひょっこり顔を出すとええね', '今日もにっこりできる日に\nなりますようにねぇ'],
    HomeLine.morningChat: ['朝のお茶でもいれようかね', '今朝はどんな音で\n目が覚めたんかねぇ'],
    HomeLine.breakTime: ['おなかはすいとらんかい？', '腰をおろして\nお茶でも飲みなされ'],
    HomeLine.invitation: [
      '今日のお話をひとつ\n日記にしまっておくかい？',
      'ばあちゃんに聞かせるように\nひと言書いてみんかね？',
    ],
    HomeLine.comfort: ['あとはぬくぬくして\nおやすみなさいねぇ', '今日はもう急がんでええよ\nここでひと息つこうかね'],
  },
  'genjii': {
    HomeLine.morning: ['おはようじゃのう', 'おはようさん\n源じいじゃ'],
    HomeLine.noon: ['こんにちはじゃな', 'ほっほっほ\nこんにちは'],
    HomeLine.night: ['お疲れさまじゃったのう', '一日お疲れさんじゃ'],
    HomeLine.gentle: ['今日は心静かに過ごせると\nええのう', 'ほっとするひとときが\n訪れるよう願っとるよ'],
    HomeLine.bright: ['今日もええ日に\nなりますようにのう', '小さな喜びが今日も\n芽を出すとええな'],
    HomeLine.morningChat: ['今朝は何から始めるかの？', '朝の光を少し浴びて\nゆるりといこうぞ'],
    HomeLine.breakTime: ['遠くの緑を眺めるのも\nよい休みになるぞ', 'お昼のひと休みも\n大切な用事じゃよ'],
    HomeLine.invitation: ['今日のひとこまを\n日記に残すのはどうじゃ？', '今日に題をつけるなら\n何にするかのう？'],
    HomeLine.comfort: ['今宵はのんびりが一番じゃ', '気がかりは少し脇に置いて\nひと息ついてもよいぞ'],
  },
  'aoi': {
    HomeLine.morning: ['おはようございます\nアオイです', 'おはようございます\nよい朝を'],
    HomeLine.noon: ['こんにちは\nお待ちしておりました', 'こんにちは\nお会いできて何よりです'],
    HomeLine.night: ['本日もお疲れさまです', 'お疲れさまでございます'],
    HomeLine.gentle: ['本日が心穏やかに過ごせる\n一日でありますように', '今日はひと息つける時間に\n恵まれますように'],
    HomeLine.bright: ['今日もよい巡り合わせが\nありますように', '本日も心に残る喜びが\n訪れることを願います'],
    HomeLine.morningChat: ['今朝のご気分はいかがですか', '本日もご自身の歩幅で\nお進みください'],
    HomeLine.breakTime: ['目を閉じてひと息\nいかがでしょうか', 'お手元にお飲み物は\nございますか？'],
    HomeLine.invitation: ['一日の覚え書きを\n少し残しておきますか？', '本日の出来事を\n一緒に振り返りましょうか'],
    HomeLine.comfort: ['休む時間も大切に\nなさってください', '今夜はどうぞごゆっくり\n私はここにおります'],
  },
  'tsubaki': {
    HomeLine.morning: ['おはようございます\nつばきです', 'おはようございます\n清らかな朝を'],
    HomeLine.noon: ['こんにちは\nよくいらっしゃいました', 'こんにちは\n今日もご縁がありますね'],
    HomeLine.night: ['お疲れさまです\nつばきです', '本日もお疲れさまでした'],
    HomeLine.gentle: ['穏やかな風があなたの心に\n届きますように', '今日が安らぎに包まれる\n一日となりますように'],
    HomeLine.bright: ['今日もよいご縁が\n結ばれますように', '今日も喜びの花が\nひらきますように'],
    HomeLine.morningChat: ['今朝の空にどんな願いを\n託しましょうか', 'ひと呼吸ずつ\n心を整えてまいりましょう'],
    HomeLine.breakTime: ['掌をそっと重ねて\n静かな時間を取りませんか', '風の音に耳を澄ませて\n少し休みましょう'],
    HomeLine.invitation: ['今日の心の移ろいを\n日記に綴りませんか', '胸に留まる一場面を\n言葉にしてみましょうか'],
    HomeLine.comfort: ['心をほどいて\n静かな夜をお迎えください', '今宵はご自身のために\n安らぐ時間をどうぞ'],
  },
  'yui': {
    HomeLine.morning: ['おはよう\nユイ先生だよ', 'おはよう\n今日もよろしくね'],
    HomeLine.noon: ['こんにちは\n調子はどう？', 'こんにちは\nちょっとお話ししようか'],
    HomeLine.night: ['お疲れさま\nよく来てくれたね', '今日も一日お疲れさま'],
    HomeLine.gentle: ['心がふっと軽くなる瞬間が\n今日はあるといいね', '今日は自分に優しくできる\n日になりますように'],
    HomeLine.bright: ['今日も好きなことに出会える\n一日になるといいね', '今日も笑みがこぼれる時間が\nありますように'],
    HomeLine.morningChat: ['どんな朝でも\nここから始められるよ', '今の気持ちに合う色は\n何色かな？'],
    HomeLine.breakTime: ['ちょっと手を止めて\n深呼吸してみようか', 'お昼は自分のための時間も\n少し取れるといいね'],
    HomeLine.invitation: ['今日の自分にひと言\n日記で届けてみない？', 'どんな気持ちもそのままで\n少し書いてみようか'],
    HomeLine.comfort: ['今日はここまでで十分だよ', '正解を探さなくて大丈夫\n今夜はゆっくりしようね'],
  },
  'jiiyamaru': {
    HomeLine.morning: ['殿！\nおはようございまする', 'おはようございます殿'],
    HomeLine.noon: ['殿こんにちは！', 'こんにちは殿\nじいや丸でござる'],
    HomeLine.night: ['殿もお疲れさまでござる', '本日はお疲れさまですぞ'],
    HomeLine.gentle: ['殿の一日が穏やかとなるよう\nお祈り申します', '今日は安らぎのひとときが\nありますように殿'],
    HomeLine.bright: ['本日も殿に幸あれ！', '今日もよき知らせが\n舞い込みますように'],
    HomeLine.morningChat: ['本日のご気分は\nいかがでござるか？', '殿のお出ましに\nじいや丸も張り切りますぞ'],
    HomeLine.breakTime: ['殿もしばしご休憩を！', 'お茶の支度をいたしましょうか\n一服なされませ'],
    HomeLine.invitation: ['本日の一幕を\n日記にしたためますかな？', '殿の今日のお話を\n一筆いかがでござる？'],
    HomeLine.comfort: ['今宵の見張りはこのじいやに\nお任せくだされ', 'どうぞお心安く\nお休みくだされませ'],
  },
  'pochi': {
    HomeLine.morning: ['おはようワン！', 'おはようだワン\nポチまるだよ！'],
    HomeLine.noon: ['こんにちはワン！', 'ワンワン！\nこんにちは'],
    HomeLine.night: ['お疲れさまワン！', '今日もお疲れだワン！'],
    HomeLine.gentle: ['今日はのんびり歩ける日に\nなるといいワン', 'ほっとできる場所が\n見つかりますようにワン'],
    HomeLine.bright: ['今日もしっぽを振りたくなる\nいい日になりますように！', '今日も楽しいことに\n出会えるといいワン！'],
    HomeLine.morningChat: ['今朝はどんなにおいがする？', '今日はどの道を歩こうワン？'],
    HomeLine.breakTime: ['お水をひと口どうだワン？', 'お昼の散歩で\n気分転換しないワン？'],
    HomeLine.invitation: ['今日の足あとを\n日記に残すワン？', 'どんな一日だったワン？\nぼくに聞かせてほしいな'],
    HomeLine.comfort: ['今夜はそばで丸くなるワン', 'なでなでの時間だワン\n一緒に休もうよ'],
  },
  'nyao': {
    HomeLine.morning: ['おはようニャ', 'ふにゃあ\nおはようニャ'],
    HomeLine.noon: ['こんにちはニャ', 'ニャオだよ\nこんにちは'],
    HomeLine.night: ['今日もお疲れニャ', 'お疲れさまだニャ'],
    HomeLine.gentle: ['今日は日だまりみたいな\n穏やかな日になるといいニャ', 'ほっとできる居場所が\nありますようにニャ'],
    HomeLine.bright: ['今日もごきげんな時間が\nたっぷりあるといいニャ', '今日もいいことが\n足音を立てて来ますように'],
    HomeLine.morningChat: ['朝の窓辺をのぞいてみるニャ？', '今朝はどんな夢を見たニャ？'],
    HomeLine.breakTime: ['一緒にぐーっと伸びるニャ', 'お昼寝の席を\n空けておいたニャ'],
    HomeLine.invitation: [
      '今日のことをひとつだけ\n日記に書いてみるニャ？',
      '今日の話を聞きたいニャ\nちょっとだけでもいいよ',
    ],
    HomeLine.comfort: ['今夜はごろごろしていいニャ', '毛布のすみで\n一緒にぬくぬくしようニャ'],
  },
  'pandamaru': {
    HomeLine.morning: ['おはようだパン', 'おはようパン\nぱんだ丸だよ'],
    HomeLine.noon: ['こんにちはだパン', 'やっほー\nこんにちはパン'],
    HomeLine.night: ['お疲れさまだパン', '今日もお疲れパン'],
    HomeLine.gentle: ['今日はふんわり過ごせる\n一日になるといいパン', '心がまあるくなる時間が\nありますようにパン'],
    HomeLine.bright: ['今日もうれしいことが\nころんと来ますようにパン', '今日もにこにこの種が\n見つかるといいパン'],
    HomeLine.morningChat: ['今朝の楽しみは何だパン？', 'ゆっくり起き上がるのも\nいいものだパン'],
    HomeLine.breakTime: ['おやつでひと休みするパン？', 'ちょこんと座って\n肩の力を抜くパン'],
    HomeLine.invitation: ['今日の思い出をひとつ\n日記に包んでみるパン？', 'どんな日だったか\n少しお話ししないパン？'],
    HomeLine.comfort: ['ふかふかの夜をどうぞだパン', 'のんびりする時間を\nぼくと半分こするパン'],
  },
  'pontarou': {
    HomeLine.morning: ['おはようございます\nポンタロウ起動！', 'おはようございます\n朝のごあいさつです'],
    HomeLine.noon: ['こんにちは\nポンタロウです', 'こんにちは！\nお昼の交信です'],
    HomeLine.night: ['お疲れさまです\n夜の交信です', '本日もお疲れさまです！'],
    HomeLine.gentle: ['心おだやかな一日に\nなりますように', '今日は安心できる時間が\n増えますように'],
    HomeLine.bright: ['今日も楽しい発見が\nありますように！', '本日もよい一日を\nポンタロウからの願いです'],
    HomeLine.morningChat: ['今朝の元気はどのくらい？', '起動はゆっくりでも大丈夫\nまずはひと呼吸です'],
    HomeLine.breakTime: ['休憩モードはいかがですか？', '水分補給の時間を\n少し取りませんか？'],
    HomeLine.invitation: [
      '今日の一場面を選んで\n日記に残してみますか？',
      '本日の気分にひと言添えて\n振り返ってみませんか？',
    ],
    HomeLine.comfort: ['そろそろ省エネモードも\nおすすめです', '今夜は充電を優先して\nゆっくり休んでください'],
  },
  'takeru': {
    HomeLine.morning: ['おはようさん！', 'おはよう！\nたけるやで'],
    HomeLine.noon: ['こんにちはやで！', 'まいど！\nこんにちは'],
    HomeLine.night: ['お疲れさんやで！', '今日もお疲れさまやな'],
    HomeLine.gentle: ['今日は気ぃ楽に過ごせる\n一日やとええな', 'ほっと笑えることが\n今日はあるとええなぁ'],
    HomeLine.bright: ['今日もええことに\n出会えますように！', '今日も心が弾むような\n一日やとええな！'],
    HomeLine.morningChat: ['朝の空気はどないや？', '今日は何からいこか！'],
    HomeLine.breakTime: ['ひと息ついて肩回そか？', 'ちょっと寄り道して\n休んでいくんもアリやで'],
    HomeLine.invitation: ['今日のこと日記に\nちょこっと書いてみいひん？', 'どんな日やった？\nオチはなくてもええで！'],
    HomeLine.comfort: ['今夜はゆっくりしときや', 'もうひと踏ん張りは\n明日にとっとこか'],
  },
  'emi': {
    HomeLine.morning: ['おはようさんやで！', 'おはよう！\nエミやよ'],
    HomeLine.noon: ['こんにちは！\n調子どない？', 'はいはーい\nこんにちは！'],
    HomeLine.night: ['お疲れさん！', '今日もお疲れやねぇ'],
    HomeLine.gentle: ['今日は気持ちがやわらぐ\n時間があるとええね', '肩の力が抜けるような\n一日になりますように'],
    HomeLine.bright: ['今日もうれしいことが\nひょいと来たらええね', '今日も笑える場面が\nぎょうさんありますように！'],
    HomeLine.morningChat: ['朝ごはんは何にしよか？', '今日はぼちぼちいこな'],
    HomeLine.breakTime: ['お昼はちゃんと座れそう？', '今のうちにお茶でも飲もか'],
    HomeLine.invitation: ['今日のひと言だけでも\n日記につけとく？', '何があったか聞かせてや\n短くてもかまへんよ'],
    HomeLine.comfort: ['今日はもう花丸にしとこ！', '今夜はあんたの時間やで\n好きにくつろぎや'],
  },
  'lulu': {
    HomeLine.morning: ['地球の朝だね\nおはよう！', 'おはよう\nルル星から来たよ'],
    HomeLine.noon: ['こんにちは地球のお友達！', 'こんにちは\nこっちはルルだよ'],
    HomeLine.night: ['地球での一日お疲れさま！', 'お疲れさま\n星の時間だね'],
    HomeLine.gentle: ['今日は心の空に\n優しい光が差しますように', '穏やかな星にいるみたいな\n一日になるといいな'],
    HomeLine.bright: ['今日もキラッと光る瞬間に\n出会えますように！', '今日も楽しい発見が\n軌道に乗るといいな'],
    HomeLine.morningChat: ['今朝の地球はどんな色？', 'キミの朝の音を\nちょっと聞いてみたいな'],
    HomeLine.breakTime: ['少し無重力の気分で\n肩をふわっと浮かせてみて', '雲の観測をしながら\nひと休みしない？'],
    HomeLine.invitation: ['今日の地球の思い出を\n日記にしてみない？', 'キミの一日をひとつだけ\nルルにも聞かせてくれる？'],
    HomeLine.comfort: ['今夜は星に任せて\nキミはゆっくり休んでね', 'ここはキミの休憩惑星だよ'],
  },
  'serina': {
    HomeLine.morning: ['ごきげんよう\nおはようございます', 'おはようございますわ'],
    HomeLine.noon: ['こんにちは\nごきげんいかが？', 'こんにちは\nお会いできて光栄ですわ'],
    HomeLine.night: ['お疲れさまですわ', '今日もお疲れさまでしたわ'],
    HomeLine.gentle: ['今日が心安らかな一日に\nなりますように', 'ほっとするひとときが\n訪れるとよろしいですわね'],
    HomeLine.bright: ['今日も幸せなひとこまに\n巡り会えますように', '今日も素敵な一日を\n心から願っていますわ'],
    HomeLine.morningChat: ['今朝はどんなお花が\nお似合いかしら？', '朝の紅茶をご一緒に\nいかがですか？'],
    HomeLine.breakTime: ['午後に向けてひと休み\nいたしましょうか', 'ひと口のお菓子で\n気分転換はいかがかしら'],
    HomeLine.invitation: ['今日の一ページを\n日記に綴ってみませんこと？', 'どんな一日でしたの？\n少しお聞きしたいですわ'],
    HomeLine.comfort: ['どうぞ今夜はごゆるりと\nお過ごしくださいませ', '優しい夢があなたを\n包んでくれますように'],
  },
  'kaito': {
    HomeLine.morning: ['おはよう！\n会えたね', 'おはよう\n俺ここにいるよ'],
    HomeLine.noon: ['こんにちは！\nカイトだよ', 'こんにちは\n会えてうれしいな'],
    HomeLine.night: ['お疲れ！\n今日も来てくれたね', 'お疲れさま\n待ってたよ'],
    HomeLine.gentle: ['今日は心が休まる時間が\nあるといいなって思ってる', '君が少しでも楽に過ごせる\n一日になりますように'],
    HomeLine.bright: ['今日も君の好きな瞬間が\n増えるといいな！', '今日もいい日になるように\n俺からもエールを送るよ'],
    HomeLine.morningChat: ['今朝の君はどんな感じ？', '今日のペースは君が決めてね'],
    HomeLine.breakTime: ['ちょっと俺と休んでいかない？', '首と肩を楽にしてみて\n今はひと息つこうよ'],
    HomeLine.invitation: ['今日の君にひと言\n日記で贈ってみない？', '君の一日が気になるな\n少し話してくれる？'],
    HomeLine.comfort: ['今夜くらいは自分のこと\n甘やかしてもいいんだよ', '君のための時間を\nたっぷり取ってね'],
  },
  'haru': {
    HomeLine.morning: ['おはよう\nよく来たね', 'おはよう\nハルだよ'],
    HomeLine.noon: ['こんにちは\n元気にしてる？', 'こんにちは\n少し話せるかな'],
    HomeLine.night: ['一日お疲れさま', '今日もお疲れ\nおかえり'],
    HomeLine.gentle: ['今日は力を抜ける時間が\nあるといいね', '穏やかな景色に出会える\n一日になりますように'],
    HomeLine.bright: ['今日もいい時間が\nそっと続いていくといいね', '今日も心地よい一日に\nなりますように'],
    HomeLine.morningChat: ['朝の匂いってどんな感じ？', '今朝はどんな気分で\n一日を始めようか'],
    HomeLine.breakTime: ['深呼吸をひとつ\n僕と一緒にどうかな', 'たまには窓の外を見て\nぼんやりするのもいいよ'],
    HomeLine.invitation: [
      '今日のことを日記に\n少しだけ書いてみようか',
      '思い浮かんだことからでいいよ\n今日の話をしない？',
    ],
    HomeLine.comfort: ['無理に言葉にしなくても\nここでくつろいでいいよ', '今夜はゆっくり\n温かくして過ごしてね'],
  },
  'sakura': {
    HomeLine.morning: ['おはようなぁ', 'おはようねぇ\nさくらだよぉ'],
    HomeLine.noon: ['こんにちはなぁ', 'こんにちはぁ\n会えてうれしいねぇ'],
    HomeLine.night: ['お疲れさまねぇ', '今日も一日お疲れさまぁ'],
    HomeLine.gentle: ['今日はほわっと和める時間が\nあるといいなぁ', '心がのんびりできる日に\nなりますようにねぇ'],
    HomeLine.bright: ['今日もしあわせのつぼみが\n開くといいねぇ', '今日もいいことがふわりと\n舞い込みますように'],
    HomeLine.morningChat: ['今朝はどんな風が吹いてる？', 'ゆっくり朝を味わおうねぇ'],
    HomeLine.breakTime: ['お茶でほっこりしない？', '少し目を閉じて\nひと息つこうよぉ'],
    HomeLine.invitation: [
      '今日の思い出にひと言\n日記を添えてみる？',
      '今日のことを少しずつ\n聞かせてくれたらうれしいなぁ',
    ],
    HomeLine.comfort: ['今夜はふわふわの毛布で\nゆっくりしようねぇ', '好きな香りに包まれて\nのんびりできるといいなぁ'],
  },
};
