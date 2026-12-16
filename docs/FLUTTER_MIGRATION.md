# Flutter移植の仕様・進捗

仕事キー `oshaberi-flutter-migration-20261217`。製品書込み担当①。

## 基準と配置
- 正式repo復旧: 2026-12-17、`main`基準 `7272ff6`。正式継続環境であり使い捨てコピーではない。
- `feature/flutter-migration-20261217`、Expoはrootに保持、Flutterは `flutter_app/`。
- 既存Flutter 3.50.1 stable / Dart 3.14.0。SDK更新なし。
- 本人申告: iOS/Android一般公開済み。配布版とmain一致、更新署名/実機上書き移行は未検証。
- 今回配布・採番・本人端末操作・実広告/実購入なし。

## 保護する現行挙動
- 日記: 1日1件、id/targetDate/0〜100のscore/content/characterId/characterComment/createdAt/updatedAt。作成日時/idは編集で維持。
- 朝5時〜10時59分は昨日、それ以外は今日。カレンダーは今日以前の日記表示/新規/編集（未来日は新規入力不可）。
- 基本4キャラは常時解放、選択/解放状態と入力設定を保持。未知の保存フィールド/キャラIDも原本保護。
- 点数80以上はhigh、41〜79はnormal、40以下はlow。カレンダーの点数色は別に50/80の境界を保持。現行キャラ20名、3表情とセリフを原本から再利用。3候補の選択を維持し、画面の再描画で質問/反応を抽選し直さない。
- 確認から戻ると入力を保持。保存成功後だけ完了へ。失敗/二重タップで内容を失わない。
- 音声途中文字は差替え表示、確定は1回だけ採用。日本語点数認識、音声/手入力切替、停止/中断の本文保護。
- バナー、報酬キャラ解放、保存後帰還の1日1回全画面。公式テスト広告だけで検証し本番配信設定は作らない。

## 現在の状態
repo復旧/専用branch/規約整備、Flutter基盤・保存・両OSの旧領域reader・画面・録音ID付きnative音声bridge・公式テスト広告を実装。②③の調査結果を公式read_threadで確認して反映した。Flutter SDK/pub cacheの他Projectによる有効leaseを同じguardプロセスで60分待機し、exit74の `resource wait timeout; owner retained` で安全停止した。この最終検証invocationではFlutterの子コマンドを開始していない。SDKを使う処理を再実行せず、最新ソースの最終検証を未完のまま保全する。

### 実際に済んだ検証（2026-12-17）
- 静的解析問題なし。最初のモデル/保存/音声43件と、画面の修正→保存失敗→再試行1件は合格。追加のホーム帰還/小数/タイムスタンプ/広告例外テストはSDKリース待機上限により未実施。
- 別Dartプロセス: seed PID43730→reopen PID43889、revision3、編集本文・元ID/作成日時・選択キャラ・書きかけを保持。移行後に旧readerを再実行しないことを検証。
- Swift native reader: 不在、inline、MD5名の長い日本語/絵文字、同一/競合複数配置、欠落manifest/別ファイル、不正型/JSON、元バイト保持を合格。
- iOS Simulator debugビルド成功。汎用の既存iPhone 17 / iOS26.5（UDID57401828-B7F6-4AA0-972B-7E8BE6C04F9B）を再利用し、事前に同アプリのデータ/Bundle containerがないことを確認した。新しいSimulatorは作っていない。
- 所有fixtureは旧2.2.0形式のmanifest＋外部ファイル。2日記のうち一覧は1日だけにし、取りこぼしの回復を確認。全フィールド/原文raw値/旧ファイルSHA一致、セリナ選択と未知の解放ID保持を検証した。
- 実画面で既存日記を編集・確認から修正・保存し、PID47834→49334のnative再起動後にも2件/編集内容/元ID/createdAt/選択/解放状態を確認。旧ファイルはSHA不変。revision11。保存後のホーム帰還で詳細に戻る経路を発見し、修正と回帰テストを追加した。最終binaryで再検証する。
- Google公式バナーのTest mode表示を実画面で確認。報酬/全画面の実再生、実音声の日本語認識、Android native実行は未確認。
- 実画面: [ホーム](qa/flutter-ios-home.png)、[確認](qa/flutter-ios-confirm.png)。Simulator・OSは上記、所有fixtureのみ。初回iOSビルドの画像であり、後続のホーム帰還/asset配置修正後binaryの画像とは区別する。

