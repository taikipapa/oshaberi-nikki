# 「日記は書かない」の塗りつぶし（2026-12-22）

[採用見本](../picker-premium-backup-20261221/choice-alternative.png) ／ [実装後](choice.png) ／ [小画面・文字拡大](choice-small.png)

iOS・Android 共通の DiaryEditor で下段だけをテーマ色に変更。ホームの今日、カレンダーの今日・過去、編集で共通。音声入力と手入力は透明背景と枠線を維持した。保存処理は変更していない。

| 条件 | 画像 | 393×852での下段の上端〜下端 |
|---|---|---|
| 無料・広告領域あり | [青](free-blue.png)・[ダーク](free-dark.png) | 583〜655 |
| プレミアム | [青](premium-blue.png)・[黒と金](premium-blackGold.png) | 658〜730 |

無料5配色とプレミアム30配色で全ボタンの座標を変更前（8ec3a41）と比較し35条件すべて一致。下段は幅345・高さ72。背景に合わせ文字を白か黒に切り替え、最低コントラスト比は4.598対1、クラシックは10.361対1。[測定記録](measurements.log)

青の両プランで保存中は選択肢が消え、同じ位置を再タップしても本文なしの保存が1回だけになることを確認した。Flutter のウィジェットテストで撮影。実機・実広告の確認、配布は行っていない。

flutter_app で flutter analyze --no-pub は指摘なし、flutter test --no-pub -j 2 は528件合格。画像は PICKER_PREVIEW に出力先の絶対パスを指定して flutter test --no-pub test/next_ui_test.dart で再生成できる。
