# 立ち絵10体の表示サイズ調整

2026-12-20 ／ oshaberi-portrait-size-20261220

カイト・ハル・ミリアを基準に指定された倍率を、ホーム、保存結果・閲覧、一覧、詳細の通常絵と4表情、月別分析で共通の CharacterPortrait に適用した。PNG原画と収録WebPには変更なし。

| ID | 倍率 | ID | 倍率 |
|---|---:|---|---:|
| musashi | 1.165 | ren | 1.16 |
| gou | 1.125 | ryu | 1.145 |
| okanemochi | 1.21 | eve | 1.20 |
| crow | 1.20 | marine | 1.075 |
| noah | 1.065 | alice | 1.01 |

外枠の中央に収まる最大の3対4の領域を取り、その下辺中央を固定して等比拡大する。上と左右のはみ出しをこの領域でクリップする。縦長のカードでも下側の余白を維持し、残り日数のラベルは従来の位置に重ねる。対象の画像はデコード時の高さを4の倍数に切り上げ、幅の丸めによるずれを抑える。

## Flutterでの検証

- 横長240×160、縦長90×240、原画と同比率の90×120の論理ピクセルで、外枠、クリップ領域、拡大後の下辺中央と幅・高さを照合。
- 全52体×5表情を明暗2背景で描画。10体は指定倍率と下中央の基準、42体は拡大なしを照合。収録260点の容量とSHA-256をマニフェストに照合。
- 一覧の先頭に広告解放中の sakura と okanemochi をそれぞれ置き、同一条件でカード、画像枠、「あと7日」、選択ボタンの各矩形を比較。
- Widgetテストによる検証。実機・Simulatorでの目視確認、画像の新規生成、配布用ビルド、送信は行っていない。

実行場所は flutter_app。

- [静的解析](analyze.log) 指摘なし。 `flutter analyze --no-pub`
- [画像テスト](focused.log) 4件成功。 `flutter test --no-pub --concurrency=1 -r expanded test/portrait_assets_test.dart`
- [全体テスト](tests.log) 322件成功。 `flutter test --no-pub --concurrency=1 -r expanded`
