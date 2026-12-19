# Flutter移植の仕様・進捗

仕事キー `oshaberi-flutter-migration-20261217`。製品書込み担当①。

最新の広告調査は [TESTFLIGHT_ADS_CHECK_20261218](TESTFLIGHT_ADS_CHECK_20261218.md)。既存15の内部提供確認は21:30 JSTに完了。広告ID・AdMobの準備状態と本人端末の実表示を分け、使用build／SDKエラー／修正の実機効果を確認待ちとする。共用SDKの競合解消後、広告修正の関連53件と静的解析に合格し、SDKを解放した。先行の保存待ち表示修正を含め未配布で、追加採番・Archive・uploadを行っていない。

## 基準と配置
- 正式repo復旧: 2026-12-17、`main`基準 `7272ff6`。正式継続環境であり使い捨てコピーではない。
- `feature/flutter-migration-20261217`、Expoはrootに保持、Flutterは `flutter_app/`。
- 既存Flutter 3.50.1 stable / Dart 3.14.0。SDK更新なし。
- 本人申告: iOS/Android一般公開済み。配布版とmain一致、更新署名/実機上書き移行は未検証。
- 今回配布・採番・本人端末操作・実広告/実購入なし。

## 保護する現行挙動
- 日記: 1日1件、id/targetDate/0〜100のscore/content/characterId/characterComment/createdAt/updatedAt。作成日時/idは編集で維持。
- ホームは終日端末のローカル日付で今日を対象にする。午前0時、復帰時、操作時に再判定する。カレンダーは今日以前の日記表示/新規/編集（未来日は新規入力不可）。
- 基本4キャラは常時解放、選択/解放状態と入力設定を保持。未知の保存フィールド/キャラIDも原本保護。
- 点数80以上はhigh、41〜79はnormal、40以下はlow。カレンダーの点数色は別に50/80の境界を保持。現行キャラ20名、3表情とセリフを原本から再利用。3候補の選択を維持し、画面の再描画で質問/反応を抽選し直さない。
- 確認から戻ると入力を保持。保存成功後だけ完了へ。失敗/二重タップで内容を失わない。
- 音声途中文字は差替え表示、確定は1回だけ採用。日本語点数認識、音声/手入力切替、停止/中断の本文保護。
- バナー、報酬キャラ解放、保存後帰還の1日1回全画面。公式テスト広告だけで検証し本番配信設定は作らない。

## 現在の状態

Flutter移植基盤・両OSの旧領域reader・入力/画面・録音token付きnative bridge・公式テスト広告を実装し、承認範囲の最新版検証を実施した。**format/analyze・全62件回帰・rename前後の実TERM・両OS debugビルド・両OS所有環境での旧保存/画面/保存/再起動・iOSの報酬/全画面公式テスト広告を確認済み。** 公開版からの実機更新や実音声等は下記の未確認条件として分ける。当時は配布・採番・本人端末操作をしていない。後述の追加許可により内部TestFlight 1.0.3（14）まで提供済み。本人端末は操作していない。

実行ログ・検証ソース/画像SHAは [検証記録](qa/flutter-validation-20261217/execution.json)、要約は [validation-20261217.txt](qa/validation-20261217.txt)。②③のレビュー基準は `ef0341b`、反映は `2e66ad5`、待機/報告是正は `889c392`。その後のDart format・probeの波括弧・試験内lifecycle遷移修正を含むソースを検証した。検証した個々のファイルSHAを記録に固定している。

## 最新版で実際に確認したこと（2026-12-17）

