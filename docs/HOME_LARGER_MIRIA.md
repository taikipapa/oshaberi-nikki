# ホーム・キャラ拡大と下部固定

最新の大きな開始ボタンとホーム→入力の固定配置は [ホーム・入力の共有配置](HOME_EDITOR_FIXED_LAYOUT.md) を参照。以下は前段階の採用記録です。

本人の追加指示により、ホーム画像の230px上限を撤廃し、本文の残り高さを画像へ配分しました。セリフ・日記を書く・カレンダーを見るを本文の下端へ寄せ、2操作の間隔を標準12px/compact8pxにしています。ホームのAppBarだけを標準40px高にしてタイトルを上へ寄せ、文字拡大時はタイトルの自然な文字高まで広げます。他タブ/入力/詳細のAppBarは変更しません。

下部ナビ→非操作separator25px→予約バナー50px→OS SafeAreaは既存のまま固定。本文内のスクロール、旧日付見出し、画像の顔だけ切取り、縦横の引き伸ばし、画面全体の縮小はありません。画像はBoxFit.containで全体を保ち、実際の高さ×devicePixelRatioでデコードします。元PNG/採用5画像・選択設定・日記/draft・29テーマ/プレミアム案内は保持しました。

## スマホ用の見本

| 条件 | キャラの表示高 | PNG |
|---|---:|---|
| 390×844・文字1倍・書きかけ0件 | 313px（前回230pxから約36.1%増） | [780×1688](qa/home-larger-miria-20261217/miria-home.png) |
| 320×568・文字1.3倍・書きかけ40件 | 71px | [640×1136](qa/home-larger-miria-20261217/miria-home-small-enlarged.png) |

いずれも同じlogical寸法のFlutter実装をdevicePixelRatio2・出力2倍で描画した所有fixtureの見本。標準のデコード画像は470×626pxで、見本用拡大に足りる解像度を確保しています。キャラの描画完了を待ち、RawImageの実画像が存在することを確認後に撮影しました。画像ロード前の撮影は採用していません。CSSモックではありませんが、Simulator/本人実機の画面撮影とは区別します。

標準の画像キャンバスは約234.8×313px、alphaが見える高さは約310.6px。下端は元絵の既存トリミングをそのまま保ち、表示側で追加切取りしていません。[標準実測](qa/home-larger-miria-20261217/miria-home-metrics.json) / [小型実測](qa/home-larger-miria-20261217/miria-home-small-enlarged-metrics.json)。セリフが長い/文字が大きい/画面が小さい場合は、文字と操作領域を保って画像を縮めます。100条件の最小画像高は47pxで、任意の倍率や全画面寸法を保証したものではありません。

## 検証と整理

[関連26件](qa/home-larger-miria-20261217/tests-initial.log)合格、最終の[表示完了付きキャプチャ試験](qa/home-larger-miria-20261217/capture.log)も合格。[analyze](qa/home-larger-miria-20261217/analyze.log)は問題なし。20キャラ×5画面/文字倍率×書きかけ40件の100条件で、非スクロール・全操作到達・下部寄せ・2ボタン間隔・contain・タイトルSafeArea・nav/広告分離を確認しました。[実測一覧](qa/home-larger-miria-20261217/layout-metrics.json)。設定変更とテーマ保存/取消・編集中入力保持、draft全日付への到達、広告load/fail・入力routeへの遷移も回帰しています。

正式repoと既存SDKを正規guardで使用し、新Project/SDK/Simulator/server・新規作画はありません。テスト専用tmpを整理してSDKを解放。通常cache・原画/採用PNG・過去試作・v1停止差分6件・正式成果物は保持しました。採番・Archive・署名・TestFlight/Store配布、本人端末や実広告操作は行っていません。
