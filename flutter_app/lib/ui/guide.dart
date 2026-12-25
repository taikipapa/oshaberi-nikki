import 'settings_divider.dart';

import 'package:material_ui/material_ui.dart';

import 'fixed_pages.dart';
import 'theme.dart';
import 'theme_catalog.dart' show uiContrast, uiForeground;

class GuidePage extends StatelessWidget {
  const GuidePage({super.key}) : _faq = false;
  const GuidePage.faq({super.key}) : _faq = true;
  final bool _faq;

  static const _connection = [
    (Icons.wifi_rounded, '無料プランの利用には？', 'インターネット接続が必要です'),
    (Icons.cloud_off_outlined, 'オフラインでも使える？', 'プレミアムは無料体験中も最大3日間'),
    (Icons.schedule, 'いつまで使える？', '最後のオンライン加入確認から最大72時間\n購読期限までに限ります'),
  ];

  static List<(IconData, String, String)> _questions(
    TargetPlatform platform,
  ) => [
    (Icons.phone_iphone, '日記はどこに保存される？', 'この端末のアプリ内に保存されます'),
    (Icons.delete_outline, 'アプリを削除すると？', '日記と設定も消えます'),
    (Icons.event_note_outlined, '同じ日に何件書ける？', '1日1件であとから編集できます'),
    (Icons.history, '過去の日記も書ける？', 'カレンダーで書きたい日をタップ'),
    (Icons.edit_outlined, '編集ボタンはどこ？', 'カレンダーから開くと鉛筆が出ます'),
    (
      Icons.mic,
      '音声入力ができないときは？',
      platform == TargetPlatform.iOS ? '設定でマイクと音声認識の許可を確認' : '端末の設定でマイクの許可を確認',
    ),
    (Icons.hourglass_bottom, '広告でのキャラ解放は何日間？', '解放日を含む7日間です\n8日目の午前0時に終了します'),
    (Icons.history, '入力途中で画面を離れると？', '保存前の内容は残りません'),
    (Icons.replay, '音声をやり直すには？', '「やり直す」を押すと\n直前の音声入力を取り消せます'),
    ..._connection,
  ];

  static const _tips = [
    (Icons.edit_note_rounded, '日記を書く', '点数を決めて「この点数で次へ」'),
    (Icons.bedtime_outlined, '昨日の日記', '朝9時までは昨日の分を開きます\n書いていない時は15時まで書けます'),
    (Icons.mic_none, '本文を残す', '音声は「保存」 手入力は「OK」'),
    (Icons.tune, '点数だけ残す', '「日記は書かない」をタップ'),
    (Icons.calendar_month_rounded, 'カレンダー', '左右にスワイプして月を切り替え'),
    (Icons.insights_rounded, '月別分析（プレミアム）', 'カレンダー右上から点数を振り返る'),
    (Icons.edit_outlined, '日記を編集・削除', '日付をタップして鉛筆で編集\nゴミ箱で削除'),
    (Icons.face_rounded, 'キャラクター', '好きなキャラの「選ぶ」をタップ'),
    (Icons.portrait, '表情を見る', 'カードを長押しすると\n5種類の表情を確認できます'),
    (Icons.sort, 'ジャンルの並び替え', '右上で先頭のジャンルを変更'),
    (Icons.today, 'キャラの順番', '選択中が先頭\nジャンル内は使用日数順'),
    (Icons.color_lens_outlined, 'カラーテーマ', '設定で好きな色を選んで「決定」'),
    (Icons.mic, '音声入力の時間', '無料は合計1分\nプレミアムは合計5分'),
    (Icons.mic, '音声入力の再開', '端末により早く止まることがあります\n残り時間があればマイクで再開'),
    (
      Icons.record_voice_over_outlined,
      '言葉の登録（プレミアム）',
      'ひらがなやカタカナで出たとき\n登録した言葉に変わります',
    ),
    ..._connection,
  ];

  @override
  Widget build(BuildContext context) {
    final items = _faq ? _questions(Theme.of(context).platform) : _tips;
    final colours = DiaryTheme.colours(context);
    final ink = Theme.of(context).colorScheme.primary;
    return Scaffold(
      appBar: AppBar(
        bottom: const SettingsDivider(),
        title: Text(_faq ? 'よくある質問' : '使い方'),
      ),
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: LayoutBuilder(
                builder: (context, size) {
                  final width =
                      (size.maxWidth - 56) /
                      MediaQuery.textScalerOf(context).scale(1);
                  return FixedItemPages(
                    topAligned: true,
                    count: items.length,
                    itemHeight: width >= 260
                        ? 74
                        : width >= 160
                        ? 110
                        : 156,
                    itemBuilder: (context, index) {
                      final (icon, title, tip) = items[index];
                      return MergeSemantics(
                        child: Row(
                          key: ValueKey(
                            _faq ? 'faq-tip-$index' : 'guide-tip-$index',
                          ),
                          children: [
                            CircleAvatar(
                              radius: 21,
                              backgroundColor: colours.selected,
                              foregroundColor:
                                  uiContrast(ink, colours.selected) >= 3
                                  ? ink
                                  : uiForeground(colours.selected),
                              child: Icon(icon, size: 25),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    style: const TextStyle(
                                      fontSize: 17,
                                      fontWeight: FontWeight.bold,
                                      height: 1.25,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    tip,
                                    style: const TextStyle(
                                      fontSize: 14,
                                      height: 1.4,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
