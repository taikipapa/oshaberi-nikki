# 全Project共通・開発終了時整理規約
版: 2026-12-08.1 / 本人指示により正式制定

## 適用と正本
MacBook Pro上でCodexが行う全Projectの開発・調査・検証・配布と新規Project作成に適用する。整理を完了条件の一部とする。原則として自分の作業で生じた不要物だけを実際に整理し、候補列挙だけで済ませない。安全性不明の対象だけを保留し、他の許可済み作業は続ける。
正本は `/Users/nishiyama/.codex/policies/development-cleanup.md`。各repoの `docs/CODEX_CLEANUP_POLICY.md` は同じ版の管理された配布写しで、独自編集しない。改訂は本人の許可範囲で正本から同期し、版・SHA-256・正式branchの読戻しを照合する。正本にアクセスできない環境ではrepoの写しを使う。新しい版を推測しない。repoの方が新しい/内容不一致なら差を確認し、安全条件を緩めず報告する。
本人の最新指示が優先する。Project固有の開発・検証・GitHub・配布・本番・証跡保持規約とMac共通Unity安全規約を維持する。本規約はソース変更・配布・本番整理・他者データ削除・commit/pushの追加許可ではない。正式Archive/IPA/dSYM等は保護し、旧整理規約の一般的な削除許容から削除を推定しない。
廃止されたChatGPT/Codex自動往復監査、専用チャット・機械受信ゲート、固定回数監査、不要な新規承認工程を復活・新設しない。

## 作業量に応じた開始確認
軽微な文書修正等に毎回全端末調査・診断スクリプト実行・長大な台帳を義務付けない。
Unity/Xcode/Flutter、大量テスト、大容量画像/動画処理等の高負荷作業では、メモリプレッシャー、swap、空き容量、関連Editor/Simulator/build、並行Codexの高負荷作業、自分の一時領域を確認する。RAM使用量や通常のファイルキャッシュだけで異常扱いしない。
正式canonical Project、repo/正式branch/HEAD、remote、必要範囲のstaged/modified/untracked、規約と関連する既存変更を確認し保護する。全履歴・巨大diff・バイナリを無制限に読まない。

## 不要なProject複製の抑制（2026-12-08正式）
通常の実装・テスト・検証は正式な既存開発環境で行う。作業ごとに新規clone、Project全体コピー、専用QA Project、Simulatorを安易に作らず、所有者・利用状況・必要な初期状態と並行作業への影響を確認し、安全な既存環境を再利用できる場合は新規作成しない。共有環境を無断初期化しない。
正式な次期開発Projectや承認済み長期開発環境は一時コピーと区別して保護する。PixelArtEditorの正式mainと正式feature/tilemap-nextは別の継続開発環境であり、名称や同一repo由来だけで重複不要と判断しない。
一時環境は並行作業の衝突防止、破壊的試験、配布検証、固定入力・隔離必須の試験など、既存規約上必要な場合に限る。例外時は必要性、既存環境を使えない理由、保存先、所有セッション、削除条件を短く記録し、必要最小限にする。適切な軽量workspace/worktreeも検討するが、安全性・Unity署名helper/provenance・Project固有規約を優先する。
出力先・QA記録・検証状態の作業単位の分離は、新規Project/Simulatorを毎回作る義務ではない。必要な分離範囲だけを確保する。再利用時は固有作品・未保存・前回状態の混入と並行利用を確認する。
正式成果物・固有変更・必要な検証記録・参照先を保全した後、一時環境は原則として当該作業終了時に削除する。継続利用する例外には目的と保持理由を明記し、次回利用時に再確認する。他Codex・本人の未保存データや正式環境に干渉しない。Git worktreeは登録と共通Git dirを確認して通常removeし、forceを使わない。独立cloneは固有branch/stash/未push/未追跡原本を確認する。
通常の完了報告へ、新規一時環境の有無、作成理由、整理結果、残存理由を簡潔に含める。不要な複製を作らないことを優先し、毎回の端末全体調査や新たな承認工程を設けない。

## 所有範囲の識別
作業規模に応じ、タスク/セッションID、正式repo、専用一時workspace/出力先、必要なPID・親PID・開始時刻・実行元、Simulator UDID、正式保存先を短く記録する。自分の起動物と他の作業を区別できる状態にする。共有資源/出力先の重複を避ける。
古い領域に所有証明を後付けしない。名前・古さ・容量・低CPU・ウインドウ不在だけで未使用としない。

