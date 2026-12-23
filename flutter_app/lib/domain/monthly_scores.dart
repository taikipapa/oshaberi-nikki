import 'additional_cast.dart';
import 'japan_holidays.dart';
import 'models.dart';

String pointLabel(num value) => value.round().toString();
double? averagePoints(Iterable<int> values) => values.isEmpty
    ? null
    : (values.reduce((a, b) => a + b) / values.length).roundToDouble();

/// A snapshot of scores only. Absence and a recorded zero have different meanings.
class MonthlyScores {
  MonthlyScores(this.month, Map<String, DiaryEntry> entries, DateTime today) {
    for (
      int day = 1;
      day <= DateTime.utc(month.year, month.month + 1, 0).day;
      day++
    ) {
      final date = DateTime.utc(month.year, month.month, day);
      if (date.isAfter(DateTime.utc(today.year, today.month, today.day))) break;
      final score = entries[dateKey(date)]?.score;
      if (score == null) continue;
      byDay[day] = score;
      weekdays[date.weekday % 7].add(score);
      final weekend = date.weekday >= DateTime.saturday || isJapanHoliday(date);
      (weekend ? holidays : workdays).add(score);
    }
  }
  final DateTime month;
  final byDay = <int, int>{};
  final weekdays = List.generate(7, (_) => <int>[]);
  final holidays = <int>[], workdays = <int>[];
  static const names = '日月火水木金土';
  List<double?> get means => weekdays.map(averagePoints).toList();
  List<double?> get comparison => [
    averagePoints(workdays),
    averagePoints(holidays),
  ];
  double? get difference => holidays.isEmpty || workdays.isEmpty
      ? null
      : comparison.last! - comparison.first!;
  String get average => pointLabel(averagePoints(byDay.values)!);
  int get high => byDay.values.reduce((a, b) => a > b ? a : b);
  int get low => byDay.values.reduce((a, b) => a < b ? a : b);
  int dayOf(int score) => byDay.keys.firstWhere((day) => byDay[day] == score);
  List<int> get bestDays {
    final vals = means;
    final high = vals.whereType<double>().reduce((a, b) => a > b ? a : b);
    return [
      for (int i = 0; i < 7; i++)
        if (vals[i] == high) i,
    ];
  }

  String get span =>
      '${month.year}年${month.month}月${byDay.keys.first}日${byDay.length == 1 ? "" : "〜${byDay.keys.last}日"}';
  String get comparisonTitle =>
      month.year >= 1955 && month.year <= 2027 ? '土日祝' : '土日';
  String get commentOnDay {
    if (byDay.length == 1) return '${byDay.keys.first}日は$high点';
    if (low == high) return '記録した日はすべて$high点';
    return '一番高いのは${dayOf(high)}日の$high点';
  }

  String get commentOnWeek {
    if (byDay.isEmpty) return 'まだ記録がありません';
    if (byDay.length == 1) return '曜日の比較は次の記録から';
    if (weekdays.where((values) => values.isNotEmpty).length == 1) {
      return '記録があるのは${names[bestDays.single]}曜日だけ';
    }
    final top = bestDays;
    final value = pointLabel(means[top.first]!);
    if (top.length > 1) {
      final days = top.map((i) => names[i]).join();
      return '$daysは平均$value点で同率';
    }
    return '${month.month}月の${names[top.first]}曜日は平均$value点';
  }

  String get conclusion {
    final diff = difference;
    if (diff == null) {
      return holidays.isEmpty ? '今回は平日の記録だけ' : '今回は$comparisonTitleの記録だけ';
    }
    if (diff == 0) return '平日と$comparisonTitleの平均は同じ';
    return '$comparisonTitleは平日より平均${pointLabel(diff.abs())}点${diff > 0 ? "高め" : "低め"}';
  }

  String speech(int page, String id) {
    final voice = _voices[id] ?? _voices['leon']!;
    final count = byDay.length;
    if (count == 0 && id == 'miria') {
      return '${month.month}月はまだ記録がありません\n記録したら一緒に見ましょうね';
    }
    if (count == 0) return '${month.month}月はまだ記録がないようです\n${voice.finish}';
    final single = count == 1;
    return switch (page) {
      1 when id == 'himari' =>
        '${voice.intro}\n${month.month}月の$count日分を一緒に見ましょう',
      1 when id == 'jiiyamaru' =>
        '${voice.intro}\n${month.month}月の$count日分を見てまいりましょう',
      1 => '${month.month}月は$count日分の記録\n${voice.intro}',
      3 when single => '$commentOnDay\n${voice.question}',
      3 => '平均は$average点${voice.ending}\n$commentOnDay',
      5 when single => 'まだ1日分の記録です\n曜日の比較は次の記録から',
      5 => '$commentOnWeek\n${voice.question}',
      _ => '$conclusion\n${voice.finish}',
    };
  }
}

