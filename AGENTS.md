# おしゃべり日記 開発規約

## 本人最新指示：途中報告・定期監視をしない（2026-12-17）
- 固定メインでの本人指示「監視はしなくていい、もったいない。途中でやってます等の途中経過はいらない。終わった時に結果だけ出して」を優先する。旧条項の定期read_thread/ps/registry監視、途中進捗・着手・SDK待機/解放の中間投稿、途中状態表の更新要求は今回から適用しない。実装の中止/保留を意味しない。
- 承認済み作業と、guardの同一invocation待機・安全な自動再開・所有資源の必要管理は継続する。不要な監視/daemon/監査/承認ゲートを追加しない。
- 完了時に1回、結果・対象SHA・検証/未検証・固定見本・残件・整理を固定メインへ公式send_message_to_threadで通知しreceipt確認。完遂できない停止/本人判断が必要な場合は、その結果と具体的な必要事項を1回通知する。単なる経過報告をしない。
- 完了時の結果集約/必要な状態表、既存のメインと作業①②③、唯一writer①、データ保護、TestFlight当回明示指示、共通guard/cleanupを維持する。

## 本人追加仕様：本文方式選択と保存済み結果（2026-12-17）
- 仕事キー `oshaberi-diary-choice-result-20261217`。点数確定後は全20体の口調に合わせた本文方式の質問と、同幅の音声入力/手入力（アイコン＋文字）、全幅の日記は書かない。過去の入力設定で強制せずrawは保持する。
- 戻るはSafeArea内左上48以上で統一し、scoreを中央へ。結果の戻る/confirm保存ボタンは廃止。skip/入力終了が同じ自動保存入口を使い、成功後だけ結果・得点bandに応じた固定表情/コメントを表示する。新規skipは本文空、既存/再開/現在の非空本文は保持し、skipを本文削除に使わない。
- 結果可視frameから3秒無操作で帰還処理、専用ホームへボタンも同じ入口を使用。ページ送りのアクセシビリティ操作でもreset、背景/別Tab/dispose/帰還開始でcancel。保存中/失敗には帰還しない。候補ID/日時/全文/コメントと保存競合保護を維持する。
- 広告は保存後のホーム帰還切替点だけ。従来の当日最大1回・実表示時mark・未準備/失敗skip、IDと既存timeout、単一footerの25/50を維持する。前景/帰還所有権をload後のshow直前にも照合し、ホームを先に見せて広告を後追い表示しない。1日1回はアプリの既存頻度でGoogle共通数値規則ではない。
- 本文manual popup/keyboard/欄内scroll/広告hide詳細は未回答。このbuttons指示から詳細の採用を推定せず、暫定経路と残件を分ける。配布/採番/Archive/署名/本人端末操作は当回未依頼につき実施しない。

## TestFlightは本人の当回の明示指示がある場合だけ（恒久ルール・2026-12-17）

本人の固定メイン原文「テストフライトを作成してほしい場合、私から指示がありますので、勝手に判断でテストフライトを作ろうとするのは今後やめてください。ルールにもしっかりと記載するようお願いします。」を公式read_thread（turn `01a282a2-1036-7870-a1f8-8787451eec64`）で確認。

- TestFlightの作成・更新に向けた採番、配布用Archive/署名、upload、グループ提供/再配布は、その回について本人から明示的な作成・配布指示があった場合だけ行う。
- コード変更・バグ修正・広告本番ID利用・検証の許可から、配布の許可を推定しない。過去に一度得た配布許可を次buildへ持ち越さない。下のBuild14配布許可/完了はその回だけの履歴である。
- 明示指示がない場合は実装・通常検証・コード保存までで止め、こちらから不要な配布/ASC認証依頼や承認工程を発生させない。本人へ毎回配布確認を求める運用も作らず、本人から指示が出た回だけその範囲で実行する。
- 相談や状態の読み取りは配布の実行とは区別する。配布に伴う認証を、コード変更のために必要と案内しない。