## 終了時の順番
1. 正式成果物、原本、必要な正式検証記録・ログ・画面・配布証跡・引き継ぎの保存先と実在を確認する。個別規約が要求するGitHub同期・正式branch/差分の読戻しを確認し、未反映を反映済みとしない。
2. 自分の不要な残留プロセス、専用Simulator、一時server、build/test、画像/動画変換・録画・ZIP処理を確認し、安全な通常終了/シャットダウンを実施する。他Codex・本人のEditor・共有serviceは停止しない。
3. 自分の一時workspace、試作、中間画像/動画、一時ZIP/展開物、失敗残留、再生成可能な不要build/cacheを、最後の使用と保存確認後に個別整理する。通常の開発cacheは再利用効率を考慮して保持する。
4. UnityBugReporter、git/pack-objects/index-pack/LFS等の残留と異常なメモリを確認する。必要に応じて終了後のpressure/swapを再確認する。
5. 保護した正式物、実際の整理、整理対象なし、保留対象と理由を通常の最終報告へ数行で添える。異常/保留時だけ詳細化する。毎回Mac全体報告を作らない。

## 削除・停止の安全条件
実パス、owner、symlink、mount、実行中プロセスの参照、関連task/Project、固有の未反映変更、正式保存先・証跡、再生成手段、再ダウンロード/時間の不利益を確認する。
A使用中/B正式成果物・記録/C制作素材/G用途不明は保持。D再生成可能/E終了済み不要/F不要な重複のうち、安全性が確認できた正確なパスだけを削除する。同じSHAでも正式参照・証跡として必要なコピーは保持する。
Git worktreeは正規の通常removeを使い、force/破壊的reset/cleanで無理に片付けない。Unityコピーは下記の署名helperに従う。必要な保留があれば所有/唯一性/使用終了などの不足証拠と解除条件を報告する。
Editor/他taskと重なり得る非Unity書込みにも、既存 `guard-workspace.py` で全書込み先/共有資源を宣言する。lease/lockを上書きせず、有効競合は既存規約どおり待つ。
大量整理では論理/割当容量とAPFS空き増減を分け、削除後の不在と保護範囲を照合する。軽微な対象なし作業に不要な大量manifestを要求しない。
画面操作等の実行環境が完全削除の実行時確認を要求するときは従う。別手段で回避しない。

## Unity
全起動は既存の共通safe launcherを通す。正式Projectを原則とし、隔離理由がある場合だけ指定create-temp-project.shで作成し、署名provenance/allowlist/resource leaseを維持する。直接Unity executableを実行しない。Runtime/PlayModeは当該タスクの明示承認と --runtime-approved が必要で、音声OFFを維持する。
Editor/Hub/BugReporter/Shader Compiler/build/test/Game View capture/録画/クラッシュ残留を確認する。自分の一時Editorは未保存変更・継続利用がないことを確認して通常終了し、本人/他taskのEditorは触らない。
クラッシュ時は必要なログと検証記録を保全し、Reporterの報告/送信状態を確認する。不要な所有残留と確定した場合だけ通常終了し、何日も放置しない。終了確認はまずps/listApps等の非起動型確認を使い、getApp等でReporterを再起動しない。Reporter本体削除/恒久無効化/Unityインストール変更は禁止。
helper v2コピーは原則single-use、最終使用後に既存helperが署名・identity・所有・参照を確認して処理する。未知物/外国lease/未保存/使用中を理由に保持されたコピーを、名称や日付だけで削除しない。legacyには独立した所有/最終使用証明が必要。新規の偽provenanceを作らない。Unity Library全体を無条件削除しない。

## Flutter / Xcode / Simulator
自分のFlutter/Dart/compiler/build/test/一時workspaceを確認し、完了した専用Simulatorは通常shutdownする。必要な端末・通常開発端末・OS runtime・アプリ内作品/設定/必要保存データは保持する。
一時QA端末をdeleteできるのは終了済み専用用途、固有の必要データなし、正式検証記録の別保存、今後不要を確認した場合だけ。保存データを失うuninstall/eraseを整理目的で行わない。
正式Archive/IPA/dSYM/署名/Provisioning Profile/TestFlight証跡/正式テスト結果/正式スクリーンショット/ユーザー作品を保護する。Intermediates等の名前でもdSYM等を含み得るため中身を確認する。
DerivedData全体、Flutter SDK/cache全体、Simulator全体を毎回消す運用は禁止。個別の使い捨てコンパイラcache等だけを安全条件に従い整理する。

