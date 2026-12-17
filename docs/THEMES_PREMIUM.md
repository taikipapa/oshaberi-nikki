# カラーテーマとプレミアム案内

本人指定のドット絵工房（PixelArtEditor-next、参照SHA `2ddca2b5975d19811063334b49474494f4591db8`）から、テーマ全29件のID・名称・4基準色・明暗・無料4/プレミアム25の区分を採用しました。日記の既存ユーザーは未設定時の「これまでの配色」を維持し、計30の候補からプレビューできます。[照合用カタログ](../flutter_app/test/fixtures/theme_reference.json)、[配色導出](../flutter_app/lib/ui/theme_catalog.dart)。

ミントは参照元のseed `#28776E` と背景 `#F5F4EF` の特例を維持。実スウォッチは `#F5F4EF/#EFF5F2/#006A61/#9EF2E5`。ほかのテーマは参照元と同じsemantic role・暗色選択面・可読な補助色を導出し、日記の既存52px主ボタン・文字高・丸み・入力操作は保持しています。吹き出し、カレンダー、キャラカード、入力、設定、ダイアログは共通Themeと役割色を使用。キャラ画像・広告画像の色は変えません。

## 設定と利用範囲

設定に「プレミアムプラン」と「カラーテーマ」を追加。アイコンは参照元と同じ `Icons.workspace_premium`・金色 `#D4AF37`・標準24px、テーマ入口は `Icons.color_lens_outlined`。既存material_ui 1.11.1を使用し、新しい依存・課金SDKは追加しません。出典・原文は [ライセンス](LICENSES.md) とアプリの設定から確認できます。

無料のミント・ブルー・ピンク・ダーク、および従来配色は決定後に保存します。プレミアム25色は画面内プレビューのみで、「料金・購入の提供は準備中です」と表示。価格・無料体験・商品ID・他アプリの権利や特典を流用せず、架空の購入完了・解放操作はありません。テーマの購入提供や全色無料化を実施したものではありません。

プレビューは一時的なローカルTheme、取消しでは保存しません。決定後は既存のatomic updateSettingsで `uiTheme:{version:1,kind:...}` を保存し、MaterialAppのThemeだけを更新します。Navigator/編集中のcontroller/本文を作り直しません。設定の未知フィールド、uiTheme内の未知項目、旧原本、日記、書きかけ、キャラ選択/解放を保持。未知kind/versionはrawを消さず従来配色で表示し、プレミアム希望値が存在しても権利を推定して適用しません。保存失敗では従来の保存値と画面配色を維持します。

## 確認

[関連74件](qa/themes-premium-20261217/tests-final.log)合格、[analyze](qa/themes-premium-20261217/analyze.log)問題なし。29件の名称/色/区分/明暗、ミント特例、本文・カード・主ボタンのコントラスト、プレビュー取消し/決定/保存失敗、25色の保存不可、実atomic storeの再起動読戻しと旧raw/日記/draft/未知設定保持、編集中route/入力の維持を確認しました。ホーム100条件と広告/nav分離、4無料テーマの小型・拡大文字も回帰しています。

[テーマ選択画面](qa/themes-premium-20261217/theme-chooser.png) / [ダークのホーム](qa/themes-premium-20261217/dark-home.png)。実装したFlutterウィジェットを所有メモリfixtureで描画した見本です。Simulator/本人実機や公開配布binaryでの操作確認とは区別します。購入・実広告配信の検証はしていません。

## 保存と整理

正式repoを使用し、新Project/SDK/Simulator/serverは作成していません。SDK/出力は既存guardに宣言して直列実行し、確認後にSDKを解放。所有テスト一時領域だけ整理し、通常cache、ユーザーデータ、採用画像・原画・過去試作、停止中v1差分6件を保持します。採番・Archive・署名・TestFlight/Store配布は行っていません。

同時の記録依頼として [Android AdMob Play連携](ADMOB_PRODUCTION.md) の②の完了結果を追記。既存App ID/3unitを保持したセットアップ完了・Google審査待ちであり、配信制限解除や製品広告コード変更とは区別しています。コンソール画面をpublic repoへ転載していません。

## 2026-12-18 本人追加承認
現行は [LOCAL_PREVIEW_20261218](LOCAL_PREVIEW_20261218.md)。初回1か月無料／以後月額300円の案内、購入・復元は準備中。明示の試用構成だけpremium testのON/OFFを永続化し、ONでは既存25premium配色を保存して試せる。OFFは元のfree／従来／未知themeを保って復帰する。通常Store ReleaseにSwitchを出さず、実購読／永久解放を偽装しない。上の常時preview-onlyという説明は追加前の履歴として保持する。
