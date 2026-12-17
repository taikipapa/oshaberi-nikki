# おしゃべり日記の開発運用

2026-12-17 本人承認。ドット絵工房の固定メイン運用を採用し、製品固有の規約や古い監査はコピーしない。

相談と仕様確定は固定メイン、実作業は①②③。唯一の書込み担当①が同一feature branchへ統合する。②③は読み取りを並行し、必要な結果を担当チャットへ残す。メインが公式read_threadで取得する。受信の表示だけを着手としない。旧自動往復監査や新しい監査/承認工程を作らない。

共有資源は `scripts/run-guarded.sh --write-path <全出力> [--shared-resource <実共有資源>] -- <command>` を使う。repo全体、Flutter SDK/cache、pub cache、Simulator/device/ビルド出力等、実際の書込みを宣言する。SDKを更新せず、他担当/他Project/本人のEditorやSimulatorを止めない。有効な競合は同一プロセスで待ち、安全条件不明は該当操作だけ止める。

固定メインの末尾には件数と単一状態表を置く。作業中は実際に稼働確認済み、ToDoは承認済みの実行待ち、確認は検証待ち、今後の課題は未承認の将来案。依存が解消した承認済み作業は既存担当へ進める。完了は本文で報告して表から外す。①②③のIDはAGENTS.md参照。

開始時はcanonical repo/branch/remote/差分、関連規約、SDKと保存保護を確認。高負荷前だけpressure/swap/空きと並行利用を確認。検証は意味のあるモデル/保存/音声/画面テスト、analyze、所有環境の実画面を用い、公開版更新/実機未確認を明記する。

終了時は変更・SHA・実検証・未確認・配布有無・整理を担当チャットに残す。feature branchの通常commit/pushとGitHub読戻しまで行いmainや配信を変更しない。共通整理規約に従い正式記録を保全し、自分の不要process/中間物だけ整理する。

## 待機と報告を止めない（2026-12-17 是正）

待機中は、現在の依存先owner/資源、生きたguardのPID/開始/最終確認/期限、terminal/logを確認する。この根拠がある場合だけ「待機処理稼働」と表示し、テスト開始・完了と区別する。今回のguardは実装上約1秒pollであり、約30秒という一般説明を記録へ流用しない。同一invocationを最大60分維持し、正常解放後はguardの安全再検証と取得により検証へ進む。通知は迂回許可ではない。timeoutや安全判定不能は停止を明示し、待機を無限に再発行しない。

本人の今回の明示指示により、SDK占有担当への解放後1回通知の依頼と、担当から固定メインへの完了/timeout/停止/必要操作の結果1回通知を行う。公式send_message_to_threadの送信receiptを確認し、作業キー・SHA・実施/未実施・再開条件を残す。メインが公式read_threadで回収して状態表を更新する。同じ結果の重複投稿、常駐監視、新規監査や承認工程は追加しない。その他の無許可の他チャット投稿は禁止のまま。

## バナー確認と内部TestFlight（2026-12-17 追加許可）

仕事キー `oshaberi-flutter-testflight-20261217`。①が配置の必要最小修正/関連検証からローカルFlutter/Xcodeの内部TestFlight提供まで続行する。今回に限り既存iOSアプリへの採番/署名Archive/1回upload/既存本人向けinternal group確認が許可された。Android配布・一般公開・新規tester/証明書・本人端末操作はしない。詳細はAGENTSの追加許可節を参照。

バナーは本文→nav→非クリック区切り→予約した広告専用領域→OS SafeAreaへ分離。未load/fail/タブ切替で操作座標を変えず、幅不足時にAdWidgetを縮小/切取しない。既存4タブとrouteの範囲、旧保存契約、公式テストIDを維持する。

ASC上の本アプリの現version/build/進行upload/既存group、Team/署名を実照合して番号を固定。同じcommitからRelease arm64 Archiveを作り現物照合後に同一Archiveからuploadし、受付だけでなく処理/提供状態まで追う。認証や法的質問を推測で補わず、必要な本人操作だけを通知する。正式成果物は保存し、所有不要物だけ整理する。

### Build14の本人指定の例外（2026-12-17）

本人の固定メイン最新指示を公式read_threadで確認したため、本件で追加した共有T全親のwrite予約・専用suffix・追加sandboxはBuild14の内部TestFlightに限り外す。標準Xcode/Appleサービスが作る一意temp・通常cache/account/既存署名の利用は局所例外として記録し、globalguardは変更せず正式QA/Archive read/必要資源のguardを継続する。他Project/Editor/未保存/未知materialは保護し、新certや実行前hook迂回はしない。共通機構改善提案は中止。同じArchiveと固定製品treeを照合し、新しい通常export出力を1つ作って継続する。
