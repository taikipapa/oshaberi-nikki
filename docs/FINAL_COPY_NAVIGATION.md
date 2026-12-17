# 指定文言と下部ナビゲーションの確定修正

仕事キー `oshaberi-final-copy-navigation-20261217`。製品基準 `2bd0b2682f52b1bccf1c2a7e3805cca336082829`。正式feature/唯一writer①。途中で規約だけを修復した `d290348a77ec84ff02ec2f994ebeb1a131233b36` を親として通常保存する。

ミリアの指定候補2つだけを次の表示へ変更した。他の候補/キャラ、legacy hana、保存済み過去日記本文/コメントは書き換えていない。

```
今日一日を点数にするとしたら
何点でしょう

今日の気持ちを
少し整理してまいりましょう
```

改行は文字列中のLF。句読点/疑問符は付けない。公開するscore/result PNGはtest内だけでこの本物の変更候補へ固定し、ランダムに別文を引いた画面を修正証拠にしない。朝時間の再現にも同じ修正候補をfixtureに用いるが、productionのaskYesterdayScoreを変更したものではない。

左上の戻るはDiaryColours.mutedにし、48×48 hit/tooltip/keyboard focusを維持。結果の帰還案内と専用Home、左右の予約幅を撤去した。点数は全幅中央、本文フレームと3秒idle帰還は維持する。

結果で下部Homeを押すと、自動timerと同じ保存後returnHome入口を1回使い、既存の日次広告処理後に実Homeへ戻る。帰還中/保存中の連打は二重処理を起こさない。編集中のHomeはvoice stop/遅延final整理→draft保存成功を先に行い、編集sessionを閉じて実Homeへ戻る。draft失敗なら残して離脱しない。Homeの書きかけ入口から点数/本文を再開できる。他タブからのHomeとnested routeのpopも同じ扱い。広告の頻度/ID/未load・fail skip/show直前の前景/所有チェックは変更しない。

NavigationBarの80高/等分幅/選択tab semanticsを残し、各destinationだけ共通のInk/InkWellへ変更。選択面はアイコンとラベル全文を一つの角丸面で包む。NavigationBarTheme/DiaryColoursと意味色を使用し、キーボード/semantics tap/tooltip/48以上hitを維持する。Homeは家、キャラはfaceとface_3を24ずつ/間隔4で項目中央へ。ラベルを省略/clip/scroll/全体縮小しない。狭幅の折返し用に字間0/行高1、面の余白2を共通化した。bannerは別slotのままnav→非操作25→予約50→OS SafeArea。

カレンダーの未記入日選択は同一editorで選択targetDateを保持し、score/choice/resultを共通表示する。手入力popup/欄内scroll/広告hideと登録済み日記の閲覧再設計は次相談。既存経路の保護だけを行い前倒し実装しない。

見本は390×844/DPR2のFlutter widget-test描画で、実機/Simulatorではない。音声はmock final、広告は未loadの予約枠。TestFlight/採番/Archive/署名/配布/本人端末操作は実施しない。

検証結果: 今回必要な60件PASS、analyze clean。対象は今回の文言/全30テーマ×4項目の選択面とsemantics/キーボード操作/小型1.3倍/280幅1.8倍、score-choice-result固定Rect、結果Homeとtimer競合/広告日次上限、編集中Homeのdraft保存と再開、voice late final/保存失敗、nested theme routeからHome、未記入calendarの選択日保存。全suiteの無制限反復はせず必要範囲を実行した。標準portrait313/comment130、小型320×568/1.3倍portrait53/comment130、0/1/40draftと各phaseの最大Rect差0。指定2文以外の全JSONとv1保護6ファイルの不変を比較確認。

所有SDK guardは正常終了/解放、所有TMPは空を確認して削除。新Project/worktree/Simulator/serverは作成していない。3枚の正式PNG/検証ログと既存素材は保全。
