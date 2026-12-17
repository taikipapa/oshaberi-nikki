# 同一ホーム内の日記入力と横スライダー

仕事キー: `oshaberi-inline-diary-slider-20261217`。本人採用: 固定メイン turn `01a28425-ce3e-7323-a8de-6a04fa00c104`。

ホームのタイトル帯と入力中の日付表示を撤去し、日記の対象日は編集sessionのデータとして固定する。Home→点数→本文→確認→保存は一つのshellのホーム内で切り替える。キャラはcontain、コメント枠は130 logical pixels、下段は全phase共通の最大操作高を確保する。標準390×844（上24/下34）の計算ではportrait313、下段152。小型や文字拡大では同じviewport内の全phaseで共通のportrait寸法を使う。

点数は0〜100、整数1刻みの横Slider。±は1点ずつ、0/100で該当操作を無効にする。新規の50は表示候補であり、初回表示だけではdraftへ点数を書かない。Slider/±による選択または「この点数で次へ」で採用する。既存/復元の0と日本語旧形式を解釈し、旧scoreInputMethod生値を消さない。点数音声と数字keyboardは使わない。

本文・コメント・日記詳細・ライセンスは元の全文を保持し、TextPainterで実幅/実高/文字倍率を測って書記素単位で明示ページに分ける。各ページを連結すると改行・空白・絵文字を含めて元の全文と一致する。スクロール/スワイプ/ellipsisで省略しない。20キャラ、30配色、複数draft、設定項目は固定枠の前/次。カレンダーは月移動、日付選択、未来日禁止を保ち、狭い高さでは週のページ送り、日記一覧は表示切替で扱う。

下部メニューと広告は外側shellに一つだけ配置する。詳細/テーマ等も内側Navigatorで開き、外側のfooterを維持する。nav→非操作区切り25→予約banner50→OS SafeArea。広告が未load/failでも領域を保持し、本文や次へボタンが広告に重ならない。25はこのアプリのデザイン値でGoogle公式の数値要件ではない。

公式配置資料（2026-12-17再確認）:
- [Google推奨実装](https://support.google.com/admob/answer/6275335?hl=en): 操作部との分離、非操作境界、固定広告領域。
- [Googleが避ける実装](https://support.google.com/admob/answer/6275345?hl=en): 操作部への近接、内容との重なり、広告を内容と操作の間に挟む配置。

本文manualのpopup/keyboard/文章欄scroll/広告非表示の方式は本人相談中。暫定の全文controller保護経路を全画面無scrollの達成として数えない。確定した範囲だけ追記する。

検証画像はFlutter widget-testによる390×844・DPR2の描画。実機/Simulator画面や、native音声認識/広告配信の実機保証ではない。採番/Archive/署名/TestFlight等の配布、本人端末操作は実施しない。

検証結果（独立範囲）: 全体89件PASS、最終変更13件PASS、20キャラ/30配色到達と描画5件PASS、analyze clean。標準portrait `[24,32,342,313]`、comment `[24,355,342,130]`。小型320×568/1.3倍portrait `[16,28,288,53]`、comment `[16,86,288,130]`。0/1/40draftの各条件とHome→score→content→confirmの最大Rect差0。本文音声のpartial/final停止・タブ切替・遅延結果拒否・draft失敗時の離脱防止・保存再試行/旧ID/日時/未知field・0復元を確認。実機/ネイティブ音声は未検証。原文ライセンスの一般ページ分割は検証したが、端末ごとの全ライセンス最終表示を実機確認したものではない。

一時Project/worktree/Simulator/serverは作成なし。自分のSDK guard正常終了・lease解放、所有TMPは空を確認して削除。QA画像/ログと既存素材・未統合v1六ファイルは保全。本文manual方式の確定後に、その差分だけ必要検証を行う。
