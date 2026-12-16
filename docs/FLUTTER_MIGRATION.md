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
- 点数80以上はhigh、41〜79はnormal、40以下はlow。カレンダーの点数色は別に50/80の境界を保持。現行キャラ20名、3表情とセリフを原本から再利用。
- 確認から戻ると入力を保持。保存成功後だけ完了へ。失敗/二重タップで内容を失わない。
- 音声途中文字は差替え表示、確定は1回だけ採用。日本語点数認識、音声/手入力切替、停止/中断の本文保護。
- バナー、報酬キャラ解放、保存後帰還の1日1回全画面。公式テスト広告だけで検証し本番配信設定は作らない。

## 現在の状態
repo復旧/専用branch/規約整備、Flutter基盤・保存・両OSの旧領域reader・画面・録音ID付きnative音声bridge・公式テスト広告を実装。②③の調査結果を公式read_threadで確認して反映した。Flutter SDK/pub cacheの他Projectによる有効leaseは同じguardプロセスで待機している。

### 実際に済んだ検証（2026-12-17）
- 静的解析問題なし。最初のモデル/保存/音声43件と、画面の修正→保存失敗→再試行1件は合格。追加のホーム帰還/小数/タイムスタンプ/広告例外テストは最終確認中。
- 別Dartプロセス: seed PID43730→reopen PID43889、revision3、編集本文・元ID/作成日時・選択キャラ・書きかけを保持。移行後に旧readerを再実行しないことを検証。
- Swift native reader: 不在、inline、MD5名の長い日本語/絵文字、同一/競合複数配置、欠落manifest/別ファイル、不正型/JSON、元バイト保持を合格。
- iOS Simulator debugビルド成功。汎用の既存iPhone 17 / iOS26.5（UDID57401828-B7F6-4AA0-972B-7E8BE6C04F9B）を再利用し、事前に同アプリのデータ/Bundle containerがないことを確認した。新しいSimulatorは作っていない。
- 所有fixtureは旧2.2.0形式のmanifest＋外部ファイル。2日記のうち一覧は1日だけにし、取りこぼしの回復を確認。全フィールド/原文raw値/旧ファイルSHA一致、セリナ選択と未知の解放ID保持を検証した。
- 実画面で既存日記を編集・確認から修正・保存し、PID47834→49334のnative再起動後にも2件/編集内容/元ID/createdAt/選択/解放状態を確認。旧ファイルはSHA不変。revision11。保存後のホーム帰還で詳細に戻る経路を発見し、修正と回帰テストを追加した。最終binaryで再検証する。
- Google公式バナーのTest mode表示を実画面で確認。報酬/全画面の実再生、実音声の日本語認識、Android native実行は未確認。
- 実画面: [ホーム](qa/flutter-ios-home.png)、[確認](qa/flutter-ios-confirm.png)。Simulator・OSは上記、所有fixtureのみ。初回iOSビルドの画像であり、後続のホーム帰還/asset配置修正後binaryの画像とは区別する。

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
