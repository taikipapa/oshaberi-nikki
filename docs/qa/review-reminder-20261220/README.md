# 星評価・レビューと日記の通知

2026-12-20 ／ oshaberi-review-reminder-20261220

## 保存後に純正の評価・レビューを依頼する

無料・加入中ともに、保存済みの日記が異なる7日分以上あれば対象とする。点数だけの日記、過去日、0点も数える。同じ日を編集しても件数は増えない。下書き、保存失敗、閲覧、単なる起動では依頼しない。

ドット絵工房の公式API呼び出しと前景の再確認を参考にした。今回の条件に合いOS側の受付前提を確認できた回は、全画面広告の表示処理を呼ばずにホームに戻る。広告の1日枠は消費しない。広告表示中と終了後1分間は依頼を控える。OS側の準備がない場合や90日以内は従来の広告処理に任せる。帰還時に別画面に移動したり、入力やダイアログが開いたり、バックグラウンドになった場合は依頼を見送る。

ホーム描画後、端末設定に依頼時刻を先に保存し、実際に純正APIを呼ぶ直前にもホーム、前景、ウィンドウを再確認する。呼出し前に中止が確定した場合は予約を戻す。実行結果が不明の場合は二重依頼を避ける。次の依頼は90日以上空ける。表示、星の数、投稿結果は取得しない。独自の評価画面、特典、ストアへの自動遷移は設けない。

- iOSは [StoreKit](https://developer.apple.com/documentation/storekit/appstore/requestreview(in:)-1q8qs) のアクティブなシーンで依頼する。iOS 15では旧シーンAPIを使う。
- Androidは [Google Play In-App Review](https://developer.android.com/guide/playcore/in-app-review/kotlin-java) 2.0.2。Playストアが利用できる時に限り、ReviewInfo取得後に画面の状態を再確認する。

## 端末内のリマインダー

「設定」→「通知設定」で日記の通知と現地時刻を変更する。初期値はオフ、21時。時刻変更、起動、復帰、権限の再確認で許可を求めない。オンにする操作だけで要求し、拒否時は端末設定を案内する。

通知タイトルは「おしゃべり日記」。[52体の固定文](../../../flutter_app/lib/domain/reminder_copy.dart)は各2行、1行18書記素以内。本文、点数、音声、下書きは渡さない。アプリから通知サービスへのネットワーク送信なし。端末上で通知用に扱うのは有効状態、時刻、当日の除外日、文面、必要時の期限と期限後の文面、配信重複防止用の日付。保存、削除、設定、選択キャラ、加入状態、利用期限、日付変更、起動・復帰時に再計算する。

- iOSは [ローカル通知](https://developer.apple.com/documentation/usernotifications/scheduling-a-notification-locally-from-your-app) を曜日ごとに反復する。当日の除外や有効期限による文面変更がある曜日は、日付指定の予約を近い順に加える。合計を63件以内に抑え、復帰時などに補充する。連続して一度も起動しない場合、日付指定分は最短で約63日後に尽きる。通常の反復曜日は継続する。
- Androidは [AlarmManager](https://developer.android.com/develop/background-work/services/alarms/schedule) で次の1件を予約する。端末の再起動、アプリ更新、時刻・タイムゾーン変更時も再予約する。受信時も日付・時刻・権限・配信済みかを検査する。正確なアラームの特別権限は要求しない。省電力やOS側の設定により時刻の遅れや非表示があり得る。
- 通知タップは起動準備中なら保留し、起動後にホームへ戻す。起動中は入力画面の既存の閉じる処理を使い、下書きの保存失敗時は本文を画面に残す。

## 検証

- [静的解析](analyze.log) は指摘なし。flutter_app で `flutter analyze --no-pub` を実行。
- [対象テスト](focused.log) は11件成功。52体の書記素・句読点、当日保存と削除、キャラ変更、日跨ぎ、権限拒否と再確認、時刻変更、保存失敗、通知タップと下書き再試行、7日分・90日境界、広告優先度を検査。ネイティブ呼出しは代替処理。
- [ネイティブの日付計算](native-dates.log) は本体の ReminderDates を切り出し、[Swift](../../../tool/native_tests/reminder_dates.swift) と [Kotlin](../../../tool/native_tests/ReminderDatesTest.kt) のテストを実行。年越し、夏時間、当日の除外、期限後の切替、重複を検査。
- [Swift型検査](swift.log) はiOS Simulator SDK、Flutter、Google Mobile Adsを使用。[Kotlin型検査](kotlin.log) はAndroid SDK 36、Flutter、Play Review 2.0.2を使用。生成前の通知アイコンIDだけを型検査用の定数で代用。
- 実際の権限ダイアログ、OS通知・再起動、ストアの評価画面、投稿、実広告、実機は未確認。アプリのビルド・採番・ストア操作・配布なし。
- [全体テスト](tests.log) は333件成功。flutter_app で `flutter test --no-pub --concurrency=1 -r expanded` を実行。Xcodeプロジェクト構文、Androidの宣言とアイコンXML、MainActivityと生成元の一致も確認した。
