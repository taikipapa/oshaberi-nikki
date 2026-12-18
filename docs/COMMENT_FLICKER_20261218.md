# コメント切替時のちらつき

仕事キー `oshaberi-comment-flicker-20261218`。本人動画を受けた固定メインの修正依頼により①が対応する。基準ソースは `7a5ce4424e048f522ea1820bd8b0823df8e92df3`。追加TestFlight、採番、Archive、upload、本人端末操作は依頼範囲に含めない。既存15の内部提供確認は別の未確認事項のまま保持する。

## 原本で確認した動き

Video Understandingのフレームを再取得し、さらに元動画をAVAssetReaderで全258フレーム、1180×2556のBGRAとして順にデコードした。音声は解析していない。元動画と抽出フレームは本人資料としてローカルQAに保全し、GitHubへ転載しない。

2.2133秒と2.2300秒の2フレームで、本文方式選択の質問と保存後コメントの間に本文入力用の別の質問が表示される。2.2467秒に保存後コメントへ切り替わるため、余分な質問の表示は約33.3ms。コードでも `_save` が先に `saving` へ進み、そのphaseの吹き出しが `askContent` を選ぶ動きと一致する。

一方、最初にメインから示された1.333秒／1.667秒／3.333秒等の名前やnavの部分的文字欠けは、再取得した動画フレームと原本の連続デコードでは確認できなかった。0.9〜3.43秒の全フレームで名前とnavの文字画素量はほぼ一定。3.4617秒以降はiOSコントロールセンターの表示と背景ぼかしになる。これらを根拠にImpeller/font atlas障害と断定せず、実証できた保存phaseの不要な質問切替を今回の修正対象とする。

## 対応と検証

保存処理の開始直前に実際に表示していたコメントを保持し、保存待ち中はその全文を維持する。保存に成功した時点で確定済みの結果コメントへ1回切り替える。失敗時は既存のエラーを表示し、再試行中も結果が出るまでその表示を保持する。

候補2020件、セッション固定抽選、保存済みコメント、保存candidate/競合保護、3秒idle、音声所有、広告の処理は変更しない。130の吹き出し、名前、portrait、footer、bannerの配置も変更しない。Text/FixedTextPagesの再生成key、RepaintBoundary、opacity/delay/timer、SDKやレンダラの変更は追加しない。

標準390×844、小型320×568、大字390×844/1.6倍で、保存を待機させた各30フレーム、計90フレームを検証した。全文と位置を各フレームで確認し、21回のラスタ取得から45件の領域ハッシュ比較で吹き出し・名前・navの維持と成功時だけの切替を確認した。エラー後の再試行も含む新規4件と、方式選択／入力modal／保存競合／既存閲覧／ページ送り／全2020候補／固定配置／navの既存50件、計54件に合格。静的解析は指摘なし。初回の不要import1件を直し、最終4件と解析を再実行した。修正前のred runは行っておらず、不具合の根拠は原本の2フレームと修正前コードの一致である。

[検証結果](qa/comment-flicker-20261218/execution.json)／[新規4件のログ](qa/comment-flicker-20261218/transition-tests-final.log)／[関連50件のログ](qa/comment-flicker-20261218/related-tests.log)／[静的解析](qa/comment-flicker-20261218/analyze-final.log)／[動画解析の数値記録](qa/comment-flicker-20261218/video-findings.json)。

以下は本人動画ではなく、実日本語フォントを読み込んだMacのWidget試験画像。[標準の保存待ち](qa/comment-flicker-20261218/390-100-saving-0.png)と[保存成功](qa/comment-flicker-20261218/390-100-result.png)、[小型](qa/comment-flicker-20261218/320-100-saving-0.png)、[大字](qa/comment-flicker-20261218/390-160-result.png)を保存した。本人iPhoneの現象解消を保証する検証ではない。

## 保存・整理と未配布

正式repoと既存SDKを再利用し、新Project／worktree／Simulator／serverは作成していない。別Projectの有効なSDK leaseが解放されるまで同一guard invocationを維持し、取得後に直列検証した。SDK／Dartのguardは正常終了で解放済み。検証用tmp、不要な42枚の動画中間フレームと専用Swift module cacheだけを整理し、原本動画、12枚の診断フレームと全258の数値・helperはローカルQAへ保護した。[整理記録](qa/comment-flicker-20261218/cleanup.json)。

本人の日記・設定・既存Simulatorアプリ、素材原本、正式Archive／IPA／dSYMとv1六差分を保持した。今回の修正はfeatureのソース保存までで、既存TestFlight15へは未収録。追加配布や本人端末への導入は行っていない。実機でのちらつき、実音声、公開版からの実機移行、Androidは未確認として区別する。
