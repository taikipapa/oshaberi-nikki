# ミリア・背景なし待機試作 v2

[8秒の透過WebP](miria-idle-v2.webp) / [操作できる画像入りHTML](preview.html) / [最終ブラウザ画面](qa/final-preview.png)

本人が合意した「ミリア1体の透過・呼吸・まばたき・小さな頭の動き・髪の揺れ」の試作です。通常/喜/怒/哀/楽、再生/停止、静止基準、呼吸/頭/髪/瞬きのON/OFF、強さ0〜180%を切り替えられます。感情ごとの新しい身振りや他キャラへの展開は未実装です。

## 部位と合成

内蔵image_genの参照編集1回で、体/首、顔と頭飾り、前髪、後ろ髪、左右の長い髪の6部位を透過アトラスにしました。元の茶髪メイド・鼻/頬・青いブローチと温かい画風を参照し、隠れていた首や肩を補っています。目・眉・口はv1アトラスをbyte一致で再利用。新しいコード絵の顔/髪には置き換えていません。[生成指示と由来](prompts.json)、[配置/重ね順/回転中心](manifest.json)、[描画エンジン](engine.js)に保存しました。

部位の上下/左右の位置を合わせ、体の首上端の切断面は頭の重なり内へ隠しています。頭の下端も襟の下へ収め、±最大の頭傾きで二重首/大きな隙間がないことを記録画像で確認しました。最初の帯状描画で出た細い線は、同じテクスチャを共有する連続した三角形メッシュへ変更して解消しています。体は腰側を固定して肩/胸元を小さく変形、頭と頭飾りは首元中心、髪は根元側の重みを0として毛先ほど揺れ、位相を遅らせます。キャラ全体の一枚絵を回す方式ではありません。

## 見本と容量

- PNG素材2点：計3,808,733 bytes（部位1,326,376＋顔2,482,357）。描画用パーツ画像です。アプリ全体/インストール容量の実測とは別です。
- WebP：540×720、96コマ、12fps、8秒ループ、9,337,164 bytes。ブラウザの同じWebGL描画からRGBAで記録し、色品質86/alpha品質95で圧縮しています。96コマすべてに透明画素と半透明画素があります。白背景の色抜きではなく、衣装/肌/白目のalphaを保持しています。閲覧アプリの地色と画像alphaは別です。
- HTMLは画像とエンジン内包で、ローカルに保存して通常のブラウザで開けます。描画にはWebGLを使用します。最終HTMLから記録用操作は隠しています。

[確認結果/ファイルSHA](validation.json)、[全コマalpha](qa/alpha-validation.json)、[既存v1と保全差分のSHA](preservation.json)を参照。Chromeで静止合成、5表情、個別動作、強さ100/180、再生停止を操作しました。実iPhone/Flutterアプリへの組込みは未検証です。スマホ見本にはlocalhostでなく、確定SHAのGitHub raw HTTPS画像URLを使用します。

## 再生成・記録と閲覧用処理

`python3 build-preview.py` は [テンプレート](preview.template.html)、エンジン、manifest、既存PNGを内包して同じHTMLを再現します。画像の作画/補修はしません。必要な再記録はこのv2出力を既存guardへ宣言した上で `python3 build-preview.py --recording` と `python3 serve-preview.py --allow-capture` を使い、ブラウザの「8秒の見本を書き出す」から固定のqa/capture-framesへ保存、`python3 encode-idle.py` でWebP化します。最終表示に戻す場合は記録なしで再buildします。

現在はread-onlyの閲覧serverを127.0.0.1:53781で保持。owner、PID54890、terminal6759、開始時刻、保持理由と終了条件は [runtime.json](runtime.json)。本人が個別動作を比較するために必要な1件だけで、daemon/LaunchAgentはありません。不要になったらPID/開始時刻/所有を照合し、そのterminalでCtrl-Cを送り通常終了します。

v1の完成commit/GIF URL、元素材、停止時のv1未commit差分6件はそのまま保護しています。製品コード、保存/音声/広告、version/build、Archive/TestFlight/Storeには変更なし。新Project/checkout/SDK/Simulatorや別Astraチャットは作っていません。記録用serverと再生成可能な96コマの中間PNGは通常整理し、主要ポーズ/必要な記録と生成原本は保存しました。[整理記録](qa/cleanup.json)。