### 追加変更（最終検証待ち）
基盤コミット `d39bb1c0c01fb1bc79491607f955735b6d721613` はfeature branchへpushし、保存・画面・移植台帳のGitHub blob SHAとローカル一致を確認した。その後、AndroidのOSデータパスalias、セリフ候補の選択と画面内固定、初回音声権限のinactive扱い、点数貼付けの非切り詰め、Android adaptive icon、日付別の書きかけ保持を補強した。

新保存schema2はschema1の検証用データも読む。日付別draftsを保持し、保存した日の書きかけだけを除去する。旧snapshotのSHA/原文/移行記録は維持する。公開済み版の保存形式変更を実機で保証したものではない。各追加変更の回帰テストと、実プロセスをrename直前でTERMして再起動/一度の再試行を確認する `tool/check_interrupted_save.py` を用意した。これらは今回SDKのguardを取得できず未実行。最新追加分のDart format/analyze/全回帰テスト、最新iOS binaryでの再確認、Androidビルド、実TERM境界試験は残件であり、完了扱いしない。

### 再開照合と修正（2026-12-17）

②③は固定SHA `ef0341b92f19e56aab3d0e6379491c0585e5564c` を読み取り照合し、①がその後の差分として次を修正した。固定SHAでの指摘は端末再現とは区別する。

- AndroidはDBなしの場合もrollback journalを列挙で検出して停止。親を読めない場合も不在へ変換しない。DB/WAL/SHMコピーのSHAを元の読取り前fingerprintと照合してからコピー先だけを開く。hot journalを原本側で回復・削除しない。
- iOSは各親を列挙し、確認できた不在だけをスキップ。アクセス拒否・型異常・I/Oエラーは移行を停止。ホストSwift試験でアクセス不能→停止→権限回復→原文再読込みを追加し、既存fixture一式とともに合格した。
- 音声は最初の非空認識結果まで元の選択文字を保持。権限待ちの点数が空の書きかけとして保存されないようにした。
- 保存開始後の書きかけ要求を抑止し、キューに残る要求も世代で無効化。他の日付の書きかけは保持する。
- 点数/本文の音声・文字切替を、それぞれ独立した設定として保存。書きかけの本文/確認段階を復元し、同じ点数とキャラでは反応を再抽選しない。
- rename後の読戻し失敗でも同一の保存要求を再試行できるよう、画面内のID/日時を固定し、ディスクと完全一致する要求だけを冪等に受理する。別の古い編集は引き続き拒否する。中断probeはrename直前/直後の両方を用意した。

この差分のDart/Flutterテスト・format/analyze・実TERM試験・iOS最新binary・Android buildは**未実行**。Swiftホストreader、Python構文、nativeテンプレートと生成先の一致、diff空白検査だけを今回実行した。これをFlutter全回帰の合格とは呼ばない。画像は先行binaryのまま更新していない。

再開時もPID46157（開始 `2026-12-17 07:32:05 JST`）、task/session `01a2690c-d999-7fb0-b443-1a8145ed47ad`、repo `PixelArtEditor-next` の同じ有効リース `33abb9ff-2a76-4f33-a936-2c078b626453` が継続。`/Users/nishiyama/development/flutter`、`/Users/nishiyama/.pub-cache`、共有名flutter-sdk/flutter-tool/dart-pub-cacheが競合し、0秒の通常guard照会もDEFERREDとなった。60分待機を繰り返さず、安全に進められる上記修正とSwift試験を行った。確認時メモリ空き54%、swap使用約11.5GiB、ディスク空き118GiB。再開条件は所有側が通常終了して当該リースを解放し、こちらが通常guardを取得できること。別SDK・他task停止による回避なし。

### 保存と移行の実装契約
旧領域には書き込まない。iOSはApplication Support/<bundleID>/RCTAsyncLocalStorage_V1およびDocumentsの既知旧配置を調べ、異なる複数snapshotを合成しない。AndroidはRKStorage/catalystLocalStorageと任意Room AsyncStorage/Storageを調べ、DB/WAL/SHMを専用cacheへコピーしてコピーだけをSQLiteで開く。コピー前後の原本fingerprintを照合し、未知/破損/競合を不在にしない。