## 共通整理と保存保護
[共通整理規約](docs/CODEX_CLEANUP_POLICY.md)（2026-12-08.1、SHA-256 `e96ed77f912166727dcd1ac40a4ce31e7346da4bba4de87ce738dc0a0297bfe9`）を適用する。Mac正本は `/Users/nishiyama/.codex/policies/development-cleanup.md`。既存正式環境を優先し、他task、未保存、ユーザーの日記・設定・素材・署名、正式成果物を保護する。自分の不要な生成物/processだけ安全整理し、一時環境の有無・整理・保留理由を報告する。旧自動往復監査・固定回数監査・新しい承認ゲートを設けない。

## 2026-12-17 本人承認・Flutter移植
- 正式repo: `taikipapa/oshaberi-nikki`、正式ローカル `/Users/nishiyama/Projects/oshaberi-nikki`。Expo版mainを保持し、`feature/flutter-migration-20261217` の `flutter_app/` で共存開発する。
- iOS/Android一般公開済みという本人申告を継承。現在GitHubと配布binaryの一致は未検証。iOS `com.daitaina.oshaberi-nikki` / Android `com.daitaina.oshaberinikki` を維持し、署名継続を別途検証する。
- 今回は実装・検証・開発記録・feature branchの通常commit/pushまで。Store更新、TestFlight/Play upload、配信、採番、本人端末への導入/初期化、新規証明書・実購入は禁止。
- 旧AsyncStorageを同名shared_preferencesと同一扱いしない。原本を読み取り専用で取り込み、件数・内容・日時照合、冪等性、中断再開、失敗時の保全を検証する。所有fixtureの合格を公開版上書き更新の実機保証と呼ばない。
- 音声は日本語の途中結果を表示し、確定本文と分離する。停止・追加入力・手入力切替・離脱・権限拒否・中断で消失/二重追記を防ぐ。連続認識時間は保証しない。
- 既存20キャラ・セリフ・素材を維持。テーマは共通管理し、新素材生成や未確定の課金・価格・特典・販売を実装しない。広告検証は公式テスト構成のみ。

## 2026-12-17 本人の追加許可：バナー配置と内部TestFlight
- 仕事キー `oshaberi-flutter-testflight-20261217`。本人の固定メイン最新発言を公式read_threadで確認済み。バナー最下部の独立領域への必要最小修正・関連回帰/画面確認に続けて、同じ公開済みiOSアプリの内部TestFlight作成・必要な採番・ローカルFlutter/Xcode Archive/署名/送信・既存本人向け内部groupへの提供確認まで許可。上の配布/採番禁止は今回のこの範囲だけ例外とする。
- iOS Bundle ID `com.daitaina.oshaberi-nikki` / ASC `6785041220` を実照合。version/build/Team/署名/profile/groupは本アプリ自身で確認し、他Projectから値を流用しない。既存keychain/Cloud Managed署名を使用し、新規証明書・別Team/別アプリ作成、Android配布、一般公開、外部テスター追加、本人端末操作は範囲外。
- TestFlightもGoogle公式テスト広告の操作確認用。本番広告・実クリック/実購入はしない。バナーはshell内だけに置き、入力/確認/詳細へglobal overlayを足さない。操作部との非クリック区切り、未load/failでも領域保持、最下部SafeArea、狭幅時の非縮小/非切取を検証する。Googleにない固定dpを必須規約とは呼ばない。
- 採番/必要設定を通常commit/push/読戻しして固定した同一ソースからArchiveし、現物のID/version/build/Team/Release arm64/素材/usage strings/テスト広告/fixture非混入/dSYM UUIDを照合。同じArchiveから正規ローカル経路で1回uploadし、Apple処理と既存内部testerのinstall可能まで確認。正式Archive/IPA/dSYM/受付・提供証跡は保護する。
- 認証/新契約など本人操作が必要なら該当箇所を具体的に報告し、独立して進められる作業は続ける。新しい監査・承認ゲートを設けず、完了/停止/必要操作は固定メインへ1回通知しreceiptを確認する。