## Git
自分のgit、pack-objects、index-pack、LFS等の終了、正式branch/変更保全、一時Git workspaceを確認する。巨大diff/履歴/バイナリ/オブジェクトを無制限に読み込まず、まずpathや統計から必要範囲へ絞る。
異常時は秘密を含めずPID/PPID/実行元/対象Project/処理種別/メモリ/pressure/swapを可能な範囲で記録する。argv/環境変数には秘密が入り得るため丸ごと記録しない。
異常/残留を理由にGit履歴/objects/LFS実体を直接削除しない。GC/repack/履歴変更/設定変更を無断で実施しない。無関係な既存変更の一括commit、force push、reset/cleanは禁止。

## Web / Windows / その他
自分の一時Node/Python/Java/Gradle/server/test DB/browser検証/build/installer生成だけを識別して終了・整理する。本番server、業務service、共有フォルダ、他の利用者の処理は停止しない。
三和等の正式EXE/Setup/更新ZIP/署名付き設定/本番DB/Excel/共有原本/証明書/秘密鍵/backupを保護する。本規約制定やMac整理を理由に本番/共有serverを整理・配備しない。WindowsでMac専用診断コマンドを実行しない。
画像/動画/ZIPは原本・採用版・正式成果物・必要証跡を保存し、固有データや正式参照を確認した不要な途中物だけ整理する。他Codexのoutputsを無断整理しない。Codex履歴/認証/設定/セッションは削除対象外。

## メモリ不足
正常: 通常開発を継続可能。キャッシュを異常扱いせず、強制メモリ解放は不要。
警告: 高負荷/不要な自分の処理/並行作業/swapを確認し、追加の不要な重負荷開始を控え、必要なら診断を採取する。
危険: 新たな重負荷を見合わせ、自分の作業を保存し、安全に停止できる自分の処理を整理して診断/必要な本人報告を行う。他task停止、未保存破棄、システムprocess停止、swap直接削除をしない。
一時的不足だけで再起動や全開発中断を必須としない。再起動・OS/ツール更新・セキュリティ変更は別の本人許可が必要。

## 共通診断ツール（Mac、必要時だけ）
正式保存先: `/Users/nishiyama/.codex/tools/mac-maintenance/memory-diagnostic.py`
実行: `python3 /Users/nishiyama/.codex/tools/mac-maintenance/memory-diagnostic.py --once`
自己検証: 同じコマンドの `--once` を `--self-test` に替える。
既存Python3標準ライブラリとmacOS標準コマンドを使う一回型。PID/PPID/実行元/RSS/上位footprint/圧縮/pressure/swapを採取する。argv/env/cwd/書類内容/認証値を保存せず、ユーザーパスは実行名だけにする。
ログは `~/.codex/mac-maintenance-diagnostics` の所有確認済み8スロット、各32KiB以内（合計約258KiB以内）。未知ファイルは拒否し、自分のスロットだけを順番に上書きする。ユーザーファイル削除・自動kill・ネットワーク・admin不要。同時多重実行せず一回ずつ使う。
実測の目安は1回約3.35秒/最大RSS約14.2MiB。Unity/大量テスト/不足警告/クラッシュ/Git異常/終了後高負荷時に優先し、軽微作業の毎回実行は不要。終了済み短時間processの過去argv等を復元する機能はない。
本規約は常駐監視・LaunchAgent・自動起動・定期サービスを導入しない。

## 新規Project
新規開発の許可を受けた際、既存の正規テンプレート/作成手順を優先し、そのAGENTS.md冒頭から本規約を参照させる。このMacのglobal AGENTS.mdはrepoの有無にかかわらず当該Codex homeの新規セッションへ適用される。別CODEX_HOME/別端末/Cloudへ自動配布されるとは扱わない。継続中セッションへ自動再読されたとも扱わない。
repoには同じ版の `docs/CODEX_CLEANUP_POLICY.md` を置き、参照切れ/版/SHAを確認する。新規Project作成のためだけの無断repo作成は行わない。
Project側AGENTS.override.md/下位規約/サイズ制限がある場合も整理入口が実際に読まれる位置へ参照を置き、個別安全条件を維持する。全Project一括の不要な試験/監査/承認を追加しない。

