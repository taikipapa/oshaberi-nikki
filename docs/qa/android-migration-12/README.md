# Android 1.0.3（12）旧日記の移行検証

12月20日夜から21日未明（JST）。[調査・監査の規約](../../WORKFLOW.md#調査と監査の実施手順)と[配布チェック](../../../tool/android_migration_test/README.md)を適用。目的は旧版で書いた日記をホームから読み、再起動後も閲覧できること。

## 事前確認と再現

- Expo main 7272ff6 の日記・設定・広告保存と、package-lockのintegrityを照合したAsyncStorage 2.2.0のReactDatabaseSupplier・標準設定を調査。日記ごとにID、ISO日時、本文、点数、旧キャラと反応を保存し、日付一覧は別取引。旧試験のPC製DBはAndroidの取引終了時の副ファイルを再現できていなかった。
- 11の固定入力は4d4ef0aと01dedcdのAndroidビルド設定・R8規則・検査ツール。12はその入力に今回のAndroid変更だけを適用。現行開発側の未配布機能を含めず、MainActivityの診断追加も除外。対象ファイルは android/app/build.gradle.kts、LegacyStorage.kt、MainActivity.kt、lib/data/diary_store.dart、lib/ui/app.dart。既存Android署名と本人限定Play設定。11と12のマニフェスト差は番号のみ。生成元と正式ソースを照合。
- API 36、arm64、16KBの専用オフラインエミュレータ。模擬7は実際のAndroid SQLiteOpenHelperに2件を保存。20,480バイトの本体と通常ファイルの0バイトjournalが自然に残った。11でエラー表示、Flutter世代なし、原本不変を確認。11・12ともbundletoolで各AABから抽出した端末用5分割APKに同じ一時検証署名を使い、各baseのDEXとAABを照合。

## 修正・再試験・再監査

- 通常ファイルの種別、原本の存在・サイズ・inode・全副ファイルのSHA-256を確認。RKStorageの0バイトjournalを許容し、コピー側だけでSQLite整合性と行数を照合。WALの整合性を確認してコピーのSHMを再構築。既存の二重読取、日付索引と全本文の照合、保存前後の全状態読戻しを維持。旧データには書き込まない。
- 模擬7→11の失敗→12、模擬7→12ともホームの「書いた日記を見る」から83点と「旧版からの引き継ぎ確認🌸」を表示。プロセス再起動後も同じ操作と表示を確認。0点・本文なしを含む2件のID、日付、時刻、本文、点数、payload SHA-256、原本と全副ファイル不変を確認。初回経路のDB SHA-256 は bc4ab7a9af8a069faaf4a6cf511d3a25d0fe1f88ef6a1c1c8a580e5306b85ff3。
- WAL 74,192バイトとSHM 32,768バイトを伴う場合、日付一覧に1件載っていない場合も2件保持・83点の閲覧に成功。新規12は初期案内、WorkManager DBと初回世代を確認。新規11から12は既存Flutter初回世代のハッシュ一致とホームを確認。
- 権限不足 A10、孤立0B A11、hotヘッダーを模した非空journal A12、破損DB A15、日付一覧の参照先欠損 D13 で原本を変更せず空世代を作らなかった。権限不足を意図せず含んだ最初の試験は、アプリ所有のファイルで再試験した。破損条件を除いた合成DBで同じ画面の再試行から2件移行・本文表示。既存Flutterの最新世代破損 D11 では正常世代を維持。二重読取の間の変化と保存失敗はDartで注入し、再試行を確認。
- 候補と現行開発側ごとに保存・移行・バックアップ42件合格、静的解析指摘なし。R8の起動5クラス、3 ABI、署名、購読設定、画像260枚を検査。配布候補SHA-256 は 9f1c114d0d2696ac285ba3b0c05801238c274a93f256aadb7db4e840ca1861c5。正式AAB、mapping、検査ログ、旧原本照合、blocked11 / updated-view / restart-view / direct-again-view 等の画面は ~/Library/Developer/OshaberiNikkiQA/android12-01a280cf に保管。
- 旧Expoバイナリそのもの、本人端末の実データ、Play再署名後の実機、他OS版や全機種、実際の電源断や同時書き込みは未検証。広告処理は変更せず本番広告は操作していない。

## 内部配布

2026-12-21 00:06 JST、上記SHA-256を配布直前に照合した同一AABを[従来の本人限定内部テスト](https://play.google.com/console/u/0/developers/7310694952679241908/app/4972770978124912186/tracks/4701642061981124939?tab=releases)に配布。既存の1名のみ選択。「最新リリース 12 (1.0.3)」「内部テスターに公開」「バージョン コード 1件」を確認。証跡は上記保管先の internal12.jpg。一般公開・本番審査・他トラック・iOS・本人端末操作なし。専用ADBと端末を終了し、固定入力・一時JDK・検証鍵・合成端末を含む約3.9GBを整理した。

## 製品版の送信前確認（2026-12-21）

本人から実機の起動・広告表示・操作の成功と製品版審査の依頼を受けた。既存Chromeで製品版7（日本1か国）、内部12、日本語の変更下書き（ミリアとレオン、携帯6枚、7/10インチ各7枚、月額特典を説明）、管理対象の公開オフを確認。公開の概要に審査待ち変更の表示なし。掲載と公開概要の確認画像は上記の preflight-listing.jpg と preflight-publishing.jpg。製品版昇格・審査送信・掲載変更は未実施。

内部12のSHA-256は上記に一致。verify_store_bundle.py の検査・実際のビルド指定と4d4ef0aの lib/services/subscription.dart、lib/ui/theme_settings.dart を照合した。購入確認はライセンステスター本人用。Playテスター指定はコンパイル時の値で、購入処理は実際のストアを呼ぶ。AndroidはsandboxBuildが真でverifyAccessが通常取引を拒否する。一般ユーザーに実課金と特典未付与のリスクがあるため送信保留。実課金の発生は未確認。製品用の別ビルドには本人の追加判断が必要。
