# 入力ポップアップとローカル試用版

2026年12月23日更新。通常の手入力は[空欄で戻る・本文ありでやり直す](qa/manual-20261223/README.md)、音声は[タップ開始と停止後の編集](qa/voice-start-20261223/README.md)と[キーボード表示中の余白](qa/voice-fit-20261223/README.md)を優先する。以下の旧操作は当時の記録。

## 12月17日・18日の試用記録

12月18日の追加承認（保存済み閲覧・Calendar・全文言・設定premium test・7日報酬・新素材phase）を含む現行仕様は [LOCAL_PREVIEW_20261218](LOCAL_PREVIEW_20261218.md)。下の「閲覧UIは次相談」は追加前の履歴で、今回の共通閲覧実装に更新する。実音声未検証は引き続き残る。

仕事キー `oshaberi-input-modal-preview-20261217`。本人の入力ポップアップ仕様、自由に開閉できるSimulator版の依頼、および12月18日のホーム表示簡素化を実装する。従来のmanual未確定という記述は履歴として保持し、この採用仕様を優先する。

手入力・音声入力はそれぞれ専用のポップアップを開く。背景は暗くし、操作・フォーカス・アクセシビリティの対象から外す。外側タップでは閉じない。通常画面の固定配置とページ送りを維持し、例外としてポップアップの本文欄だけをスクロール可能にする。手入力はOSの複数行TextFieldで、改行はEnter、やり直す／OKはキーボード上に残す。

音声は編集画面の単一VoiceInputを借り、表示後に1回開始する。準備中と実際の認識中をreadyイベントで区別し、途中結果は同じ欄の一時バッファへ置換表示する。iOS・Androidの実ブリッジと再生成用の正本にreadyを追加した。サービスによって途中結果の回数や認識時間は異なり、単語ごとの更新や無限の自動再開は保証しない。

OKは音声停止と最終イベントの収束後、本文全体を一度だけ既存saveOnce入口へ渡す。二重操作・古い認識tokenの遅延イベントを防ぐ。やり直すは今回の入力開始時の本文に戻し、元の日記や既存draftは削除しない。音声の場合は古いtakeを停止してから新しいtakeを開始する。

未確定の本文は `draft.pendingInput`（mode／baseline／text／accepted:false）として、確定本文と分離する。閉じる・OS戻る・背景化・権限拒否でも可能な限り中断保存するが、閉じるだけで日記登録はしない。通常の日付別編集開始でその日のdraftを復元する。保存失敗は画面に残して再試行可能にし、既存候補ID・日時・競合保護を維持する。

ポップアップ表示前にネイティブAdWidgetをツリーから外す。ロード済みBannerAdとStateは保持し、入力ごと・キーごとの再loadはしない。閉じる遷移の完了とキーボードのviewInsets=0を両方確認して再表示する。広告の50と非操作区切り25は予約したままにし、opacityだけで隠さない。25はデザイン値で、Google公式の固定数値要件ではない。3秒idle帰還と既存の当日最大1回広告は継承する。

12月18日の追加指示により、ホームの「書きかけN件・続きを書く」と専用draft選択ダイアログを削除する。空いた既存ActionSlotは大きな日記アクションに使う。draftが0／1／複数でもキャラ・コメント・ボタンの矩形を変えない。保存原本、日付別draft、背景保存や通常編集時の復元は保持し、代替のdraft入口やスクロールは追加しない。

## 試用方法と範囲

既存の **iPhone 17 / iOS 26.5**（`57401828-B7F6-4AA0-972B-7E8BE6C04F9B`）を再利用する。アプリ名は **おしゃべり日記**、Bundle IDは `com.daitaina.oshaberi-nikki`。Debug Simulator arm64をローカルにビルドし、既存アプリへ更新インストールする。version/buildは既存の **1.0.3 (14)** を変更しない。配布用Archive・署名・TestFlight・実機操作は今回行わない。

MacでSimulatorを開き、このiPhone 17のホームにある「おしゃべり日記」アイコンを押す。Flutter run・Metro・Expo等の開発サーバーは不要。OSキーボードが出ない場合はSimulatorの **⌘K** で切り替える。SimulatorのHome操作でアプリから離れ、アイコンから再度開ける。Simulator自体も通常終了してよい。インストールしたアプリと保存データは次回も残るため、uninstall／eraseはしない。

通常のXcode Cache.db関連・CoreSimulatorサービスログは、今回の本人による自由試用版の追加許可に従い、標準Apple APIが管理する範囲で利用する局所例外とする。これらを排他予約・直接編集・削除しない。global guard／policy／hookを変更せず、他Xcodeや共有daemonを停止しない。製品repo・SDK/pub・ビルド出力・対象device・独自QA出力は通常guardの対象とする。

## 検証記録

正式証跡は [qa/input-modal-20261217](qa/input-modal-20261217)。初回の関連56件、最終modal8件と静的解析を実行。追加ホーム修正後の結果、最新ビルド・再起動・データ照合・スクリーンショットの出所は同所のexecution／screenshotsメタデータを正とする。失敗した初期テストのログも修正後結果と区別して残す。

手入力は実Simulatorの日本語かなOSソフトウェアキーボードで `さくら`、改行、`はな`、やり直す、OKによる一度だけ保存を確認した。Macの日本語物理キーボード入力まで検証済みとはしない。音声の2枚は実ポップアップへmockの途中認識イベントを渡したwidget描画であり、実録音の証跡ではない。agentはマイク録音やiOS音声入力を開始していない。日本語の実音声認識とAndroid実行は未検証で、本人の試用と区別する。最終試用時点の本人選択はミリアで、テストON/OFF後も元の選択へ復帰した。

既存4日記と12月17日draftのhashを更新前後で照合して保持した。今回のかな入力QAで12月2日の合成日記だけを追加し、以前の12月1日のfixtureを含む元4件は変更していない。元設定は新しいテスト用2キーを除いたhashが更新前と一致し、永久解放も保持した。ユーザーが試用中に追加したデータも保護する。新しいProject／worktree／SDK／Simulator／serverは作らない。通常ビルドcacheと試用用アプリ／既存deviceは継続利用のため保持し、自分の不要なコンパイラ・一時出力・leaseを終了時に整理する。登録済み閲覧は [現行仕様](LOCAL_PREVIEW_20261218.md) の共通rendererで完成している。

参照: [Google banner公式](https://developers.google.com/admob/flutter/banner)、[広告配置](https://support.google.com/admob/answer/6275335?hl=ja)、[Apple partial results](https://developer.apple.com/documentation/speech/sfspeechrecognitionrequest/shouldreportpartialresults)、[Android RecognitionListener](https://developer.android.com/reference/android/speech/RecognitionListener)。