// Keep numeric lines short enough for the same two-line speech panel as Home.
const _voices =
    <String, ({String intro, String ending, String question, String finish})>{
      ...additionalAnalysis,
      'leon': (
        intro: '一緒に点数を見てみよう',
        ending: 'だよ',
        question: 'どんな一日だったかな',
        finish: 'また一緒に振り返ろうね',
      ),
      'miria': (
        intro: '一緒に振り返りましょう',
        ending: 'でした',
        question: '心に残ったことはありますか？',
        finish: 'また一緒に振り返りましょうね',
      ),
      'himari': (
        intro: '先輩！',
        ending: 'です！',
        question: '何があったんですか？',
        finish: 'また一緒に振り返りましょう',
      ),
      'chiyobaa': (
        intro: '一緒に振り返ろうかね',
        ending: 'だねえ',
        question: '何か思い出したかい？',
        finish: 'また一緒に見ようかね',
      ),
      'genjii': (
        intro: 'どれどれ見てみようかのう',
        ending: 'じゃな',
        question: 'どんな日じゃったかな',
        finish: '記録が残るとうれしいのう',
      ),
      'aoi': (
        intro: 'ご一緒に確認しましょう',
        ending: 'です',
        question: '心に残った日はありますか',
        finish: '振り返りはここまでです',
      ),
      'tsubaki': (
        intro: '心静かに振り返りましょう',
        ending: 'でした',
        question: '思い浮かぶ景色はありますか',
        finish: 'また一緒に見ましょうね',
      ),
      'yui': (
        intro: '一緒に見てみようか',
        ending: 'ね',
        question: 'どんな気持ちだったかしら',
        finish: '自分のペースで続けようね',
      ),
      'jiiyamaru': (
        intro: '殿！',
        ending: 'でございますぞ',
        question: '何か覚えておられますか',
        finish: 'またお供いたしますぞ',
      ),
      'pochi': (
        intro: '一緒に見るワン！',
        ending: 'だワン',
        question: 'どんな日だったワン？',
        finish: 'また遊びに来てワン！',
      ),
      'nyao': (
        intro: '一緒に見るニャ',
        ending: 'だニャ',
        question: 'どんな日だったニャ？',
        finish: 'また会おうニャ',
      ),
      'pandamaru': (
        intro: 'のんびり見てみるパン',
        ending: 'だパン',
        question: '何があったパン？',
        finish: 'また一緒に見るパン',
      ),
      'pontarou': (
        intro: '点数の推移を表示します',
        ending: 'です',
        question: '曜日の違いに気づきましたか',
        finish: '分析は以上です',
      ),
      'takeru': (
        intro: 'ほな一緒に見てみよか',
        ending: 'やで',
        question: 'どんな日やったん？',
        finish: 'また一緒に見よな',
      ),
      'emi': (
        intro: 'さっそく見てみよか！',
        ending: 'やね',
        question: 'なんか覚えてる？',
        finish: 'また一緒に振り返ろな！',
      ),
      'lulu': (
        intro: 'キミの記録を観測するよ',
        ending: 'だよ',
        question: 'どんな発見があったかな？',
        finish: 'キミの記録をまた見たいな',
      ),
      'serina': (
        intro: 'ご一緒に見てみましょう',
        ending: 'ですわ',
        question: '思い当たることはありますの？',
        finish: 'またお会いしましょうね',
      ),
      'kaito': (
        intro: 'どんな変化があったか見よう',
        ending: 'だね',
        question: '何か覚えていることはある？',
        finish: 'また一緒に見ようね',
      ),
      'haru': (
        intro: 'ゆっくり振り返ってみよう',
        ending: 'だったよ',
        question: 'どんな一日だったかな',
        finish: 'また一緒に見ようね',
      ),
      'sakura': (
        intro: 'ゆっくり見てみようねぇ',
        ending: 'だねぇ',
        question: 'どんな日だったかなぁ',
        finish: 'また会おうねぇ',
      ),
    };
