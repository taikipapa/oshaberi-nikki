import 'japan_holidays.dart';
import 'models.dart';

String pointLabel(num value) =>
    value.toStringAsFixed(1).replaceFirst(RegExp(r'\.0$'), '');
double? averagePoints(Iterable<int> values) =>
    values.isEmpty ? null : values.reduce((a, b) => a + b) / values.length;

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
  String get daySummary {
    if (byDay.length == 1) return '${byDay.keys.first}日の記録  $high点';
    if (low == high) return '${byDay.length}日とも $high点';
    return '最高 $high点（${dayOf(high)}日）   最低 $low点（${dayOf(low)}日）';
  }

  String get weekSummary {
    final counts = weekdays.map((v) => v.length).toList();
    return '記録日数　${[for (int i = 0; i < 7; i++) "${names[i]}${counts[i]}"].join("  ")}';
  }

  String get comparisonSummary =>
      '平日  ${workdays.length}日分      $comparisonTitle  ${holidays.length}日分';
  String get comparisonTitle =>
      month.year >= 1955 && month.year <= 2027 ? '土日祝' : '土日';
  String get commentOnDay {
    if (byDay.length == 1) return '${byDay.keys.first}日は$high点';
    if (low == high) return '${byDay.length}日とも$high点';
    return '一番高いのは${dayOf(high)}日の$high点';
  }

  String get commentOnWeek {
    final top = bestDays;
    if (top.length > 1) return '同じ平均の曜日が${top.length}つ';
    final i = top.first;
    final group = weekdays[i];
    if (group.length >= 2 && group.every((v) => v >= 90)) {
      return '${names[i]}曜日は${group.length}日とも90点以上';
    }
    if (group.length == 1) return '${names[i]}曜日の記録は${group.first}点';
    return '${names[i]}曜日の平均は${pointLabel(means[i]!)}点';
  }

  String get conclusion {
    final diff = difference;
    if (diff == null) {
      return holidays.isEmpty ? '今回は平日の記録だけ' : '今回は$comparisonTitleの記録だけ';
    }
    if (diff.abs() < .05) return '平日と$comparisonTitleの平均は同じ';
    return '$comparisonTitleは平日より平均${pointLabel(diff.abs())}点${diff > 0 ? "高め" : "低め"}';
  }

  String speech(int page, String id) {
    final voice = _voices[id] ?? _voices['leon']!;
    final count = byDay.length;
    if (count == 0) return '${month.month}月はまだ記録がないよ\n点数をつけたらまた見に来てね';
    final single = count == 1;
    return switch (page) {
      1 => '${month.month}月は$count日分の記録\n${voice.intro}',
      3 => '平均は$average点${voice.ending}\n$commentOnDay',
      5 => '$commentOnWeek\n${voice.question}',
      _ => '$conclusion\n${single ? "まずは1日分の振り返りだね" : voice.finish}',
    };
  }
}

// Keep numeric lines short enough for the same two-line speech panel as Home.
const _voices =
    <String, ({String intro, String ending, String question, String finish})>{
      'leon': (
        intro: '一緒に点数を見てみよう',
        ending: 'だよ',
        question: 'どんな一日だったかな',
        finish: 'また一緒に振り返ろうね',
      ),
      'miria': (
        intro: '一緒に点数の変化を見てみよう',
        ending: 'だったよ',
        question: 'どんなことがあったのかな',
        finish: '今月もたくさん書けたね',
      ),
      'himari': (
        intro: '先輩！一緒に見ましょう',
        ending: 'です！',
        question: '何があったんですか？',
        finish: 'また聞かせてくださいね',
      ),
      'chiyobaa': (
        intro: '一緒に振り返ろうかね',
        ending: 'だねえ',
        question: '何か思い出したかい？',
        finish: 'よく書いたねえ',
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
        finish: 'またお話ししましょうね',
      ),
      'yui': (
        intro: '一緒に見てみようか',
        ending: 'だね',
        question: 'どんな気持ちだったかな',
        finish: '自分のペースで続けようね',
      ),
      'jiiyamaru': (
        intro: '殿！記録を見てまいりましょう',
        ending: 'でござる',
        question: '何か覚えておられますか',
        finish: 'お見事でござる',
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
        finish: 'またお話ししようニャ',
      ),
      'pandamaru': (
        intro: 'のんびり見てみるパン',
        ending: 'だパン',
        question: '何があったパン？',
        finish: '今日もおつかれだパン',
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
        finish: 'また聞かせてな！',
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
        finish: '今日もおつかれさま',
      ),
      'sakura': (
        intro: 'ほなゆっくり見てみよなぁ',
        ending: 'やねぇ',
        question: 'どんな日やったかなぁ',
        finish: 'またお話ししよなぁ',
      ),
    };