Dartで全日記キーと一覧を照合。未知の設定・キャラID・日記フィールドを保持する。原文raw値と移行件数/元SHA/完了記録は同じsnapshot内に保存し、pending書込/flush→checksumとディスク読戻し→同一ディレクトリrename→読戻しの後に画面へ採用する。以降は旧データを再移行せず新しい編集を保護する。作成ID/日時を編集で維持し、古いupdatedAtの上書き/削除は拒否する。元の移行世代と直近2世代を残し、検証できた自作の旧世代だけを整理する。破損した最新世代から勝手に旧状態/空状態へ戻さない。これは試験済みのプロセス中断に関する契約であり、全OS/電源断/全配布版での保証ではない。

### 音声入力
Speech APIの薄いnative adapterで毎開始のtokenを全callbackへ付ける。iOS/Androidとも権限待ち/停止/取消/背景化/遅延応答を識別する。確定本文に毎回途中結果を追加せず、同じセッションの仮文字を置換。停止はOSの最終結果を有界で待ち、未確定の仮文字は確認案内とともに保持する。古いtokenは次の入力を変えない。OS/無音/55秒の区切りで停止し、自動無限再起動や音声ファイル保存・独自クラウド送信を導入しない。

### 参考根拠
旧2.2.0実装は [iOS](https://github.com/react-native-async-storage/async-storage/blob/3c9560c8874cabb1200b5121815f932b397cf89e/packages/default-storage/ios/RNCAsyncStorage.mm)、[Android標準](https://github.com/react-native-async-storage/async-storage/blob/3c9560c8874cabb1200b5121815f932b397cf89e/packages/default-storage/android/src/main/java/com/reactnativecommunity/asyncstorage/ReactDatabaseSupplier.java)、[Room](https://github.com/react-native-async-storage/async-storage/blob/3c9560c8874cabb1200b5121815f932b397cf89e/packages/default-storage/android/src/main/java/com/reactnativecommunity/asyncstorage/next/StorageSupplier.kt)。②がnpm配布物/lockfileのintegrityと公開元commitのバイト一致を確認した結果を継承。音声は [Apple Speech](https://developer.apple.com/documentation/speech/sfspeechrecognizer)、[Android SpeechRecognizer](https://developer.android.com/reference/android/speech/SpeechRecognizer)。広告は [Google公式テスト広告](https://developers.google.com/admob/flutter/test-ads)。

## 完了条件と未確認
保存の原本維持・照合・冪等性・中断/失敗の回帰、Dart/Flutterテスト、analyze、可能な安全な実画面/再起動、feature branch push/読戻し。公開版→Flutter実機更新は本人の既存データで無断試験せず、別の実検証条件として残す。完了した範囲と未完をこの節に更新する。

## 今後の課題（自動着手しない）
新しいテーマ/表情の拡張、プレミアム特典/価格/契約/販売は未確定。現在は拡張可能な構造だけ。

## 今回の停止・整理（2026-12-17）
最終検証の60分待機上限で安全停止。リースの上書き、他taskの停止、SDKコピー/別環境による回避、再起動ループは行っていない。詳細な末尾receiptとowner情報はGit外 `.qa/wait-receipt.json`、実行済み/未実施の区別は [検証要約](qa/validation-20261217.txt)。

正式repoは今回復旧した継続開発環境で、一時Project/worktree/新規Simulatorは作っていない。再利用したiPhone 17は所有アプリを通常終了後にShutdownへ戻した。既存のSimulator.app本体や他Projectの端末/作業を終了していない。初回の中断した所有FlutterテストもTERMで終了し、残留がないことを確認した。完了したnative reader試験の自作バイナリ/fixtureと、中断した所有Widget fixtureの2領域（論理133,907 bytes）を原本/記録保全後に整理済み。正式ソース・実画像・正常なFlutter/SDK/pub cacheは保護。Simulatorの小さな所有fixtureは、実ユーザーデータに触れず未完の再検証を行うため保持した。未検証を隠して配布・採番・本人端末操作は行っていない。

再開分でも一時Project/worktree/Simulatorは作成していない。Swiftホスト試験の専用fixtureと実行ファイルは結果を検証記録へ保全後に整理し、再利用できる正常なmodule cacheは保持する。実プロセス中断probeのfixtureはまだ作成していない。SDK待ちの追加長時間プロセスやserverは残していない。
