# Android 1.0.3 (11) 起動修正

2026-12-20、本人指定の内部テスト向け。固定入力は配布10の 4d4ef0ac58757495b14c9bb444e95815c475f9a9。再現時のソースはこのコミットの flutter_app に今回の android/app/build.gradle.kts と proguard-rules.pro のみを適用する。現行開発ブランチの未配布変更は含めない。依存ロックと全収録アセットは10と一致。マニフェストの差は versionCode のみ。本人用Play設定は[従来手順](../store-test-20261220/README.md)を使用。JDK 21、Release登録を再生成してビルドした。

10では InitializationProvider → WorkManagerInitializer → WorkDatabase の生成時に停止。work-runtime 2.7.0 の WorkDatabase_Impl にある public 無引数コンストラクタが usage.txt の削除対象で、最適化後DEXの直接メソッド数は0。11ではこのクラス名とコンストラクタのみ明示的に保持。R8を維持。

## 今後の配布前確認

1. 署名済みAABを bundletool validate し、同じAABから dump manifest を実行。Android SDKの ANDROID_HOME を設定し tool/verify_store_bundle.py にAAB、manifest、本人用設定を渡す。WorkDatabase_Impl と manifest の AndroidX Startup 各クラスの公開無引数コンストラクタをDEXで検査する。10は当該1件で失敗、11は全5件合格。署名・3 ABI・購読設定・260画像も合格。
2. 同じAABから対象端末用のsplitを作り、隔離した検証端末で新規起動と旧形式からの上書き起動を行う。画面、プロセス生存、クラッシュ、日記本文・点数、旧原本のハッシュを確認し、不一致なら配布しない。本人端末は使わない。

## 今回の実測

Android 16 API 36 arm64 16KB、オフライン。bundletool 1.17.2 で端末用5 APKを一時検証署名。10・11ともbaseのclasses.dexを各AABとバイト照合。Play再署名後の実機試験は未実施。旧版は同一パッケージの模擬7にRKStorageのcatalystLocalStorageを作成。旧Expoアプリ自体は実行していない。

- 新規11で初期案内、WorkManager DB、Flutter保存世代の作成を確認。
- 模擬7→11でホーム表示、再起動後も2件を確認。
- 模擬7→10で同じ例外を再現。削除なしで11に更新しホーム表示。両経路とも12月1日83点と日本語本文、12月2日0点と空本文を保存世代のSHA-256とともに検査。旧DB SHA-256 は更新前後とも f1acb5be8b5ff0a3199d2d422f98523c7f262f539ab99e723e6e65841d05e980。

AAB SHA-256 は d9828a844ab61b0a31ec045d236f7900701bda6d8eed84aa904b76abe3443fc7。正式AAB・mapping・検証ログ・画面は ~/Library/Developer/OshaberiNikkiQA/android11-01a280cf に保管。

2026-12-20 23:06 JST、[既存の内部テスト](https://play.google.com/console/u/0/developers/7310694952679241908/app/4972770978124912186/tracks/4701642061981124939?tab=releases)で「最新リリース 11 (1.0.3)」「内部テスターに公開」「バージョン コード 1件」を確認。既存テストリスト1名のみ。製品版操作なし。確認画像は上記保管先の play11.jpg。専用端末とADBを終了し、固定ソース・一時JDK・模擬データ・検証鍵を整理済み。