- [format](qa/flutter-validation-20261217/format-final.log) / [analyze](qa/flutter-validation-20261217/analyze.log) は問題なし。[Flutter全62件](qa/flutter-validation-20261217/tests.log) 合格。保存/移行/未知値/日付別draft/schema1→2/音声token/権限待ち/広告例外/保存失敗再試行/ホーム帰還を含む。初回解析のlint1件と、試験側の背景化・復帰遷移の省略を修正してから再実行した。
- [実プロセス中断](qa/flutter-validation-20261217/restart-report.json)：rename直前PID80364と直後PID80369へTERM、どちらもreturncode -15。直前は別PIDでrevision3を再開→一度の再試行で4、直後は4を再開→同一要求の再試行でも4。両経路で1日記・元ID・更新本文・Serina選択を確認し、移行後に旧readerを再読込みしない。作成日時/書きかけも直前の再開、Flutter回帰、iOS再起動で照合した。
- [iOS debug Simulator build](qa/flutter-validation-20261217/build-ios.log) 成功（24.6秒、no-codesign）。[Android debug APK build](qa/flutter-validation-20261217/build-android.log) 成功（61.6秒）。Android初回はJava未検出で停止し、既存Temurin17をコマンド単位のJAVA_HOME/PATHで指定して成功した。グローバル設定・SDK更新/複製はしていない。
- [パッケージ照合](qa/flutter-validation-20261217/package-inspection.json)：両OSのキャラ画像60枚は元PNGとバイト一致。元の参考画像5枚も保持。iOS `com.daitaina.oshaberi-nikki` / Android `com.daitaina.oshaberinikki`、version `1.0.2` / build13を維持。APKのmanifestも読戻した。
- [Swift host reader](qa/flutter-validation-20261217/native-ios-reader.txt)：不在/inline/MD5外部UTF-8/同一・競合複数配置/欠落・破損/元バイト不変、アクセス不能の親で停止→回復後の再読込みに合格。現行の同じnativeソースでiOS/Androidのビルドも成功した。この先行段階のSwift確認とは別に、下記のAndroid実行確認を追加した。
- 既存iPhone 17 / iOS26.5（UDID57401828-B7F6-4AA0-972B-7E8BE6C04F9B）を再利用。旧2.2.0形式の所有fixture（2日記、一覧1/孤立1）の先行移行後schema1/revision11へ最新binaryを上書きし、[旧原文・ファイルSHA・元ID/createdAt・編集本文・Serina/未知解放の保持](qa/flutter-validation-20261217/sim-after-update.json)を確認した。install時にOSがdata container UUIDを変更したためsimctlで正規の現containerを再取得し、再照合した。uninstall/初期化/再seedはしていない。
- 12/17の書きかけを本文段階・確認段階で保存し、PID82182→82361→82448等の別プロセス再起動後に各段階へ直接復元、同じ反応文も保持した。schema2へ更新。12/16の日記を最新UIで「さいかくにんしました」へ編集、確認→修正→確認→保存し、カレンダー経由でも実際のホームタブへ帰還した。
- [保存後](qa/flutter-validation-20261217/sim-after-save.json) / [PID82647での再起動後](qa/flutter-validation-20261217/sim-after-relaunch.json)：schema2/revision24、2日記・新本文・元ID/createdAt・選択/未知解放・移行raw/旧SHAを保持。保存した12/16のdraftだけがなく、12/17の確認段階draftは残る。最新binaryでもGoogle公式バナーのTest modeを実表示。
- 更新した実画像：[ホーム](qa/flutter-ios-home.png)、[確認](qa/flutter-ios-confirm.png)。今回の最新binary・所有fixtureのみ。先行版画像は過去commitに残る。

## 0da7199後の追加実行（Android・テスト広告）

製品コードは `0da7199` から変更していない。追加は所有fixtureの実行用probe、実UI integration test、証跡・台帳。先行62件/TERM/両buildの結果を保全し、今回の関連実行を区別する。

### Android実行

既存AVDがなかったため、iOS/ビルドだけでは代替できない旧DB/WAL/journal/Room試験に必要な専用AVDを1台だけ作成した。既存emulator37.3.10/API36 Google APIs 16KB ARM64 imageを使用し、SDK/runtimeの追加・複製はしていない。owner `01a280cf-b0b2-7033-88bf-8d602bf8608d`、一時保存先 `.qa/android-runtime/avd`、専用adb5039/serial emulator-5580、no-audio/2core/1536MB。作成理由・所有・終了/削除条件は [owner](qa/android-runtime-20261217/owner.json) に記録した。