## 固定メインと作業チャット
- サイドバー「おしゃべり日記」、固定メイン「おしゃべり｜メイン」 `local/01a280ce-3f03-7a03-8dee-dd7e2f9836df` は相談・仕様確定・割振り・公式read_threadによる状態照会・結果集約を担当する。
- ① `local/01a280cf-b0b2-7033-88bf-8d602bf8608d` は唯一の製品書込み/正式統合担当。
- ② `local/01a280cf-e9ba-79d2-857f-13969ab3961c` は旧保存/移行の読み取り調査、③ `local/01a280d0-09c1-7cd2-ad80-f89ef2755a4c` は音声/画面の読み取り調査。担当変更は本人/固定メインの明示範囲を確認する。
- 独立調査は並行、checkout/SDK/Simulator/出力の共有書込みは既存guardに全資源を宣言して直列化。受信と着手を混同せず冒頭に担当と実作業を短く表示。結果は担当チャットに残しメインが公式読取りで回収し、本人に転載させない。無許可の自動投稿・監査チャット新設なし。
- 固定メインの報告末尾は **稼働中 Nチャット・ToDo M件** と単一表 `| 状態 | 内容 |`。最新ターンと動作を確認した実担当だけ🟢 作業中、承認済み実行待ちだけ⬜ ToDo、実機/反映等の検証待ちは🟡 確認としてToDo数から除外。将来案はdocs/FLUTTER_MIGRATION.mdの専用節へ記録し🔵 今後の課題の別行。完了項目を表から外す。依存/資源待ちを明記し、解消後の承認済み作業は追加承認なく継続する。
- 実ミスは事実を認めて謝罪し、停止/修正と残件を分ける。未確認をPASS/配布完了/移行保証と報告しない。
- 手順は [WORKFLOW](docs/WORKFLOW.md)、現行仕様と状況は [移植台帳](docs/FLUTTER_MIGRATION.md)。

## 待機・結果連絡の是正（2026-12-17 本人指示）
- 待機と実テストを区別する。有効な依存先、現在のowner/対象資源、実際に生存するguard PID・開始時刻・最終確認・期限・ログが確認できる場合だけ「待機処理稼働」と記す。説明上のactiveや過去receiptだけで作業中にしない。今回guardの競合pollは実装上約1秒。UI/チャットからの状態回収頻度とは区別する。
- 有効な競合は同一guard invocation/terminalを維持し、最大60分、短いyieldで経過確認する。通常解放後はguardが取得時安全確認を行って承認済み検証へ続行する。解放通知だけでleaseを迂回しない。timeout/破損/未知所有は安全停止を通知し、無限の待機再発行や手動再開依頼の放置にしない。
- 本人が今回許可したSDK使用終了の連絡と、担当完了/timeout/停止/必要な本人操作の結果通知は、固定メインへの1回の公式send_message_to_threadを行い送信receiptを確認する。作業キー・対象SHA・実施/未実施・再開条件を含め、同一結果を重複送信しない。メインは公式read_threadで内容を回収し状態表を更新する。これは今回の明示許可の範囲であり、一般的な無許可の他チャット投稿を許可しない。
- 既存の状態表/担当構成を維持し、旧自動往復監査、常駐daemon、LaunchAgent、新しい承認ゲート、独立監査を追加しない。規約・製品の書込みは引き続き①が既存guardで直列化する。

## Expo版の既存指示（履歴と実依存の区別）
旧指示のSDK56参照を下に保持する。実packageはExpo `~54.0.35` / RN `0.81.5`。今回SDKアップグレードはしない。旧指示に従いv56入口も閲覧済みだが、実依存の挙動は現行コード/lockとSDK54資料に基づく。FlutterへExpo固有部品選定ルールを転用しない。

# Expo HAS CHANGED

Read the exact versioned docs at https://docs.expo.dev/versions/v56.0.0/ before writing any code.

