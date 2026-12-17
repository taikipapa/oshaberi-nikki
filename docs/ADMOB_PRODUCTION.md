# 既存本番AdMob IDへの切替

仕事キー `oshaberi-admob-production-20261217`。本人の固定メイン最新指示を公式読取りで確認し、Release構成のみ既存本アプリの本番IDへコード切替。以前のサンプル限定はBuild14時点の履歴とし、この追加許可を優先する。本人端末はテストデバイス登録済み・審査済みとの本人申告。実広告をこちらで表示/操作してはいない。

| 種類 | iOS | Android |
|---|---|---|
| App | ca-app-pub-2833241675946579~6946681711 | ca-app-pub-2833241675946579~8381649947 |
| banner | ca-app-pub-2833241675946579/3654303967 | ca-app-pub-2833241675946579/8906630640 |
| interstitial | ca-app-pub-2833241675946579/7593970431 | ca-app-pub-2833241675946579/9675384460 |
| reward | ca-app-pub-2833241675946579/9583050974 | ca-app-pub-2833241675946579/7068568270 |

App IDは旧app.json、unit IDは旧src/constants/adUnits.tsから照合。AdUnitsはkReleaseModeだけで本番を選び、debug/profile/Flutter testは公式sampleを使用。iOSはRunner各構成のADMOB_APP_ID、AndroidはbuildTypesのmanifest placeholderを使い、ネイティブApp IDとDart unitの選択を一致させる。iOS SimulatorのApp IDは構成にかかわらずsample。Simulator/emulatorは[Google SDKが自動テストデバイス扱い](https://developers.google.com/admob/flutter/test-ads)する。新広告枠や本人端末IDのハードコードは追加しない。

配置・旧保存/移行・音声コードは変更しない。一般App Store公開/Android配布・新cert/account・広告クリック/実購入・本人端末操作は範囲外。Build14 Archive/IPA/dSYM/受付は保護。

本人の訂正「テストフライトへ配布してとは言っていません」を公式読取りで確認した。今回の依頼はコード切替/関連検証/feature branchの通常commit/pushまで。こちらが広げたTestFlight更新とログイン依頼を取り消し、追加認証依頼をしない。今回の採番変更・新Archive・新署名・送信・ASC設定変更はすべて0回。pubspecは1.0.3+14のまま。既存Build14はサンプルIDの配布版として保持する。今回の切替が配布済みとは報告しない。共有SDKの同一guard待機から取得し、関連する構成検証を完了した。

恒久ルールはAGENTS.md/WORKFLOW.md冒頭に明記。TestFlight作成/更新は当回の本人の明示指示がある場合だけ行い、広告本番ID利用の指示から推定せず、以前の配布許可も持ち越さない。今回のコード検証にASC再ログインは不要。

## 検証と保存結果

[解析](qa/admob-production-20261217/analyze.log)は問題なし。[関連9件](qa/admob-production-20261217/tests.log)合格。Releaseの3形式×2OSのunitを旧Expoの実ファイルから照合し、実際のFlutter test構成でsample選択を確認。SDK channelの初期化失敗/報酬load例外/全画面load例外と、バナーload/fail/再生成/4タブ、280/320幅・拡大文字、入力route/keyboardを検証した。保存/移行/音声の製品コードは変更していない。

[Xcode/Gradleの実解決値](qa/admob-production-20261217/native-config.json)：iOS Debug/Profile/ReleaseのiphoneosとDebug/Releaseのiphonesimulatorの計5構成、Androidのdebug/releaseのマージ済みmanifestを照合。ReleaseのApp IDは旧app.jsonとも一致した。ローカル構成確認のみで、アプリ起動・広告リクエスト/クリックはなし。Android manifest確認は既存JDK/SDKとoffline Gradleで実施し、SDKや依存を更新していない。

[検証台帳](qa/admob-production-20261217/validation.json)。共有SDKはドット絵工房②の正規lease解放後、同一待機guardで取得して検証した。規約を先行commit 2dacaf1で保存・GitHub読戻しし、コードと記録も既存feature branchへ通常commit/pushする。pubspec1.0.3+14は変更していない。**今回の本番ID切替はコード上の変更で、既存TestFlight 1.0.3（14）は公式サンプルIDのまま。更新配布はしていない。**

[整理](qa/admob-production-20261217/cleanup.json)：新規Project/Simulatorなし。今回の構成確認だけに作った262,181 bytesのDerivedDataと4つの空SwiftPM lockを含む専用TMPDIRは、所有/内容/開放を確認し必要な記録を保全後に整理。検証guardは終了し、所有build/git/Reporter残留候補なし。通常cacheとBuild14正式成果物を保護し、他task/本人のXcodeやSafariは停止していない。

## AndroidのAdMobセットアップ・Play連携（2026-12-17）

本人が開いているAdMobの操作を明示許可し、作業②が既存Android App ID `ca-app-pub-2833241675946579~8381649947` をGoogle Playのpackage `com.daitaina.oshaberinikki` と連携しました。セットアップ完了表示、対象1件と既存広告ユニット3件の保持を確認。Play連携に伴いAdMob表示名は「おしゃべり日記帳」になっています。

現在の画面状態は「準備中・審査中・広告配信制限」。画面の案内は通常2〜3日です。セットアップ未完了は解消しましたが、Google審査や配信制限の解除は未確認です。個別app-ads.txt失敗は表示されていませんでした。公式read_threadの作業②turn `01a283e2-c7d1-77b2-bd6b-d0e677066383` の完了結果を①が確認して記録しました。

新App ID・広告枠の作成、製品コード/SDK/採番/ビルド/配布/決済/CMPの変更はありません。コンソール画面は個人情報等を含み得るためpublic repoへ掲載せず、必要な証跡を②のローカル保存先に保持しています。
