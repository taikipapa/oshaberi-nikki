# 本文方式選択と保存済み結果

仕事キー `oshaberi-diary-choice-result-20261217`。基準 `fb3a8b128b91574a7bf114ce822ab0691e62746e`。正式feature branch、writer①。

点数確定後は本文方式の選択へ進む。active20体それぞれに口調を合わせた `askDiaryContentChoice` を追加し、元のspeech/過去日記コメント/legacy hana集合を保持する。選択時に得点reactionや既存本文を表示しない。上段は同幅の音声入力/手入力（アイコン＋文字）、下段は全幅の日記は書かない。過去の入力設定で入口を強制せず、生の設定値は変更しない。score/choice/contentの戻るはSafeArea内左上48×48、header帯を増やさない。score数値/sliderを中央に揃える。

新規skipは本文を空のまま点数だけ保存する。現在/復元/保存済み本文が非空なら保持する。現在の欄が空の場合も復元draftまたは元entryの非空本文に戻し、skipを本文削除として扱わない。ID/createdAt/対象日/未知field/expectedUpdatedAt/別日draftを保護する。空本文時の結果表示「本文はありません」は表示用だけで保存内容へ混ぜない。

保存入口はskip/入力終了/失敗再試行に共通。最初のawait前にbusyを取得し、voice stopで遅延finalを整理→voiceField解除→draft epoch更新/queue排出→候補ID/日時/全文/コメント固定→storeの成功receipt→結果表示。confirmと保存ボタンは不要。失敗は結果へ入らず、候補と全文を残して再試行できる。方式切替でもvoiceFieldを解除し、古い認識が手入力を巻き戻さない。

成功結果は編集欄と戻るボタンを持たない。高>=80/中41..79/低0..40の既存閾値で固定reactionを選ぶ。ミリアはjoy/normal/concern、他は既存happy/normal/worry。anger/contentは点数だけで割り当てない。画像自体のcrop/trim/再生成はせず同じcanvasのcontain表示を維持する。canvasが同じことと絵中の顔/体のpixelが一致することは区別する。

結果下段は中央の大きな点数、小さな帰還案内と専用ホームへ、別フレームの本文ページ。結果が実際に表示されたframeから無操作3秒で同じホーム帰還入口を呼ぶ。本文ページの直接/アクセシビリティ操作、pointer、keyboard操作はreset。背景/別Tab/dispose/帰還開始でtimerをcancelし、generation/前景/表示/phase/帰還所有を確認する。保存中/失敗にtimerを作らない。広告待ち/表示中は二重帰還せず、広告を閉じてからhomeへ戻る。

広告は既存の保存後home帰還時・暦日1日最大1回を継承する。実表示callbackだけmark、未準備/表示失敗はskip。returnHomeに帰還所有のpredicateを渡し、load後/show直前にも前景とsession所有を確認する。新homeを先に表示して遅い広告を出す動作は作らない。頻度/ID/既存timeoutは変更しない。1日1回はアプリ既定でGoogleの共通数値ルールではない。単一footerとnav→非操作25→予約banner50→OS SafeAreaは維持する。

公式参照（2026-12-17確認）: [予期しない広告・背景表示を避ける](https://support.google.com/admob/answer/6201362?hl=en)、[自然な切替点と事前load](https://support.google.com/admob/answer/6201350?hl=en)、[bannerの操作分離と領域予約](https://support.google.com/admob/answer/6275335?hl=en)。

本文manual popup/OSkeyboard/欄内scroll/広告hideの詳細は本人未回答。現時点では以前の暫定経路を保護し、方式2ボタン採用を詳細への承認へ拡張しない。実機/Simulator/native音声/実広告は未検証。PNGは390×844/DPR2 widget-test、voiceはmock final、広告は未loadの予約slotである。配布/採番/Archive/署名/本人端末操作は実施しない。

検証: 全105件PASS、最終layout/render6件PASS、analyze clean。標準portrait `[24,32,342,313]` / comment `[24,355,342,130]`、小型320×568/1.3倍portrait `[16,28,288,53]` / comment `[16,86,288,130]`。0/1/40draftとHome→score→choice→resultのRect差0。本文なし保存、既存/復元本文保持、同候補失敗再試行、保存中の背景化、voice late final、無pointerのページ操作reset、2.9秒での背景/Tab中止、手動homeとtimer競合、広告load中の前景喪失/表示失敗/実表示日次mark/当日2回目をmockで確認。105件全体の後の最終layout6件はmanual連打を抑える入口phase変更と描画確認に対応。manual詳細の採用/実機保証を意味しない。

通常50/低0/高80の結果を同じframeで実視。表情はcanvas同寸、元絵の細かな輪郭差は残る。公開する見本は点数/方式選択/通常結果の3枚。低/高の所有中間描画はhash記録後に整理。全20体の旧phrase、legacy hana、採用5素材、未統合v1六ファイルを保全した。新規Project/worktree/Simulator/serverなし。所有SDK guard正常解放、TMP整理、formal QA保全。