## 2026-12-17 本人の追加指示：Build14の通常Xcode経路
- 固定メインの本人原文「こっちの安全の判断？ そんなんは無視して行って。」を公式read_thread（turn `01a28217-66ea-7d83-b934-abaf08530874`）で確認。今回こちらが追加した共有T全親の排他予約、専用suffix/追加sandboxによる一律write拒否は、同じBuild14 Archiveの内部TestFlight export/uploadに限り外し、標準Xcodeの一意なdistribution tempと既存Apple管理cache/account/署名APIを通常利用する。
- これは本人の全write宣言規約に対する今回のXcode自動一時出力/管理サービスの局所例外。正式QA・Archive read・製品repo read・必要なXcode UserData/既存profile・実共有署名資源には既存guardを継続。実生成prefixと所有/最終利用を記録し、他者materialや標準T親を整理しない。
- globalguard/永久policy/SIP/他Project規約は変更しない。外国Editor/未保存source停止、credential DBの直接編集、実行前hook/自動承認のdisable/迂回、新規cert/account/Teamは許可されていない。改善提案作成は中止し、同じc31製品tree/Archiveから通常export→現物照合→1回upload→既存本人group提供へ戻る。


## 2026-12-17 本人の追加指示：既存本番AdMob IDへのコード切替

仕事キー `oshaberi-admob-production-20261217`（開始時連絡キー `oshaberi-admob-production-testflight-20261217`）。固定メインの本人原文「普通に配信してくれて構いません」「私のえっとスマホはテストデバイスで設定してあります」を公式read_thread（turn `01a2829a-f123-7d80-b2f8-705bc96cc479`）で確認。本アプリのRelease構成を旧Expoの既存本番AdMob App ID・banner/interstitial/reward unitへ切り替える。従前の公式sample限定はこのコード構成の範囲で更新する。本人端末のテストデバイス登録・審査通過は本人申告として記録し、こちらで確認済みとはしない。

本人の訂正「テストフライトへ配布してとは言っていません」（turn `01a282a1-29d5-7c83-8955-9d74a466ecd1`）を公式読取りで確認。本件はコード切替・関連構成検証・既存feature branchの通常commit/push/記録まで。更新版TestFlight配布は未依頼であり、ASC認証依頼・採番変更・新Archive・署名/export/upload・ASC設定変更は行わない。表示したログイン依頼も取り消す。前のBuild14に対する個別配布許可を今回へ拡張しない。

旧app.json/src/constants/adUnits.tsにある本アプリ自身のIDだけを使用。debug/profile/自動テストは公式sample、Simulator/emulatorはSDKの自動テストデバイス設定を維持。新広告枠作成・実広告クリック/実購入・本人端末操作・新cert/account・一般公開/Android配布はしない。配置・保存/移行・音声仕様、Build14正式成果物を保護。既存guard/高負荷前診断/整理を継続し、SDK検証は同一の生きた待機から正規取得して実行。①がコード検証完了時に固定メインへ1回通知しreceiptを確認する。

## 2026-12-17 本人承認：同一ホーム内の日記入力・横スライダー
- 仕事キー `oshaberi-inline-diary-slider-20261217`。固定メインの本人採用 turn `01a28425-ce3e-7323-a8de-6a04fa00c104` に従う。ホームの見出し帯と入力中の日付表示を撤去し、対象日データは保持する。
- Home→点数→本文→確認→保存は同一shell下段の切替。キャラ・コメント枠（基本130）・下部メニュー・独立広告領域を共通に保つ。旧別route入力への広告非表示/スクロール許容はこの採用仕様で更新する。広告はoverlayせず、nav→非操作区切り25→予約banner50→OS SafeAreaを一つだけ保持する。25はデザイン値でGoogle公式の数値要件ではない。
- 全画面でスクロールを使わず、長文・一覧は全文/全項目を保つ明示ページ送りで扱う。文字の切捨て・ellipsis・キャラ/テーマの削除で成立させない。本文manualのOSキーボード方針は本人回答まで未確定として保護し、暫定経路を全画面達成と報告しない。
- 点数は0〜100の整数slider、±1、常時表示の「この点数で次へ」。新規表示50を採用操作前に実点数として保存しない。既入力/復元0、旧scoreInputMethod生値、本文・日時・未知設定・既存日記の競合保護を維持する。点数の音声/数字keyboardは使わない。
- TestFlight等の配布・採番は当回の未依頼につき行わない。既存feature branchの実装/必要検証/通常commit/push/readbackまで。