インストール済みavdmanagerがsymlink先のSDKをcanonical祖父pathから参照するため最初はimage未認識だった。実ツールの処理を確認し、コマンド単位のSDK location propertyで既存SDKを指定して通常createした。グローバル設定やSDK package.xmlは変更していない（[AVD Managerの参照元](https://android.googlesource.com/platform/tools/base/+/mirror-goog-studio-master-dev/sdklib/src/main/java/com/android/sdklib/tool/AvdManagerCli.java)）。

[実行記録](qa/android-runtime-20261217/execution.json) / [fixture SHA](qa/android-runtime-20261217/fixture-shas.json)：

- 通常RKStorage/catalystLocalStorage、未checkpoint WAL、Room保存テーブル形AsyncStorage/StorageをAndroid native readerで取り込み、別プロセス再起動でも2件・原文raw・未知キー/フィールド・孤立日記・長い日本語/絵文字・選択/未知解放・広告日次値・元ID/createdAtを保持。WALはDB本体だけでは0行の状態で、確定行がWALに存在するfixtureを使った。Room全配布版や元ライブラリ初期化を試験したものではない。
- 実際のhot journalは所有writerをTERM(-15)しヘッダーmagicを確認して作成。hot journal、DBなしjournal、親chmod000はいずれも実UIでblockedとなり、新しいstate世代を作成しない。全caseで元ファイルSHAは不変。原本側でSQLite回復/削除を実行していない。
- SDK integration runnerで実Android UIのカレンダー→日付別draft→本文/確認の復元→既存日記の82点/本文編集→確認→修正→保存→実Homeタブを確認。[UIログ要約](qa/android-runtime-20261217/ui-flow-summary.log)、[確認画像](qa/flutter-android-confirm.png)、[通常APKの再起動後ホーム画像](qa/flutter-android-home.png)。画像は未加工。実IME/音声入力の確認とは区別する。
- 初回のdriveは既定の終了処理で検証アプリをuninstallしたため、OS再起動照合用の1フローだけを `--keep-app-running` で再実行した。テスト終了後の所有adb log/DDSを識別してTERM、guardが自分のdead leaseを回収してから通常 `lib/main.dart` のAPKへ戻した。元のproduct sourceは不変。実行していなかった連続送信コマンドも1つずつ完了確認へ修正した。
- [通常APKへ上書き後の実プロセス再起動](qa/android-runtime-20261217/android-ui-result.json)：revision9、2件、新本文「Androidで編集を確認しました😊」/82点、元ID/createdAt/未知値/12月17日draftを保持。旧DBの親をchmod000にしても実Homeを表示でき、その後に原本SHA不変を照合した。新しい編集を旧DBから再移行していない。

### iOS公式テスト広告

既存所有iPhone17/iOS26.5を再利用。日次制限の試験条件としてShutdown中の所有Flutter fixtureの日次値だけを前日へ1回設定し、元raw/旧ファイルは不変。[準備記録](qa/ios-test-ads-20261217/preparation.json)。

- Google公式報酬広告のTest mode表示と「報酬を獲得しました」を確認してXで閉じ、カイト解放・選択を確認。[報酬画像](qa/flutter-ios-reward.png)。PID2105→3046の再起動でもrevision26、カイト選択/解放・Serina/未知解放・日記/draftを保持。
- 保存後ホーム帰還で公式全画面テスト広告を表示し、Xで閉じて実Homeへ帰還。[全画面画像](qa/flutter-ios-interstitial.png)。表示前の日次値12/16が、実表示callback後だけ12/17へ更新された。
- PID3644で再起動後もrevision30、カイト選択/解放と日次値、元ID/createdAt/本文、12月17日draft、移行raw/旧ファイルSHAを保持。[広告実行記録](qa/ios-test-ads-20261217/execution.json)。外部広告リンク/入手/購入は操作していない。これは公式テスト構成での確認であり実広告の配信確認ではない。

## 反映した修正

②③は固定SHAの読取りだけを担当し、①がAndroid rollback journal/親のアクセス不能、iOSの不在判定、音声開始時の選択文字保護、保存中の背景化による古いdraft、点数/本文の独立設定、再開段階・反応文を修正した。最初の非空音声結果まで確定本文を保持し、draftキューの古い要求を世代で失効させる。同じ点数/キャラの反応は再抽選せず、保存の読戻し失敗後も同一要求を再試行できる。

## 待機と報告の是正

初回のPID46157による占有では60分timeout（exit74）で安全停止し、`2e66ad5` 時点は未検証だった。その状態を現在のPASSと混同しない。今回再確認では別リース、PID74396（09:55開始、PixelArtEditor-next）だった。guard PID75174/session91502を09:57:25から同一実行で維持し、実装上約1秒poll。10:57:25の上限前に正規取得して検証へ進んだ。初回Flutter出力の記録時刻と正確なowner/nonceはexecution.json、私有の待機receiptは `.qa/validation-r2/wait-status.json`。前回receiptを流用せず、他task停止や別SDKでの迂回もしなかった。

本人の指示をAGENTS/WORKFLOWへ永続化し、生存PID/最終確認/期限/依存先のある「待機処理稼働」と実検証を分けた。SDK解放連絡・担当完了/停止の1回通知は今回の明示許可内で公式ツールとreceipt確認を行う。旧自動往復監査・常駐daemon・LaunchAgent・新承認ゲートは追加していない。

### 保存と移行の実装契約
旧領域には書き込まない。iOSはApplication Support/<bundleID>/RCTAsyncLocalStorage_V1およびDocumentsの既知旧配置を調べ、異なる複数snapshotを合成しない。AndroidはRKStorage/catalystLocalStorageと任意Room AsyncStorage/Storageを調べ、DB/WAL/SHMを専用cacheへコピーしてコピーだけをSQLiteで開く。コピー前後とコピー自体のfingerprintを照合し、未知/破損/競合を不在にしない。残存rollback journalはDBがない場合も停止し、原本側で回復・削除しない。iOSは親を列挙し、アクセス不能を不在として確定しない。

Dartで全日記キーと一覧を照合。未知の設定・キャラID・日記フィールドを保持する。原文raw値と移行件数/元SHA/完了記録は同じsnapshot内に保存し、pending書込/flush→checksumとディスク読戻し→同一ディレクトリrename→読戻しの後に画面へ採用する。以降は旧データを再移行せず新しい編集を保護する。作成ID/日時を編集で維持し、古いupdatedAtの上書き/削除は拒否する。rename後の読戻し失敗では画面内の同じ保存要求を固定し、全フィールドが既存保存と一致する要求だけを冪等に受理する。元の移行世代と直近2世代を残し、検証できた自作の旧世代だけを整理する。破損した最新世代から勝手に旧状態/空状態へ戻さない。これは試験済みのプロセス中断に関する契約であり、全OS/電源断/全配布版での保証ではない。

### 音声入力
Speech APIの薄いnative adapterで毎開始のtokenを全callbackへ付ける。iOS/Androidとも権限待ち/停止/取消/背景化/遅延応答を識別する。確定本文に毎回途中結果を追加せず、同じセッションの仮文字を置換。停止はOSの最終結果を有界で待ち、未確定の仮文字は確認案内とともに保持する。古いtokenは次の入力を変えない。OS/無音/55秒の区切りで停止し、自動無限再起動や音声ファイル保存・独自クラウド送信を導入しない。

### 参考根拠
旧2.2.0実装は [iOS](https://github.com/react-native-async-storage/async-storage/blob/3c9560c8874cabb1200b5121815f932b397cf89e/packages/default-storage/ios/RNCAsyncStorage.mm)、[Android標準](https://github.com/react-native-async-storage/async-storage/blob/3c9560c8874cabb1200b5121815f932b397cf89e/packages/default-storage/android/src/main/java/com/reactnativecommunity/asyncstorage/ReactDatabaseSupplier.java)、[Room](https://github.com/react-native-async-storage/async-storage/blob/3c9560c8874cabb1200b5121815f932b397cf89e/packages/default-storage/android/src/main/java/com/reactnativecommunity/asyncstorage/next/StorageSupplier.kt)。②がnpm配布物/lockfileのintegrityと公開元commitのバイト一致を確認した結果を継承。音声は [Apple Speech](https://developer.apple.com/documentation/speech/sfspeechrecognizer)、[Android SpeechRecognizer](https://developer.android.com/reference/android/speech/SpeechRecognizer)。広告は [Google公式テスト広告](https://developers.google.com/admob/flutter/test-ads)。

## 未確認条件

- iOS/Android実端末の日本語音声、権限画面、着信/OS中断とcallback順序。mockと所有emulatorで実マイクの合格とはしない。
- 公開配布binaryとGitHub mainの一致、既存更新署名、公開版からFlutterへの本人端末での上書き更新。所有fixtureを本人の既存日記での更新保証として扱わない。
- Android全機種/全旧版の保存形式や広告配信。本試験はAPI36 16KB ARM64の所有環境と上記の既知形式を対象にした。Androidの報酬/全画面は未実再生だが、同導線の実再生はiOS公式テスト構成で確認した。

## 今後の課題（自動着手しない）


本人の追加指示で、従来配色を保持しつつドット絵工房の29カラーテーマと設定のプレミアム案内を実装しました（[仕様・確認](THEMES_PREMIUM.md)）。無料4色は保存可能、プレミアム25色はプレビューのみ。料金・商品/購入権利・契約/販売と日記固有のその他特典は未確定で、自動着手しません。


### キャラクター表情・待機アニメーション（2026-12-17・未承認の相談案）

②③の読取り調査を集約。通常待機＋喜怒哀楽の5状態を検討する。以下は本アプリ向けの設計案で、公式必須枚数ではなく、制作・実装の承認や製品ToDoではない。

| 案 | 1人の原画 | 20人の最終総数 | 現PNG平均を仮に適用したファイル容量 |
|---|---|---|---|
| 節約案 | 通常の開眼・半閉・閉眼3枚＋4感情各1枚＝7枚 | 140枚 | 約280.37MB |
| 標準候補 | 通常・喜・怒・哀・楽の各3枚＝15枚 | 300枚 | 約600.78MB |

瞬きは開→半閉→閉→半閉→開と同じ3原画を再利用する。通常を開眼/閉眼の2段階にすれば計6枚にもできる。140/300枚は最終総数で、新規追加枚数ではない。既存normal/happy/worry各1枚の再利用適合は未確定。

「喜＝達成/祝福」「楽＝心地よい穏やかさ」の区別、怒を低得点へ自動割当したり本人を叱責する表現にしないことも未確定の検討点。15枚案の範囲は表情/瞬きで、胸の呼吸・独立した髪揺れ・腕や顔向きの自然なポーズには別途差分/パーツが必要。現PNGは背景込みで、確認した絵に作画位置差もあり、そのまま連続コマにするとブレるおそれがある。まず5表情の基準を揃え、瞬き内は目以外を固定する案。

現状は20人×3＝60PNG、計120,156,548bytes、全1086×1448。上表はこの平均を同一適用した単純概算（MB＝1,000,000bytes）で、圧縮後・IPA・インストール容量・実RAMの実測ではない。圧縮/適正解像度/共通の体＋顔・目差分/選択キャラのみダウンロードは方式未決。全員の全フレームを同時に読み込まず、現行cacheHeightの活用を検討する。

一次資料：[Live2Dのパラメータと補間](https://docs.live2d.com/en/cubism-editor-manual/parameter/) / [Flutter Imageのデコードサイズとメモリ](https://api.flutter.dev/flutter/widgets/Image-class.html)。資料は方式理解の根拠であり、7枚/15枚の規定ではない。本記録のみを保存し、製品・素材変更、生成、SDK/build、採番・配布には着手しない。

## 整理

正式repoを使い、一時Project/worktreeは作成していない。iOSは既存Simulatorを再利用。追加Android実行だけ、既存AVDがないため必要最小の所有AVDを1台作成した。所有アプリを通常終了し、再利用SimulatorのShutdownを確認。自分のDart/Java/test/git/Reporter残留は観測されず、既存Simulator.appや他Projectのprocessを停止していない。

実TERM試験の専用2fixtureはchecksum/内容/所有/開放を照合し、ログとSHA記録を保全後、論理11,943 bytesを整理済み（[整理記録](qa/flutter-validation-20261217/cleanup.json)）。前段のSwift試験fixture/実行ファイル155,646 bytesと初回の133,907 bytesも整理済み。正式ソース・記録・画像・正常なbuild/SDK/pub/Gradle/module cacheは保持。既存Shutdown Simulatorの所有fixtureは継続検証に使う小さなデータとして保持し、本人データを削除していない。

追加Android AVDは、所有アプリだけ・個人アカウントなし・プロセス終了・開いたファイルなし・証跡保全を確認後、通常のavdmanager deleteで削除した。論理2,902,643,653 bytes/割当2,776,276 KiBのAVDと、完了したhost DB fixtureを整理。SDK/system imageは保持（[追加整理記録](qa/android-runtime-20261217/cleanup.json)）。専用adb5039も空の接続一覧を確認して終了。iOS広告確認後も所有アプリを通常終了し既存SimulatorをShutdown。追加常駐監視や新しい監査は導入していない。

## 内部TestFlightへの追加作業（2026-12-17）

本人の追加許可により、バナーを最下部へ分離し関連13件/analyze/実iOS画面を確認した。内部版1.0.3（14）はASCで提供中。詳細と提供状態は [Build14記録](TESTFLIGHT_BUILD14.md)。一般公開・Android配布・本人端末操作は範囲外。

Build14は固定製品ソースc31a500の同じ署名Release Archiveから、既存Xcodeアカウント/Cloud証明書のGUI経路で内部限定uploadを1回完了。Apple処理・暗号化回答・日本語テスト案内を保存し、既存Team (Expo)の本人テスター1名向けに「テスト中」を確認した。初回の一時資源/CLI署名の停止は本人指定の通常Xcode経路で解消済み。正式Archive/IPA/dSYM/symbolsと受付・配布証跡を保護し、所有の不要な展開物/pipelineを整理した。一般公開/Android配布/新cert・新tester/本人端末操作はなし。実機音声と公開版からの更新/保存保持はTestFlightでの確認待ち。詳細はBuild14記録を参照。

## 既存本番AdMob IDへの追加切替（2026-12-17）

本人の追加指示でRelease構成のみ旧Expoの既存本番IDへコード切替。debug/自動テストは公式sample、Simulator/emulatorのテスト設定を維持し実広告を操作しない。検証状況は [切替記録](ADMOB_PRODUCTION.md) を参照。本人の訂正により今回の採番/Archive/更新版TestFlight配布は未依頼・未実施。ログイン依頼は取り消し済み。Build14はサンプルIDの履歴として保護する。

## 2026-12-18 入力・閲覧・権利のローカル試用版
本人の追加採用は [LOCAL_PREVIEW_20261218](LOCAL_PREVIEW_20261218.md)。入力popup、Homeのdraft入口撤去、共通の保存済み閲覧とCalendar専用管理icons／月一覧撤去、全740speechと全20短説明、キャラ選択scroll、共通Miria5素材、設定とpremium test、次版からのearned報酬7日期限を合わせる。正式QAは [execution](qa/input-modal-20261217/execution.json)。TestFlight／採番／配布は未依頼のまま、既存iPhone 17の開発アプリを任意起動可能にして継続利用する。

従前の今後の課題のうち「手入力popup詳細」「登録済み日記閲覧」は今回の承認実装へ移した。日本語実音声認識／Android実行は未検証。残19体の新95PNGは本人承認済みの別phaseとして②③が制作し、①が完成manifest・実視・正式保全後に統合する。独立機能の試用完成と全画像の制作・統合完了を混同しない。

### 12月18日 最終素材・セリフ統合

追加承認により全20体×101＝2020候補へ拡張し、元740を各配列の先頭に保持した。12カテゴリ各8／方式選択5、全候補最大2行・各行14書記素以内・読点句点なし、全20のdescriptionは別規則の1行12文字以内。固定カイト／ミリア指定文、legacy hana、旧Expo、保存済みcommentは保持する。

②9体45枚・③10体50枚が完成し、①が原本byte／SHA／RGBA／1086×1448／alphaを照合した95PNGを正式取込み。ミリア既存5枚と合わせ全20体100PNG、191,804,093 bytes。共通resolverで旧happy／worry aliasを全20へ適用、Flutter旧3枚×20だけを撤去し、exportは正式manifestを検査して旧素材を再コピーしない。制作prompt／採否・原本hashは [素材QA](qa/character-remake-20261218/integration.json)。厳密なregistration／待機アニメーションは未実装で、実課金接続とともに今後の課題のまま。

既存iPhone 17へ1.0.3 (14)のDebug Simulator appを更新する。開発サーバーなしのアイコン起動とGUI終了・再開を確認し、保存済み原本と試用アプリ・deviceを保持する。現行 [仕様とスクリーンショット](LOCAL_PREVIEW_20261218.md)、[検証記録](qa/input-modal-20261217/execution.json) を参照。過去の配布版の1.0.3 (14)とは別のローカル開発binaryであり、TestFlightは更新していない。

### 12月18日 本人の新TestFlight依頼

上のローカル版完成後、本人が「テストフライト作成してください。」と当回明示したため、`oshaberi-testflight-20261218` として新しい内部版の作成・署名・1回upload・既存本人group提供確認へ進む。[今回の配布記録](TESTFLIGHT_20261218.md) を正とする。過去の「未依頼」は新依頼前の履歴。既存Releaseの本番AdMob／プレミアムテスト非表示を維持し、一般公開やAndroid配布は行わない。

本人是正後、本アプリの正式upload14 receipt／既存提供記録／source14を根拠として今回1.0.3 (15)へ採番する。Safari認証だけを唯一前提にせず既存Xcode通常経路で進め、現時点remote最新番号を未確認のまま確認済みとは呼ばない。

実行後、固定製品ソース `2ee044c7a3f7544f5c529778e9b027388f5c912a` の同一Archiveから既存Cloud Managed署名でupload1回が成功し、Appleは15を受付・処理済み。実暗号質問と日本語テスト案内の保存・再読込も完了。通常Release/arm64/100PNG/2020候補/主要4dSYM/本番広告/premium試験非公開を現物確認した。07:27時点では自動配信反映が未確認だったが、21:30 JSTの本人依頼の広告調査で同じ15の「テスト中」と既存Team (Expo) group1件・内部tester1名を確認し、管理画面上の内部提供確認を完了した。本人の使用build・実インストール・広告表示は未確認。本人認証・再upload・新groupを必要条件としていない。正式成果物を保全して所有の展開物と送信scratchだけを整理し、既存Simulatorデータ・Build14・v1六差分・素材原本は保持。[現在の到達点](TESTFLIGHT_20261218.md)を参照。

### 12月18日 コメント切替のちらつき

仕事キー `oshaberi-comment-flicker-20261218`。本人動画を全258フレームで再解析し、保存待ちの2フレーム（約33ms）だけ本文入力の別質問が挟まることとsourceのphase分岐を照合した。保存直前のコメント全文を保持し、保存成功時だけ既存の確定コメントへ切り替える。初期の名前/nav glyph欠けの解釈は再解析で確認できず、Engine障害と断定しない。130配置・素材・全2020候補・保存/voice/ad/idleは維持。新規4件＋関連50件と静的解析に合格し、正常な共用SDK待機・取得・解放・専用中間物の整理まで実施した。[検証と未確認](COMMENT_FLICKER_20261218.md)を参照。この修正の追加TestFlight/採番/Archive/uploadは未依頼・未実施。本人iPhoneでの解消確認は残る。

## 12月18日 iOSのATT復旧（未配布）

旧Expoの src/services/trackingPermission.ts と mobileAdsInitialization.ts はATTを待ってから初期化していた。Flutter移植時にこの処理と用途説明が抜け、送信済み14・15には入っていない。今回の本人指定で復旧した。先行の調査記録は変更前の履歴。

保存設定の読込み後、広告対象の初回前景でOSに状態を照会し、未決定ならシステムの許可画面を要求する。既決定なら再質問しない。各形式で初期化処理を共有し、許可・拒否が確定するまでSDK開始と広告要求を止める。制限、未決定、未知、照会失敗では広告を停止する。復帰時は状態を再照会し、背景化前の全画面広告とバナーを破棄する。

PixelArtEditor-next の ios_next_ad_consent.dart、google_ads.dart、AppDelegate.swift、Info.plist と比較した。許可・拒否の両方でNPA、広告用Cookieの制限、パブリッシャーのファーストパーティIDと個人向け最適化の無効化、広告レーティングG、測定開始遅延を採用。SKAdNetwork識別子は同じ50件。IDFAはアプリで取得・保存しない。本人指定でUMPの同意フローは追加せず、既存SDKの同梱依存は維持。ドット絵工房固有の配布判定・同意トークンは移植せず、日記のID、固定バナー、日次上限、報酬、プレミアム条件を維持した。

[モックを含む関連60件](qa/att-20261218/tests.log)合格。ATT新規7件は36秒間回答待ちで全形式を並行要求し、回答前のSDK呼出しゼロ、許可・拒否、制限、未決定、未知、例外と背景化・復帰・再照会を検査。波括弧修正後の[静的解析](qa/att-20261218/analyze.log)も指摘なし。既存のSimulator用Flutter・GMAを参照してAppDelegate.swiftをarm64 iOS15 Simulator向けにswiftcで型検査し、plutilと識別子一覧照合に合格。実機ダイアログ、実通信、実広告、署名ビルドは未確認。配布15の不表示原因や解消を断定しない。SDK増設・配布なし、専用中間物は整理済み。
